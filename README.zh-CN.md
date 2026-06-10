# claude-code-statusline

[English](README.md) | **简体中文**

一个为 **[Claude Code](https://claude.com/claude-code)** 打造的四行状态栏仪表盘 —— 模型、上下文血条、实时花费、API 活跃时长、限额窗口,以及**分模型**的当日 token 与花费统计。所有数据都来自 Claude Code 本就提供的状态 JSON。纯 `bash` + `jq`,不需要 Node,不依赖任何外部服务。

```
[Opus 4.8 (1M)] | 🌿 main | effort: high
██░░░░░░░░ 18% [180kin+7out/1M] | $2.49 | ⏱ 12m 43s (active 67%)
📁 my-project | ~1changed ?1untracked
Wed Jun 10  14:45:50 | 🔄 4h 24m [5h:18% 7d:2%] | 📊 3.3M (~$4.77) today
```

*(真实终端里每个字段都有配色 —— 血条绿/黄/红、时间戳灰显等)*

## 各字段含义

| 行 | 字段 | 含义 | 来源 |
|----|------|------|------|
| 1 | `[Opus 4.8 (1M)]` | 当前模型 + 上下文窗口大小 | 状态 JSON `model`、`context_window` |
| 1 | `🌿 main` | 当前 git 分支 | `git` |
| 1 | `effort: high` | 推理算力强度 | 状态 JSON `effort.level` |
| 2 | `██░░ 18% [180kin+7out/1M]` | 上下文「血条」:已用百分比、输入/输出 token | 状态 JSON `context_window` |
| 2 | `$2.49` | 当前 session 的**精确**花费 | 状态 JSON `cost.total_cost_usd` |
| 2 | `⏱ 12m 43s (active 67%)` | API 真实调用时长(非挂钟时间)+ 活跃占比 —— 你的「防摸鱼」表 | `cost.total_api_duration_ms` / `total_duration_ms` |
| 3 | `📁 my-project` | 当前目录 | 状态 JSON `workspace.current_dir` |
| 3 | `~1changed ?1untracked` | git 工作区状态 | `git status --porcelain` |
| 4 | `🔄 4h 24m` | 距离 5 小时限额窗口重置的剩余时间 | `rate_limits.five_hour.resets_at` |
| 4 | `[5h:18% 7d:2%]` | 5 小时 / 7 天限额已用量(整数) | `rate_limits.*.used_percentage` |
| 4 | `📊 3.3M (~$4.77) today` | 今日**所有 session** 的 token 总量 + 估算花费 | 由本地 transcript 聚合 |

## 环境要求

- `bash`、`jq`、`git`(以及常见的 `awk`/`coreutils`)
- Claude Code **v2.1.168+** —— 更老的版本不会在状态 JSON 里输出 `context_window` / `rate_limits` / `effort`,这些字段会自动省略不显示。

## 快速开始

### ① 安装 `jq`(唯一的硬性依赖)

```bash
sudo apt install jq      # Ubuntu/Debian
brew install jq          # macOS
jq --version             # 验证
```
`git`、`bash`、`awk` 系统一般自带,无需单独安装。

### ② 拿到代码(二选一)

**A —— git clone(推荐)**
```bash
git clone https://github.com/ChanS11/claude-code-statusline.git
cd claude-code-statusline
```

**B —— 网页下载 ZIP**(没装 git 也行):在仓库页点 **Code → Download ZIP**,解压后 `cd` 进文件夹,例如:
```bash
cd ~/Downloads/claude-code-statusline-main
```

### ③ 运行安装脚本

```bash
bash install.sh
```
它会把脚本复制到 `~/.claude/statusline-command.sh`,并在 `~/.claude/settings.json` 里写入 `statusLine` 配置 —— **原有设置会保留并自动备份**。

> 用 `bash install.sh` 而不是 `./install.sh`:从下载的 ZIP 解压出来的文件会丢失可执行权限。

### ④ 重启 Claude Code

**新开一个会话**(或重启 Claude Code),仪表盘就会出现在底部。

### ⑤(可选)设置你的价格

编辑 `~/.claude/statusline-command.sh` 里的 `PER-MODEL PRICING` 段落,改成你实际使用的模型和费率。改完立即生效,无需重装。

### 手动安装(不用安装脚本)

```bash
cp claude-statusline.sh ~/.claude/statusline-command.sh
```
然后在 `~/.claude/settings.json` 中加入:
```json
{
  "statusLine": {
    "type": "command",
    "command": "bash ~/.claude/statusline-command.sh"
  }
}
```

### 卸载

删掉 `~/.claude/settings.json` 里的 `"statusLine": { ... }` 那一段即可(或从安装脚本生成的 `settings.json.bak.*` 备份恢复)。

## 配置价格(重要)

第 4 行的当日花费是在本地用 **token 数量 × 分模型价目表**算出来的 —— 因为 Claude Code 不会把每条消息的花费写进 transcript。每个模型按自己的费率单独计算再相加,所以混用多个模型的日子也能正确分摊。在脚本顶部编辑这一段:

```jq
def price($m):
    if   ($m|test("opus"))            then {i:5,     o:25,    r:0.50,   w5:6.25,  w1:10}
    elif ($m|test("sonnet"))          then {i:3,     o:15,    r:0.30,   w5:3.75,  w1:6}
    elif ($m|test("haiku"))           then {i:1,     o:5,     r:0.10,   w5:1.25,  w1:2}
    elif ($m|test("deepseek.*flash")) then {i:0.143, o:0.286, r:0.0029, w5:0.143, w1:0.143}
    elif ($m|test("deepseek"))        then {i:0.429, o:0.857, r:0.0036, w5:0.429, w1:0.429}
    else {i:0,o:0,r:0,w5:0,w1:0} end;
```

- `i` 输入 · `o` 输出 · `r` 缓存读 · `w5` 缓存写(5 分钟) · `w1` 缓存写(1 小时),单位都是 **$ / 百万 token**。
- 按模型 id 的**子串**匹配(先命中先生效,所以像 `deepseek.*flash` 这种更具体的规则要放在通用的 `deepseek` 之前)。用到新模型就加一行 `elif`。
- **货币:** Anthropic 的费率是美元官方价。DeepSeek 按 **人民币** 计费,所以它那两行是把人民币/百万 token 按汇率 7 换算成美元([官方价目](https://api-docs.deepseek.com/zh-cn/quick_start/pricing/))。汇率变动时改一下除数即可。
- 这些都是官方标价、属于**估算**,所以第 4 行带了个 `~`。第 2 行当前 session 的数字才是精确官方值。想让第 4 行更贴近账单,就拿你的真实账单去校准这张表。

## 「今日」是怎么算出来的

- 扫描 `~/.claude/projects` 下今天修改过的 transcript(可用 `CLAUDE_PROJECTS_DIR` 覆盖目录)。
- 按 `message.id` + `requestId` **去重**(transcript 会把同一条消息记录多次,直接数原始行会把总量放大 2~3 倍)。
- 对每种 token(输入 + 输出 + 缓存读 + 缓存写)求和,再套用价目表。
- 结果在 `/tmp` 里缓存 60 秒,保证渲染速度。

## 说明与限制

- 第 4 行的花费是本地**估算**,只有服务商账单才是权威数字。
- 如果你的 Claude Code 版本状态 JSON 里缺某个字段,对应那一段会自动隐藏。
- 5h/7d 百分比直接来自 Claude Code 自己的限额统计。

## 许可证

MIT —— 见 [LICENSE](LICENSE)。
