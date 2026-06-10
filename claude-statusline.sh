#!/bin/bash
# =============================================================================
#  Claude Code — multi-line status dashboard
#  https://github.com/ChanS11/claude-code-statusline
#
#  Renders four lines under your Claude Code prompt:
#    1) [model (Nctx)] | 🌿 branch | effort: level
#    2) [context bar] pct% [Nin+Nout/limit] | $session | ⏱ api-time (active%)
#    3) 📁 dir | git status (✓clean / ~changed ?untracked)
#    4) date time | 🔄 reset-in [5h:X% 7d:Y%] | 📊 today tokens (~$today)
#
#  Lines 1–3 and the rate-limit windows come straight from the status JSON
#  Claude Code pipes in on stdin. "Today's totals" (line 4) are aggregated
#  from your local session transcripts and cached for 60s.
#
#  Requirements: bash, jq, git (awk/coreutils are standard).
#  Configure: edit the PER-MODEL PRICING block below for your own rates.
# =============================================================================

# Where Claude Code stores session transcripts (override with env var if needed).
PROJECTS_DIR="${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}"

input=$(cat)
jqr() { printf '%s' "$input" | jq -r "$1" 2>/dev/null; }

# ---- fields from status JSON ----------------------------------------------
model=$(jqr '.model.display_name // "Claude"' | sed 's/\[1M\]//g')
cwd=$(jqr '.workspace.current_dir // .cwd // env.PWD')
transcript=$(jqr '.transcript_path // empty')
effort=$(jqr '.effort.level // empty')
cost_usd=$(jqr '.cost.total_cost_usd // 0')
dur_ms=$(jqr '.cost.total_duration_ms // 0')
api_ms=$(jqr '.cost.total_api_duration_ms // 0')

ctx_in=$(jqr '.context_window.total_input_tokens // 0')
ctx_out=$(jqr '.context_window.total_output_tokens // 0')
ctx_size=$(jqr '.context_window.context_window_size // 200000')
ctx_pct=$(jqr '.context_window.used_percentage // 0')

r5_pct=$(jqr '.rate_limits.five_hour.used_percentage // empty')
r5_reset=$(jqr '.rate_limits.five_hour.resets_at // empty')
r7_pct=$(jqr '.rate_limits.seven_day.used_percentage // empty')

[ -z "$cwd" ] || [ "$cwd" = "null" ] && cwd="$PWD"

# ---- colors ----------------------------------------------------------------
RST=$'\033[0m'; DIM=$'\033[2m'; BOLD=$'\033[1m'
GREEN=$'\033[32m'; BLUE=$'\033[34m'; YELLOW=$'\033[33m'
RED=$'\033[31m'; CYAN=$'\033[36m'; MAGENTA=$'\033[35m'; GREY=$'\033[90m'
sep="${GREY}|${RST}"

# humanize a token count: 134k / 1.2M
human() {
  awk -v n="${1:-0}" 'BEGIN{
    if (n>=1e6) printf "%.1fM", n/1e6;
    else if (n>=1e3) printf "%dk", n/1e3;
    else printf "%d", n }'
}
# compact context-window label: 1M / 200K
ctxlabel() {
  awk -v n="${1:-0}" 'BEGIN{
    if (n>=1e6) printf "%gM", n/1e6;
    else printf "%gK", n/1e3 }'
}
# seconds -> "1h 57m" / "12m 26s" / "45s"
fmtdur() {
  local s=${1:-0}
  if   [ "$s" -ge 3600 ]; then printf '%dh %dm' $((s/3600)) $(((s%3600)/60))
  elif [ "$s" -ge 60 ];   then printf '%dm %ds' $((s/60)) $((s%60))
  else printf '%ds' "$s"; fi
}
# color a percentage: green<50, yellow<80, red
pctcol() { if [ "${1:-0}" -ge 80 ]; then printf '%s' "$RED"; elif [ "${1:-0}" -ge 50 ]; then printf '%s' "$YELLOW"; else printf '%s' "$GREEN"; fi; }

# ---- context bar -----------------------------------------------------------
cells=10
filled=$(( ctx_pct * cells / 100 )); [ "$filled" -gt "$cells" ] && filled=$cells
bar=""
for ((i=0;i<cells;i++)); do [ "$i" -lt "$filled" ] && bar+="█" || bar+="░"; done
bcol=$(pctcol "$ctx_pct")

in_h=$(human "$ctx_in"); out_h=$(human "$ctx_out"); lim_h=$(ctxlabel "$ctx_size")

# ---- cost + durations ------------------------------------------------------
cost_currency="$"
cost_s=$(awk -v c="$cost_usd" 'BEGIN{printf "%.2f", c}')
api_s=$(( api_ms / 1000 )); wall_s=$(( dur_ms / 1000 ))
api_dur=$(fmtdur "$api_s")
active_pct=0
[ "$wall_s" -gt 0 ] && active_pct=$(( api_s * 100 / wall_s ))

