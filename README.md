# claude-copy

Copy Claude Code conversations from zsh.

从 zsh 里复制 Claude Code 对话。

## Index

- [中文](#中文)
- [English](#english)
- [Implemented](#implemented)
- [Architecture](#architecture)
- [Roadmap](#roadmap)
- [License](#license)

## 中文

`claude-copy` 是一个很小的 zsh 插件。

它从当前目录对应的本地 Claude Code session 里取出 user / assistant 对话，转成 Markdown，然后复制到剪贴板。

### 安装

直接 source：

```zsh
source /path/to/claude-copy.plugin.zsh
```

或放进本地插件目录：

```zsh
mkdir -p ~/.zsh/plugins/claude-copy
cp claude-copy.plugin.zsh ~/.zsh/plugins/claude-copy/
echo 'source ~/.zsh/plugins/claude-copy/claude-copy.plugin.zsh' >> ~/.zshrc
```

如果你用 zinit：

```zsh
zinit light ~/.zsh/plugins/claude-copy
```

### 用法

```zsh
claude-copy
claude-copy --last
claude-copy 2
claude-copy --session ab9a85c6
claude-copy --list
claude-copy --global --list
claude-copy --reindex --list
claude-copy --no-cache --list
claude-copy --with-tools
claude-copy --with-tools -o ./r1.md
```

筛选消息：

```zsh
claude-copy --user
claude-copy --assistant
claude-copy --turn 3
claude-copy --turn -1
claude-copy --from 2 --to 5
```

测试、管道或写文件：

```zsh
CLAUDE_COPY_CLIPBOARD=stdout claude-copy --last
claude-copy --with-tools -o ./r1.md
```

### 说明

- 这是 MVP。
- 需要 `zsh` 和 `jq`。
- 默认读取 `${CLAUDE_HOME:-$HOME/.claude}/projects/**/*.jsonl`。
- 默认只看当前目录对应的 sessions。
- 加 `--global` 才搜索全部 sessions。
- 默认使用 `/tmp/claude-copy-index-$USER.tsv` 缓存 session 索引。
- 加 `--reindex` 强制重建缓存。
- 加 `--no-cache` 跳过缓存。
- 默认只复制 user / assistant 的文本块，不复制 tool output、thinking 或 progress 记录。
- 加 `--with-tools` 会额外复制 tool use / tool result，并继续跳过 thinking。
- 加 `-o PATH` 或 `--output PATH` 会把 Markdown 写入文件路径，例如 `./r1.md`。
- 目前只有 `--turn` 支持负数：`--turn -1` 表示最后一轮。
- `--from` / `--to` 只支持正数。
- Claude Code 本地 session JSONL 不是公开稳定 API，将来可能需要适配。

### 开源说明

完整开源。

无远端服务。

无埋点。

Apache-2.0。

### 待开发

- `--timestamps`：保留消息时间。
- 交互 picker：选择 session / turn。
- 更稳的 schema 适配：Claude Code 本地 JSONL 不是公开稳定 API。

## English

`claude-copy` is a small zsh plugin.

It reads local Claude Code sessions for the current directory, extracts user / assistant text, renders Markdown, and copies it to the clipboard.

### Install

Source it:

```zsh
source /path/to/claude-copy.plugin.zsh
```

Or keep it in a local plugin folder:

```zsh
mkdir -p ~/.zsh/plugins/claude-copy
cp claude-copy.plugin.zsh ~/.zsh/plugins/claude-copy/
echo 'source ~/.zsh/plugins/claude-copy/claude-copy.plugin.zsh' >> ~/.zshrc
```

With zinit:

```zsh
zinit light ~/.zsh/plugins/claude-copy
```

### Usage

```zsh
claude-copy
claude-copy --last
claude-copy 2
claude-copy --session ab9a85c6
claude-copy --list
claude-copy --global --list
claude-copy --reindex --list
claude-copy --no-cache --list
claude-copy --with-tools
claude-copy --with-tools -o ./r1.md
```

Filter messages:

```zsh
claude-copy --user
claude-copy --assistant
claude-copy --turn 3
claude-copy --turn -1
claude-copy --from 2 --to 5
```

For tests, pipes, or file output:

```zsh
CLAUDE_COPY_CLIPBOARD=stdout claude-copy --last
claude-copy --with-tools -o ./r1.md
```

### Notes

- MVP.
- Requires `zsh` and `jq`.
- Reads `${CLAUDE_HOME:-$HOME/.claude}/projects/**/*.jsonl`.
- Searches sessions for the current directory by default.
- Use `--global` to search all sessions.
- Uses `/tmp/claude-copy-index-$USER.tsv` as the session index cache by default.
- Use `--reindex` to rebuild the cache.
- Use `--no-cache` to skip the cache.
- Copies user / assistant text blocks by default. Tool output, thinking, and progress records are skipped.
- Use `--with-tools` to include tool use / tool result blocks while still skipping thinking.
- Use `-o PATH` or `--output PATH` to write Markdown to a file path such as `./r1.md`.
- Only `--turn` supports negative indexes for now. `--turn -1` means the last turn.
- `--from` / `--to` only accept positive indexes.
- Claude Code local session JSONL is not a stable public API. This may need updates.

## Implemented

| Feature | Status |
| --- | --- |
| Current-directory session scope | Done |
| `--global` session scope | Done |
| Recent session index | Done |
| Session id / prefix lookup | Done |
| `--user` / `--assistant` filters | Done |
| `--turn N` | Done |
| `--turn -1` / negative turn lookup | Done |
| `--from N --to M` range | Done |
| `--list` | Done |
| `/tmp` TSV session index cache | Done |
| `--reindex` | Done |
| `--no-cache` | Done |
| `--with-tools` | Done |
| `-o PATH` / `--output PATH` | Done |
| Clipboard fallback | Done |
| `CLAUDE_COPY_CLIPBOARD=stdout` | Done |

## Architecture

```mermaid
flowchart TD
  CLI["claude-copy args"] --> Scope["scope: cwd or --global"]
  CLI --> Filters["filters: role / turn / range"]
  Scope --> Cache{"use cache?"}
  Cache -->|yes| TSV["/tmp TSV index"]
  Cache -->|no| Scan["scan ~/.claude/projects"]
  TSV --> Resolve["resolve session file"]
  Scan --> Resolve
  Resolve --> Render["render selected Markdown blocks"]
  Render --> Clipboard["clipboard, stdout, or file"]
```

## Roadmap

- `--timestamps`: keep message timestamps.
- Interactive picker: choose session / turn.
- Better schema compatibility: Claude Code local JSONL is not a stable public API.

## License

Apache-2.0.
