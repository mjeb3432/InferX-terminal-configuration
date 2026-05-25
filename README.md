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
- `/models`, `/status`, `/1`-`/N` for live model switching
- `>` prefix to drop into a PowerShell command without leaving the REPL
- Raw HTTP API calls (no encoding artifacts)
- Context-window display (K/M)

## Requirements

- Windows 10/11
- PowerShell 5.1 or PowerShell 7+
- An API key for any OpenAI-compatible inference provider

## Installation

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

### Commands

| Input | Action |
|---|---|
| `<text>` | Send to the current model |
| `/help` | Show commands |
| `/models` | List all configured models |
| `/1`, `/2`, `/3`, … | Switch to model N |
| `/status` | Show current model and URL |
| `>dir` | Run a PowerShell command without leaving the REPL |
| `exit` / `quit` / `q` | Exit |

## Customization

Three environment variables let you tune INFERX without editing the script:

| Variable | Default | Purpose |
|---|---|---|
| `INFERX_USER` | `$env:USERNAME` | Name shown in the REPL prompt |
| `INFERX_CONFIG` | `%USERPROFILE%\.config\opencode\opencode.jsonc` | Path to your provider config |
| `INFERX_DEFAULT_MODEL` | first model in your config | Pre-select a specific `provider/model` on launch |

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