# ---- git -------------------------------------------------------------------
branch=""; gitstat=""
if git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  branch=$(git -C "$cwd" branch --show-current 2>/dev/null)
  [ -z "$branch" ] && branch=$(git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
  porcelain=$(git -C "$cwd" status --porcelain 2>/dev/null)
  changed=$(printf '%s' "$porcelain" | grep -cv '^??')
  untracked=$(printf '%s' "$porcelain" | grep -c '^??')
  [ -z "$porcelain" ] && changed=0 && untracked=0
  if [ "$changed" -eq 0 ] && [ "$untracked" -eq 0 ]; then
    gitstat="${GREEN}✓clean${RST}"
  else
    [ "$changed" -gt 0 ]   && gitstat+="${YELLOW}~${changed}changed${RST} "
    [ "$untracked" -gt 0 ] && gitstat+="${RED}?${untracked}untracked${RST}"
    gitstat="${gitstat% }"
  fi
fi

# ---- rate-limit windows + reset countdown ----------------------------------
ratestr=""
if [ -n "$r5_pct" ]; then
  reset_in=""
  if [ -n "$r5_reset" ]; then
    left=$(( r5_reset - $(date +%s) )); [ "$left" -lt 0 ] && left=0
    reset_in="${MAGENTA}🔄 $(fmtdur "$left")${RST} "
  fi
  r5i=$(printf '%.0f' "$r5_pct" 2>/dev/null)        # integers only, no decimals
  r7i=$(printf '%.0f' "${r7_pct:-0}" 2>/dev/null)
  c5=$(pctcol "$r5i"); c7=$(pctcol "$r7i")
  ratestr="${reset_in}${GREY}[${RST}5h:${c5}${r5i}%${RST} 7d:${c7}${r7i}%${GREY}]${RST}"
fi

# ===== PER-MODEL PRICING ($ per 1M tokens) — EDIT THESE IF A RATE CHANGES ====
# Each model is billed at its own rates and summed separately, so mixed days
# (e.g. DeepSeek + Opus + Sonnet) are costed correctly. Matching is by substring
# of the model id, so "claude-opus-4-8" matches "opus", "deepseek-v4-pro" matches
# "deepseek", etc. Add an `elif ($m|test("...")) then {...}` line for new models.
#   i = input   o = output   r = cache_read   w5 = cache_write_5m   w1 = cache_write_1h
# DeepSeek bills in RMB; values below are RMB/1M converted to USD at FX=7.
#   deepseek-v4-pro:   in ¥3,  cache-hit ¥0.025, out ¥6   (÷7)
#   deepseek-v4-flash: in ¥1,  cache-hit ¥0.02,  out ¥2   (÷7)
# Cache write (w5/w1) = cache-miss input rate; cache read (r) = cache-hit rate.
PRICE='def price($m):
    if   ($m|test("opus"))            then {i:5,     o:25,    r:0.50,   w5:6.25,  w1:10}
    elif ($m|test("sonnet"))          then {i:3,     o:15,    r:0.30,   w5:3.75,  w1:6}
    elif ($m|test("haiku"))           then {i:1,     o:5,     r:0.10,   w5:1.25,  w1:2}
    elif ($m|test("deepseek.*flash")) then {i:0.143, o:0.286, r:0.0029, w5:0.143, w1:0.143}
    elif ($m|test("deepseek"))        then {i:0.429, o:0.857, r:0.0036, w5:0.429, w1:0.429}
    else {i:0,o:0,r:0,w5:0,w1:0} end;'
# =============================================================================

# Dedupe by (message.id|requestId), then per row compute tokens + per-model $.
# Emits "<tokens>\t<dollars>". Prepend a [.[]|select(...)] filter for the slice.
AGG="$PRICE"'
  [ .[] | select(.message.usage != null) ]
  | unique_by((.message.id // "") + "|" + (.requestId // ""))
  | map( (.message.model // "?") as $m | price($m) as $p | (.message.usage) as $u
    | { tok: (($u.input_tokens // 0)+($u.output_tokens // 0)+($u.cache_read_input_tokens // 0)+($u.cache_creation_input_tokens // 0)),
        usd: (( ($u.input_tokens // 0)*$p.i + ($u.output_tokens // 0)*$p.o + ($u.cache_read_input_tokens // 0)*$p.r
             + (($u.cache_creation.ephemeral_5m_input_tokens // $u.cache_creation_input_tokens // 0))*$p.w5
             + (($u.cache_creation.ephemeral_1h_input_tokens // 0))*$p.w1 ) / 1e6) } )
  | "\(map(.tok)|add // 0)\t\(map(.usd)|add // 0)"'

# ---- today's tokens + cost (per-model, aggregated, cached 60s) --------------
today=$(date +%Y-%m-%d)
cache="/tmp/cc_statusline_today_$(id -u).cache"
today_tok=0; today_cost=0
if [ -f "$cache" ] && [ "$(sed -n 1p "$cache" 2>/dev/null)" = "$today" ] \
   && [ $(( $(date +%s) - $(stat -c %Y "$cache" 2>/dev/null || echo 0) )) -lt 60 ]; then
  today_tok=$(sed -n 2p "$cache"); today_cost=$(sed -n 3p "$cache")
else
  files=$(find "$PROJECTS_DIR" -name '*.jsonl' -newermt "$today 00:00" 2>/dev/null)
  if [ -n "$files" ]; then
    read -r today_tok today_cost <<<"$(grep -h "\"$today" $files 2>/dev/null | jq -rs --arg d "$today" '
      [ .[] | select((.timestamp? // "")|startswith($d)) ] | '"$AGG" 2>/dev/null)"
  fi
  today_tok=${today_tok:-0}; today_cost=${today_cost:-0}
  printf '%s\n%s\n%s\n' "$today" "$today_tok" "$today_cost" >"$cache" 2>/dev/null
fi
today_h=$(human "${today_tok:-0}")
today_cost_s=$(awk -v c="${today_cost:-0}" 'BEGIN{printf "%.2f", c}')

# ---- session cost (per-model from transcript, overrides Claude's estimate) ---
# Claude Code's internal cost uses Anthropic pricing — wrong for DeepSeek/3rd
# party APIs.  We recompute from the current transcript in the model's native
# currency: ¥ (RMB) for DeepSeek, $ (USD) for Anthropic.
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
  if [[ "$model" == *deepseek* ]]; then
    cost_currency="¥"
    # DeepSeek pricing in RMB per 1M tokens (official as of 2026-05)
    #   v4-pro:     input ¥3,  cache-hit ¥0.025, output ¥6
    #   v4-flash:   input ¥1,  cache-hit ¥0.02,  output ¥2
    #   cache-write = cache-miss input rate
    DS_PRICE_RMB='def price($m):
      if ($m|test("deepseek.*flash")) then {i:1, o:2, r:0.02,  w5:1, w1:1}
      else                               {i:3, o:6, r:0.025, w5:3, w1:3} end;'
    sess_cost=$(jq -rs "$DS_PRICE_RMB"'
      [.[] | select(.message.usage != null and (.message.model | test("deepseek")))]
      | unique_by((.message.id // "") + "|" + (.requestId // ""))
      | map( (.message.model // "?") as $m | price($m) as $p | (.message.usage) as $u
        | (( ($u.input_tokens // 0)*$p.i + ($u.output_tokens // 0)*$p.o
           + ($u.cache_read_input_tokens // 0)*$p.r
           + (($u.cache_creation.ephemeral_5m_input_tokens // $u.cache_creation_input_tokens // 0))*$p.w5
           + (($u.cache_creation.ephemeral_1h_input_tokens // 0))*$p.w1 ) / 1e6) )
      | add // 0' "$transcript" 2>/dev/null)
    if [ -n "${sess_cost:-}" ] && [ "$sess_cost" != "0" ]; then
      cost_s=$(awk -v c="$sess_cost" 'BEGIN{printf "%.2f", c}')
    fi
  else
    # Anthropic / subscription mode: aggregate all models in USD
    read -r _sess_tok sess_cost <<<"$(jq -rs "$AGG" "$transcript" 2>/dev/null)"
    if [ -n "${sess_cost:-}" ] && [ "$sess_cost" != "0" ]; then
      cost_s=$(awk -v c="$sess_cost" 'BEGIN{printf "%.2f", c}')
    fi
  fi
fi

# ---- assemble --------------------------------------------------------------
dir=$(basename "$cwd")
now=$(LC_TIME=C date '+%a %b %d  %H:%M:%S')

l1="${BOLD}${CYAN}[${model}]${RST}"
[ -n "$branch" ] && l1+=" ${sep} ${GREEN}🌿 ${branch}${RST}"
[ -n "$effort" ] && l1+=" ${sep} ${DIM}effort:${RST} ${MAGENTA}${effort}${RST}"

l2="${bcol}${bar}${RST} ${BOLD}${ctx_pct}%${RST} ${GREY}[${RST}${in_h}in+${out_h}out/${lim_h}${GREY}]${RST}"
l2+=" ${sep} ${GREEN}${cost_currency}${cost_s}${RST} ${sep} ${MAGENTA}⏱ ${api_dur}${RST} ${DIM}(active ${active_pct}%)${RST}"

l3="${BLUE}📁 ${dir}${RST}"
[ -n "$gitstat" ] && l3+=" ${sep} ${gitstat}"

l4="${DIM}${now}${RST}"
if [ -n "$ratestr" ]; then
  # Subscription mode: rate-limit windows + today totals
  l4+=" ${sep} ${ratestr}"
  l4+=" ${sep} ${CYAN}📊 ${today_h}${RST}"
  [ "$today_cost_s" != "0.00" ] && l4+=" ${GREEN}(~\$${today_cost_s})${RST}"
  l4+=" ${CYAN}today${RST}"
else
  # API / third-party mode: no rate-limit windows, show today spend
  l4+=" ${sep} ${CYAN}📊 today ${today_h} tok${RST}"
  [ "$today_cost_s" != "0.00" ] && l4+=" ${GREEN}(~\$${today_cost_s})${RST}"
fi

printf '%s\n%s\n%s\n%s' "$l1" "$l2" "$l3" "$l4"
