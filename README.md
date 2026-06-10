# claude-code-statusline

**English** | [简体中文](README.zh-CN.md)

A rich, four-line **status dashboard for [Claude Code](https://claude.com/claude-code)** — model, context blood-bar, live spend, active-API time, rate-limit windows, and per-model daily token/cost totals, all rendered from the status JSON Claude Code already hands you. Pure `bash` + `jq`, no Node, no external services.

```
[Opus 4.8 (1M)] | 🌿 main | effort: high
██░░░░░░░░ 18% [180kin+7out/1M] | $2.49 | ⏱ 12m 43s (active 67%)
📁 my-project | ~1changed ?1untracked
Wed Jun 10  14:45:50 | 🔄 4h 24m [5h:18% 7d:2%] | 📊 3.3M (~$4.77) today
```

*(in a real terminal each field is colorized — green/yellow/red bars, dim timestamps, etc.)*

## What each part means

| Line | Field | Meaning | Source |
|------|-------|---------|--------|
| 1 | `[Opus 4.8 (1M)]` | active model + context-window size | status JSON `model`, `context_window` |
| 1 | `🌿 main` | current git branch | `git` |
| 1 | `effort: high` | reasoning effort level | status JSON `effort.level` |
| 2 | `██░░ 18% [180kin+7out/1M]` | context "blood-bar": % of window used, input/output tokens | status JSON `context_window` |
| 2 | `$2.49` | **exact** cost of the current session | status JSON `cost.total_cost_usd` |
| 2 | `⏱ 12m 43s (active 67%)` | real API time (not wall-clock) + active ratio — your "anti-slacking" meter | `cost.total_api_duration_ms` / `total_duration_ms` |
| 3 | `📁 my-project` | current directory | status JSON `workspace.current_dir` |
| 3 | `~1changed ?1untracked` | git working-tree status | `git status --porcelain` |
| 4 | `🔄 4h 24m` | time until the 5-hour rate-limit window resets | `rate_limits.five_hour.resets_at` |
| 4 | `[5h:18% 7d:2%]` | 5-hour and 7-day rate-limit usage (integers) | `rate_limits.*.used_percentage` |
| 4 | `📊 3.3M (~$4.77) today` | **all** tokens + estimated cost across every session today | aggregated from local transcripts |

## Requirements

- `bash`, `jq`, `git` (plus the usual `awk`/`coreutils`)
- Claude Code **v2.1.168+** — older versions don't emit `context_window` / `rate_limits` / `effort` in the status JSON, and those fields will simply be omitted.

## Quick Start

### 1. Install `jq` (the only hard dependency)

```bash
sudo apt install jq      # Ubuntu/Debian
brew install jq          # macOS
jq --version             # verify
```
`git`, `bash`, and `awk` are normally already on your system.

### 2. Get the code (either way)

**A — git clone (recommended)**
```bash
git clone https://github.com/ChanS11/claude-code-statusline.git
cd claude-code-statusline
```

**B — download ZIP** (no git needed): on the repo page click **Code → Download ZIP**, unzip, then `cd` into the folder, e.g.
```bash
cd ~/Downloads/claude-code-statusline-main
```

### 3. Run the installer

```bash
bash install.sh
```
It copies the script to `~/.claude/statusline-command.sh` and adds the `statusLine`
entry to `~/.claude/settings.json` — **existing settings are preserved and backed up**.

> Use `bash install.sh` rather than `./install.sh`: files unzipped from a downloaded ZIP lose their executable bit.

### 4. Restart Claude Code

Open a **new session** (or restart Claude Code) and the dashboard appears at the bottom.

### 5. (Optional) Set your prices

Edit the `PER-MODEL PRICING` block in `~/.claude/statusline-command.sh` to match the
models and rates you use. Changes take effect immediately — no reinstall needed.

### Manual install (no installer)

```bash
cp claude-statusline.sh ~/.claude/statusline-command.sh
```
then add to `~/.claude/settings.json`:
```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-command.sh"
  }
}
```

### Uninstall

Delete the `"statusLine": { ... }` block from `~/.claude/settings.json` (or restore the
`settings.json.bak.*` backup the installer made).

## Configuring prices (important)

Daily cost (line 4) is computed locally from token counts × a **per-model price
table**, because Claude Code does not store per-message cost in transcripts. Each
model is billed at its own rates and summed separately, so mixed-model days are
costed correctly. Edit the block near the top of the script:

```jq
def price($m):
    if   ($m|test("opus"))            then {i:5,     o:25,    r:0.50,   w5:6.25,  w1:10}
    elif ($m|test("sonnet"))          then {i:3,     o:15,    r:0.30,   w5:3.75,  w1:6}
    elif ($m|test("haiku"))           then {i:1,     o:5,     r:0.10,   w5:1.25,  w1:2}
    elif ($m|test("deepseek.*flash")) then {i:0.143, o:0.286, r:0.0029, w5:0.143, w1:0.143}
    elif ($m|test("deepseek"))        then {i:0.429, o:0.857, r:0.0036, w5:0.429, w1:0.429}
    else {i:0,o:0,r:0,w5:0,w1:0} end;
```

- `i` input · `o` output · `r` cache read · `w5` cache write (5 min) · `w1` cache write (1 hr), all in **$ per 1M tokens**.
- Models are matched by **substring** of the model id (first match wins, so put more specific patterns like `deepseek.*flash` before the generic `deepseek`). Add an `elif` line for any model you use.
- **Currency:** Anthropic rates are USD list prices. DeepSeek bills in **RMB**, so its rows are RMB-per-1M converted to USD at FX = 7 ([official pricing](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/)). Adjust the FX divisor if the exchange rate moves.
- These are list prices and **estimates** — that's why line 4 shows a `~`. The current-session figure on line 2 is the exact official number. Tune the table against your real billing if you want line 4 tighter.

## How "today" is computed

- Scans transcripts under `~/.claude/projects` modified today (override the dir with `CLAUDE_PROJECTS_DIR`).
- **De-duplicates** repeated log lines by `message.id`+`requestId` (transcripts log the same message multiple times — counting raw lines inflates totals ~2–3×).
- Sums every token type (input + output + cache read + cache create) and applies the price table.
- Result is cached in `/tmp` for 60s so rendering stays fast.

## Notes & limitations

- Cost on line 4 is a local **estimate**; only your provider's invoice is authoritative.
- If a field is missing from your Claude Code version's status JSON, that segment is silently omitted.
- The 5h/7d percentages come directly from Claude Code's own rate-limit accounting.

## License

MIT — see [LICENSE](LICENSE).
