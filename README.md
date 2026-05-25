```
██╗███╗   ██╗███████╗███████╗██████╗ ██╗  ██╗
██║████╗  ██║██╔════╝██╔════╝██╔══██╗╚██╗██╔╝
██║██╔██╗ ██║█████╗  █████╗  ██████╔╝ ╚███╔╝
██║██║╚██╗██║██╔══╝  ██╔══╝  ██╔══██╗ ██╔██╗
██║██║ ╚████║██║     ███████╗██║  ██║██╔╝ ██╗
╚═╝╚═╝  ╚═══╝╚═╝     ╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝
```

# INFERX — Terminal Configuration

A custom Windows Terminal / PowerShell REPL with AI API integration. Single `config.ps1`, no dependencies, no PSReadLine hacks. Plug in any OpenAI-compatible provider (OpenAI, Together, Groq, OpenRouter, vLLM, LM Studio, etc.) via a small JSONC config and chat with it directly from your terminal.

## Features

- INFERX ASCII banner on launch
- REPL prompt that automatically uses your Windows username (`InferX (alice)`)
- Multi-provider, multi-model support via `opencode.jsonc`
- **28 slash commands** across 7 categories — session control, state, generation params, conversation memory, prompt templates, PowerShell+git integration, persistence
- Multi-turn conversation memory (opt-in via `/context on`)
- Session save / markdown export
- `>` prefix to drop into a PowerShell command without leaving the REPL
- Raw HTTP API calls (no encoding artifacts)

## Requirements

- Windows 10/11
- PowerShell 5.1 or PowerShell 7+
- An API key for any OpenAI-compatible inference provider

## Setup with an AI agent (recommended)

If you use Claude Code, OpenCode, Cursor, or any other agentic coding tool, you can have it do the install for you. Paste this into the agent:

> Set up INFERX on my machine. Follow the runbook at https://github.com/mjeb3432/InferX-terminal-configuration/blob/main/AGENTS.md — ask me for my provider, API key, and any preferences before making changes.

The agent will check prerequisites, gather your provider details, clone the repo, configure `opencode.jsonc`, wire the launcher into your PowerShell `$PROFILE`, and run a smoke test. Hard rules in the runbook prevent it from logging or committing your API key.

## Installation (manual)

### 1. Get the script

```powershell
git clone https://github.com/mjeb3432/InferX-terminal-configuration.git
```

Or just download `config.ps1` and `opencode.jsonc.example` directly.

### 2. Create your provider config

```powershell
mkdir "$env:USERPROFILE\.config\opencode" -Force
copy opencode.jsonc.example "$env:USERPROFILE\.config\opencode\opencode.jsonc"
```

Edit `%USERPROFILE%\.config\opencode\opencode.jsonc` and fill in:
- `baseURL` — your provider's OpenAI-compatible endpoint
- `apiKey` — your key
- `models` — at least one model id

### 3. Launch the REPL

```powershell
. .\config.ps1
```

(Or add the dot-source line to your PowerShell `$PROFILE` to auto-load it on every new terminal.)

## Usage

After loading, INFERX enters a REPL:

```
InferX (alice): explain mixture of experts in two sentences
```

Type a slash command, or just type a prompt to send it to the current model.

---

## Slash commands

### Session control

| Command | Action |
|---|---|
| `/help` | Show full command reference |
| `/clear` | Clear the screen |
| `/banner` | Re-show the INFERX banner |
| `/exit` / `/quit` / `/q` | Exit INFERX (bare `exit`/`quit`/`q` also work) |

### State inspection

| Command | Action |
|---|---|
| `/status` | Full state dump: model, provider, URL, temp, tokens, system msg, context mode, prompts run |
| `/url` | Print the current API URL |
| `/provider` | Print the current provider id |
| `/models` | List all configured models with context limits |
| `/1`, `/2`, `/3`, … `/N` | Switch to model N from `/models` |

### Generation parameters

| Command | Action |
|---|---|
| `/temp <0..2>` | Set sampling temperature |
| `/tokens <n>` | Set `max_tokens` for the response |
| `/system <msg>` | Set a system message for this session |
| `/system show` | Show the current system message |
| `/system clear` | Remove the system message |

### Conversation

| Command | Action |
|---|---|
| `/context on` | Enable multi-turn memory (model sees prior turns) |
| `/context off` | Disable multi-turn (each prompt is fresh) |
| `/context show` | Show whether context is on and how many turns are stored |
| `/forget` | Wipe the conversation history (system msg + params kept) |
| `/history` | List every prompt you've sent this session |
| `/redo` | Re-send the last prompt |
| `/copy` | Copy the last AI response to the clipboard |

### Prompt templates

These wrap the AI call with a pre-written framing so you don't have to retype it.

| Command | Action |
|---|---|
| `/explain <text>` | "Explain the following clearly and concisely…" |
| `/summarize <text>` | "Summarize the following in a few sentences…" |
| `/translate <lang> <text>` | Translate `<text>` to `<lang>`, no commentary |
| `/code <task>` | Ask for code that does `<task>`, code-block first |
| `/review <text>` | Code/text review — correctness, security, style, perf |
| `/debug <text>` | "Most likely cause + suggested fix" |

### PowerShell + git integration

| Command | Action |
|---|---|
| `> <cmd>` | Run a PowerShell command without leaving the REPL (shorthand) |
| `/run <cmd>` | Same as `>` — explicit form |
| `/diff` | Run `git diff` and ask the model to summarize / flag risks |
| `/why <ps-cmd>` | Ask the model what a PS command does, its flags, and gotchas |

### Persistence

| Command | Action |
|---|---|
| `/save <name>` | Save full session (params + conversation + history) to `~/.config/opencode/sessions/<name>.json` (override the directory with `$env:INFERX_SESSION_DIR`) |
| `/export <file.md>` | Export the conversation to a markdown file |

---

## Customization

Four environment variables let you tune INFERX without editing the script:

| Variable | Default | Purpose |
|---|---|---|
| `INFERX_USER` | `$env:USERNAME` | Name shown in the REPL prompt |
| `INFERX_CONFIG` | `%USERPROFILE%\.config\opencode\opencode.jsonc` | Path to your provider config |
| `INFERX_DEFAULT_MODEL` | first model in your config | Pre-select a specific `provider/model` on launch |
| `INFERX_SESSION_DIR` | `%USERPROFILE%\.config\opencode\sessions` | Where `/save` writes session JSON files |

Example:

```powershell
$env:INFERX_USER = "ada"
$env:INFERX_DEFAULT_MODEL = "openai/gpt-4o-mini"
. .\config.ps1
```

## Security

- This repo contains **no API keys**. Provider keys live only in your local `opencode.jsonc`, which is read at runtime.
- The `.gitignore` excludes `.env*` and the example config never carries a real key.
- If you fork and add a private `opencode.jsonc` to your working tree, make sure it stays gitignored before committing.

## Contributing

Issues and PRs welcome — especially provider examples (Together, Groq, OpenRouter, vLLM, LM Studio configs are all useful additions to `opencode.jsonc.example`).

## License

[MIT](LICENSE) — do whatever you want, just keep the copyright notice.

## Acknowledgements

Originally created for the InferX AI terminal experience by [@mjeb3432](https://github.com/mjeb3432).
