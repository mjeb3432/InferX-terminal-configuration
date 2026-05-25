# AGENTS.md — INFERX install runbook

**Audience:** AI coding agents (Claude Code, OpenCode, Cursor, etc.) invoked by a user who says some variant of *"set up INFERX on my machine."*

**Outcome you must produce:** the user can open any PowerShell window, type `INFERX`, and land in a working REPL with the banner, the 28 slash commands, and at least one configured AI model.

---

## 0. Hard rules — read before doing anything

1. **Never hardcode or echo back an API key** in any file, commit, message, or PR. Keys are read from the user once and written only to `~\.config\opencode\opencode.jsonc`, which is `.gitignore`'d in this repo.
2. **Never commit `opencode.jsonc`**. If you see it staged, unstage and warn the user.
3. **Refuse to proceed if the OS is not Windows.** This config is PowerShell-specific.
4. **Confirm with the user before modifying `$PROFILE`.** That file affects every PowerShell session they open. Always back it up first.
5. **`config.ps1` must be saved with a UTF-8 BOM.** Windows PowerShell 5.1 reads BOM-less files as Windows-1252, which mangles the Unicode banner and throws parser errors. The committed version in this repo already has a BOM — preserve it on any file write.
6. **Do not rename or move `opencode.jsonc.example`.** It's referenced by the no-providers error message inside `config.ps1`.

---

## 1. Prerequisites — verify these first

Run each check. If any fail, stop and tell the user what's missing.

```powershell
# OS
[Environment]::OSVersion.Platform   # must be 'Win32NT'

# PowerShell version (5.1 minimum; 7+ recommended)
$PSVersionTable.PSVersion

# Git
(Get-Command git -ErrorAction SilentlyContinue).Source
```

---

## 2. Gather user preferences (ask once, all at once)

Ask the user the following. Use the defaults in parentheses if they don't care.

| Preference | Default | Notes |
|---|---|---|
| Install location | `~\OneDrive\Desktop\InferX-terminal-configuration` | Where to clone the repo |
| Provider name | — | A short slug, e.g. `openai`, `together`, `groq`, `openrouter`, `vllm-local` |
| Base URL | — | The OpenAI-compatible endpoint, e.g. `https://api.openai.com/v1` |
| API key | — | Read once. Write only to `opencode.jsonc`. Never log or echo. |
| Model id(s) | — | One or more model names the provider exposes |
| Context window per model | — | Integer; used for the `/models` display |
| Prompt name | `$env:USERNAME` | Override via `$env:INFERX_USER` if user wants a custom prompt label |
| Default model on launch | first declared in `opencode.jsonc` | Override via `$env:INFERX_DEFAULT_MODEL` (format: `provider/model`) |

---

## 3. Clone the repo

```powershell
$dest = "<install-location-from-step-2>"
if (Test-Path $dest) {
    git -C $dest pull --ff-only origin main
} else {
    git clone https://github.com/mjeb3432/InferX-terminal-configuration.git $dest
}
```

---

## 4. Verify BOM and parse-clean script

```powershell
$cfg = Join-Path $dest "config.ps1"

# BOM check
$first3 = [System.IO.File]::ReadAllBytes($cfg) | Select-Object -First 3
if ($first3[0] -ne 0xEF -or $first3[1] -ne 0xBB -or $first3[2] -ne 0xBF) {
    # Local repair: prepend BOM
    $bytes = [System.IO.File]::ReadAllBytes($cfg)
    $bom = [byte[]](0xEF, 0xBB, 0xBF)
    [System.IO.File]::WriteAllBytes($cfg, $bom + $bytes)
}

# Parse check
$errs = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($cfg, [ref]$null, [ref]$errs)
if ($errs) { throw "Parser errors: $($errs | ForEach-Object Message)" }
```

If the BOM check needed to repair the file, **open a GitHub issue or PR** so the upstream is fixed — local-only repair masks the real bug.

---

## 5. Create `opencode.jsonc` from the example (the only place the API key lives)

```powershell
$ocDir = "$env:USERPROFILE\.config\opencode"
$ocFile = Join-Path $ocDir "opencode.jsonc"
New-Item -ItemType Directory -Path $ocDir -Force | Out-Null
```

If `$ocFile` already exists, **read it and ask the user** whether to add a new provider entry or leave it alone. Never overwrite without consent.

Otherwise, copy from `opencode.jsonc.example` in the repo and replace placeholders with user-provided values from step 2:

```powershell
$example = Join-Path $dest "opencode.jsonc.example"
Copy-Item $example $ocFile
# Then edit $ocFile to replace YOUR_API_KEY_HERE, baseURL, provider/model names
```

The schema is:

```jsonc
{
  "provider": {
    "<provider-slug>": {
      "options": {
        "baseURL": "<base-url>",
        "apiKey": "<api-key>"
      },
      "models": {
        "<model-id>": {
          "limit": { "context": <context-window-integer> }
        }
      }
    }
  }
}
```

After writing, confirm by re-reading the file but print only provider/model names and that the key length is > 0. **Do not print the key.**

---

## 6. Add the `INFERX` launcher function to `$PROFILE`

First back up:

```powershell
$profilePath = $PROFILE.CurrentUserCurrentHost
if (Test-Path $profilePath) {
    Copy-Item $profilePath "$profilePath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
} else {
    New-Item -ItemType File -Path $profilePath -Force | Out-Null
}
```

Check whether an `INFERX` function already exists. If yes, ask the user before replacing. If no, append (substitute `<install-location>` with the absolute path you cloned to):

```powershell
function INFERX {
    $config = "<install-location>\config.ps1"
    if (-not (Test-Path $config)) {
        Write-Host "INFERX config not found at: $config" -ForegroundColor DarkRed
        return
    }
    $q = '"' + $config.Replace('"', '\"') + '"'
    Start-Process powershell -ArgumentList "-NoProfile","-NoExit","-Command",". $q" -WorkingDirectory $PWD
}
```

The `-NoProfile` flag is intentional — INFERX runs in a clean shell without re-loading the user's profile.

If the user wants the prompt name, config path, default model, or session directory customized, ALSO append (only the lines they want set):

```powershell
$env:INFERX_USER          = "<their-preferred-name>"     # else defaults to Windows username
$env:INFERX_CONFIG        = "<custom-opencode.jsonc-path>"
$env:INFERX_DEFAULT_MODEL = "<provider/model>"
$env:INFERX_SESSION_DIR   = "<where /save writes>"
```

Then syntax-check the modified profile:

```powershell
$errs = $null
$null = [System.Management.Automation.Language.Parser]::ParseFile($profilePath, [ref]$null, [ref]$errs)
if ($errs) { throw "Profile has parser errors after edit: $($errs | ForEach-Object Message)" }
```

---

## 7. Smoke-test

Run this in a fresh child PowerShell to confirm the function and config resolve correctly (does **not** launch the REPL — just verifies wiring):

```powershell
powershell -NoProfile -Command "& { . '$($PROFILE.CurrentUserCurrentHost)'; if (Get-Command INFERX -ErrorAction SilentlyContinue) { Write-Output 'INFERX function: OK' } else { Write-Output 'INFERX function: MISSING' }; Write-Output ('Config file: ' + (Test-Path '<install-location>\config.ps1')) }"
```

Both lines must report `OK` / `True`.

---

## 8. Hand off to the user

Tell them:

- Open a new PowerShell window and type `INFERX` to launch.
- Type `/help` to see all 28 commands.
- The repo is at `<install-location>`. To update: `git -C <install-location> pull`.
- Their API key lives only at `~\.config\opencode\opencode.jsonc`. To add more providers/models, edit that file and restart INFERX.
- They can tune the prompt name, config path, default model, and session dir via the four `INFERX_*` env vars (see [README.md](README.md#customization)).

Do **not** show the API key in your final summary.

---

## Troubleshooting (use if something fails)

| Symptom | Cause | Fix |
|---|---|---|
| Parser errors with mojibake characters (`â•‘`, `â–ˆ`) | `config.ps1` saved without UTF-8 BOM | Re-run the BOM repair from step 4 |
| `Config error: …` on launch | `opencode.jsonc` is malformed JSON | Validate the JSON; check for trailing commas the user added |
| `INFERX: No providers configured. See opencode.jsonc.example…` | `opencode.jsonc` exists but has no usable provider | Confirm at least one provider has both `options.baseURL`, `options.apiKey`, and a model under `models` |
| `INFERX config not found at: …` | The clone was moved or deleted | Re-clone to the path the function expects, or update the function to a new path |
| INFERX function not recognized | Current shell pre-dates the profile edit | Open a new PowerShell window |

---

## What this repo is

INFERX is a single-file PowerShell REPL (`config.ps1`) that calls any OpenAI-compatible chat completions API (OpenAI, Together, Groq, OpenRouter, vLLM, LM Studio, etc.). It adds 28 slash commands across session control, state inspection, generation params, multi-turn conversation, prompt templates, PowerShell + git integration, and session persistence. Provider config lives outside the repo in `opencode.jsonc`.

This is the **generalized public version** — env-var-driven, no personal defaults. The personal upstream is [InferX-Windows-Terminal-Config](https://github.com/mjeb3432/InferX-Windows-Terminal-Config); this one is for anyone else.

See [README.md](README.md) for the full command reference and customization guide.
