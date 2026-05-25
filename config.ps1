# INFERX Terminal — Custom CLI REPL
# ==================================

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

# ── User customization ─────────────────────────────────────────────
# Prompt name shown in the REPL (e.g. "InferX (alice)"). Set $env:INFERX_USER
# to override; defaults to your Windows username.
$script:User = if ($env:INFERX_USER) { $env:INFERX_USER } else { $env:USERNAME }

# ── Model/provider config ──────────────────────────────────────────
# Path to opencode.jsonc. Set $env:INFERX_CONFIG to override the default.
$oc = if ($env:INFERX_CONFIG) { $env:INFERX_CONFIG } else { "$env:USERPROFILE\.config\opencode\opencode.jsonc" }
$script:provMap = @{}
$script:provKeys = @()
if (Test-Path $oc) {
    try {
        $cfg = Get-Content $oc -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($pr in $cfg.provider.PSObject.Properties) {
            if ($pr.Name -eq 'default') { continue }
            foreach ($md in $pr.Value.models.PSObject.Properties) {
                $k = "$($pr.Name)/$($md.Name)"
                $script:provMap[$k] = @{
                    Id    = $pr.Name
                    Model = $md.Name
                    URL   = $pr.Value.options.baseURL
                    Key   = $pr.Value.options.apiKey
                    Ctx   = $md.Value.limit.context
                }
                $script:provKeys += $k
            }
        }
    } catch { Write-Host "Config error: $_" -ForegroundColor DarkRed }
}

if ($script:provKeys.Count -eq 0) {
    Write-Host ""
    Write-Host "INFERX: No providers configured." -ForegroundColor Yellow
    Write-Host "  Create $oc with at least one provider."
    Write-Host "  See opencode.jsonc.example in this repo for the expected schema."
    Write-Host ""
    return
}

# Pick the starting model: $env:INFERX_DEFAULT_MODEL if set and valid,
# otherwise the first model declared in opencode.jsonc.
$cur = if ($env:INFERX_DEFAULT_MODEL -and $script:provMap.ContainsKey($env:INFERX_DEFAULT_MODEL)) {
    $env:INFERX_DEFAULT_MODEL
} else {
    $script:provKeys[0]
}
$x = $script:provMap[$cur]

$script:I = $cur
$script:P = $x.Id
$script:M = $x.Model
$script:U = $x.URL
$script:K = $x.Key

# ── REPL state ─────────────────────────────────────────────────────
$script:Temp           = 0.7
$script:MaxTokens      = 1024
$script:SystemMsg      = $null
$script:ContextMode    = $false   # multi-turn off by default
$script:Conversation   = @()      # @{role; content} entries when ContextMode is on
$script:PromptHistory  = @()      # all user prompts this session
$script:LastUserMsg    = $null
$script:LastResponse   = $null
$script:ShouldExit     = $false
$script:SessionDir     = if ($env:INFERX_SESSION_DIR) { $env:INFERX_SESSION_DIR } else { "$env:USERPROFILE\.config\opencode\sessions" }

# ── Banner ─────────────────────────────────────────────────────────
function Show-Banner {
    $w = $host.UI.RawUI.WindowSize.Width
    if ($w -le 0) { return }
    Clear-Host
    $host.UI.RawUI.WindowTitle = "INFERX - $script:M"

    Write-Host "  ●" -ForegroundColor Red -NoNewline
    Write-Host " ●" -ForegroundColor Yellow -NoNewline
    Write-Host " ●" -ForegroundColor Green -NoNewline
    Write-Host "  InferX" -ForegroundColor White
    Write-Host ""

    $pad = [Math]::Max(0, ([Math]::Min($w, 120) - 62) / 2)
    Write-Host (" " * $pad + "██╗███╗   ██╗███████╗███████╗██████╗ ██╗  ██╗") -ForegroundColor Cyan
    Write-Host (" " * $pad + "██║████╗  ██║██╔════╝██╔════╝██╔══██╗╚██╗██╔╝") -ForegroundColor Cyan
    Write-Host (" " * $pad + "██║██╔██╗ ██║█████╗  █████╗  ██████╔╝ ╚███╔╝") -ForegroundColor Cyan
    Write-Host (" " * $pad + "██║██║╚██╗██║██╔══╝  ██╔══╝  ██╔══██╗ ██╔██╗") -ForegroundColor Cyan
    Write-Host (" " * $pad + "██║██║ ╚████║██║     ███████╗██║  ██║██╔╝ ██╗") -ForegroundColor Cyan
    Write-Host (" " * $pad + "╚═╝╚═╝  ╚═══╝╚═╝     ╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝") -ForegroundColor Cyan
    Write-Host ""

    $ht = "=" * $w
    Write-Host $ht -ForegroundColor DarkGray
    Write-Host "  Model: $script:M" -ForegroundColor Yellow
    Write-Host "  Provider: $script:P" -ForegroundColor DarkGray
    Write-Host "  URL: $script:U" -ForegroundColor DarkGray
    Write-Host $ht -ForegroundColor DarkGray
    Write-Host ""
}
Show-Banner

# ── AI API call ────────────────────────────────────────────────────
function Call-AI($msg) {
    # Build the message array: optional system + (conversation history if context on) + new user msg
    $messages = @()
    if ($script:SystemMsg) {
        $messages += @{ role = 'system'; content = $script:SystemMsg }
    }
    if ($script:ContextMode) {
        foreach ($turn in $script:Conversation) { $messages += $turn }
    }
    $messages += @{ role = 'user'; content = $msg }

    $jsonBody = @{
        model       = $script:M
        messages    = $messages
        max_tokens  = $script:MaxTokens
        temperature = $script:Temp
    } | ConvertTo-Json -Depth 10 -Compress

    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($jsonBody)
    $wr = [System.Net.WebRequest]::Create("$script:U/chat/completions")
    $wr.Method = 'POST'
    $wr.ContentType = 'application/json'
    $wr.Headers.Add('Authorization', "Bearer $script:K")
    $wr.ContentLength = $bytes.Length
    $wr.Timeout = 30000
    $ws = $wr.GetRequestStream()
    $ws.Write($bytes, 0, $bytes.Length)
    $ws.Close()
    $rs = $wr.GetResponse()
    $sr = New-Object System.IO.StreamReader($rs.GetResponseStream(), [System.Text.Encoding]::UTF8)
    $json = $sr.ReadToEnd()
    $sr.Close(); $rs.Close()

    $parsed = $json | ConvertFrom-Json
    $reply = $parsed.choices[0].message.content

    # Persist to conversation if multi-turn is on
    if ($script:ContextMode) {
        $script:Conversation += @{ role = 'user';      content = $msg }
        $script:Conversation += @{ role = 'assistant'; content = $reply }
    }
    $script:LastUserMsg  = $msg
    $script:LastResponse = $reply
    return $reply
}

# Wrap a user message → call AI → print → track history (used by bare text + templates)
function Send-AI($msg) {
    Write-Host ""
    try {
        $resp = Call-AI $msg
        Write-Host $resp
    } catch {
        Write-Host "INFERX API error: $_" -ForegroundColor DarkRed
    }
}

# ── Slash command handler ─────────────────────────────────────────
function Handle-Cmd($line) {
    $f = $line.Trim()
    $keys = $script:provKeys

    # ── Session control ───────────────────────────────────────────
    if ($f -eq '/help' -or $f -eq '/h') {
        Write-Host ""
        Write-Host "=== InferX Commands ===" -ForegroundColor Yellow
        Write-Host ""
        Write-Host "Session" -ForegroundColor Cyan
        Write-Host "  /help                 This list"
        Write-Host "  /clear                Clear the screen"
        Write-Host "  /banner               Re-show the INFERX banner"
        Write-Host "  /exit | /quit | /q    Exit INFERX (also bare 'exit', 'quit', 'q')"
        Write-Host ""
        Write-Host "State" -ForegroundColor Cyan
        Write-Host "  /status               Full state dump"
        Write-Host "  /url                  Current API URL"
        Write-Host "  /provider             Current provider id"
        Write-Host "  /models               List all configured models"
        Write-Host "  /1 /2 /3 ...          Switch to model N"
        Write-Host ""
        Write-Host "Generation params" -ForegroundColor Cyan
        Write-Host "  /temp <0..2>          Set temperature"
        Write-Host "  /tokens <n>           Set max_tokens"
        Write-Host "  /system <msg>         Set system message"
        Write-Host "  /system clear|show    Clear or display the system message"
        Write-Host ""
        Write-Host "Conversation" -ForegroundColor Cyan
        Write-Host "  /context on|off|show  Multi-turn memory toggle"
        Write-Host "  /forget               Clear conversation history"
        Write-Host "  /history              List prior prompts this session"
        Write-Host "  /redo                 Re-send the last prompt"
        Write-Host "  /copy                 Copy last AI response to clipboard"
        Write-Host ""
        Write-Host "Prompt templates" -ForegroundColor Cyan
        Write-Host "  /explain <text>       Ask for a clear explanation"
        Write-Host "  /summarize <text>     Ask for a concise summary"
        Write-Host "  /translate <lang> <t> Translate text to <lang>"
        Write-Host "  /code <task>          Ask for code that does <task>"
        Write-Host "  /review <text>        Ask for a code/text review"
        Write-Host "  /debug <text>         Ask for debugging help"
        Write-Host ""
        Write-Host "PowerShell + git" -ForegroundColor Cyan
        Write-Host "  /run <ps-cmd>         Run a PowerShell command (same as > prefix)"
        Write-Host "  >  <ps-cmd>           Shorthand for /run"
        Write-Host "  /diff                 git diff -> ask AI to summarize"
        Write-Host "  /why <ps-cmd>         Ask AI what a PS command does"
        Write-Host ""
        Write-Host "Persistence" -ForegroundColor Cyan
        Write-Host "  /save <name>          Save conversation to ~/.config/opencode/sessions/<name>.json"
        Write-Host "  /export <file.md>     Export conversation to a markdown file"
        Write-Host ""
        Write-Host "Default: any other text is sent to the current model." -ForegroundColor DarkGray
        Write-Host ""
        return
    }

    if ($f -eq '/clear') { Clear-Host; return }
    if ($f -eq '/banner') { Show-Banner; return }
    if ($f -eq '/exit' -or $f -eq '/quit' -or $f -eq '/q') {
        $script:ShouldExit = $true
        return
    }

    # ── State inspection ──────────────────────────────────────────
    if ($f -eq '/status') {
        Write-Host ""
        Write-Host "=== InferX Status ===" -ForegroundColor Yellow
        Write-Host "  Model       : $script:M" -ForegroundColor White
        Write-Host "  Provider    : $script:P"
        Write-Host "  URL         : $script:U"
        Write-Host "  Temperature : $script:Temp"
        Write-Host "  Max tokens  : $script:MaxTokens"
        $sys = if ($script:SystemMsg) { $script:SystemMsg } else { '(none)' }
        Write-Host "  System msg  : $sys"
        $ctx = if ($script:ContextMode) { "on ($($script:Conversation.Count / 2) turns)" } else { 'off' }
        Write-Host "  Context     : $ctx"
        Write-Host "  Prompts run : $($script:PromptHistory.Count)"
        Write-Host ""
        return
    }
    if ($f -eq '/url')      { Write-Host "`n$script:U`n" -ForegroundColor Cyan; return }
    if ($f -eq '/provider') { Write-Host "`n$script:P`n" -ForegroundColor Cyan; return }

    # ── Models ────────────────────────────────────────────────────
    if ($f -eq '/models' -or $f -eq '/ms') {
        Write-Host ""
        Write-Host "=== InferX Models ===" -ForegroundColor Yellow
        for ($i = 0; $i -lt $keys.Count; $i++) {
            $kk = $keys[$i]; $pv = $script:provMap[$kk]
            $is = if ($pv.Id -eq $script:P -and $pv.Model -eq $script:M) { " *current" } else { "" }
            $c = $pv.Ctx
            $n = if ($c -match 'M') { $c } else { "$([math]::Round([int]$c / 1KB))K" }
            $clr = if ($pv.Model -eq $script:M) { 'Green' } else { 'White' }
            Write-Host "  [$($i+1)] $($pv.Model)  ($n)   $($pv.Id)   $is" -ForegroundColor $clr
        }
        Write-Host "`nType /1 /2 /3 to switch.`n" -ForegroundColor Cyan
        return
    }
    if ($f -match '^/(\d+)$') {
        $n = [int]$Matches[1] - 1
        if ($n -ge 0 -and $n -lt $keys.Count) {
            $kk = $keys[$n]; $pv = $script:provMap[$kk]
            $script:I = $kk; $script:P = $pv.Id; $script:M = $pv.Model
            $script:U = $pv.URL; $script:K = $pv.Key
            $host.UI.RawUI.WindowTitle = "INFERX - $($pv.Model)"
            Write-Host "`nSwitched to $($pv.Id)/$($pv.Model)`n" -ForegroundColor Green
        } else {
            Write-Host "`nInvalid number.`n" -ForegroundColor DarkRed
        }
        return
    }

    # ── Generation params ─────────────────────────────────────────
    if ($f -match '^/temp\s+(.+)$') {
        $v = $Matches[1].Trim()
        try {
            $t = [double]$v
            if ($t -lt 0 -or $t -gt 2) { Write-Host "`nTemperature must be 0..2.`n" -ForegroundColor DarkRed; return }
            $script:Temp = $t
            Write-Host "`nTemperature -> $script:Temp`n" -ForegroundColor Green
        } catch { Write-Host "`nInvalid temperature.`n" -ForegroundColor DarkRed }
        return
    }
    if ($f -match '^/tokens\s+(\d+)$') {
        $n = [int]$Matches[1]
        if ($n -le 0) { Write-Host "`nmax_tokens must be > 0.`n" -ForegroundColor DarkRed; return }
        $script:MaxTokens = $n
        Write-Host "`nmax_tokens -> $script:MaxTokens`n" -ForegroundColor Green
        return
    }
    if ($f -match '^/system(?:\s+(.+))?$') {
        $arg = if ($Matches[1]) { $Matches[1].Trim() } else { '' }
        if ($arg -eq '' -or $arg -eq 'show') {
            $sys = if ($script:SystemMsg) { $script:SystemMsg } else { '(none)' }
            Write-Host "`nSystem: $sys`n" -ForegroundColor Cyan
        } elseif ($arg -eq 'clear' -or $arg -eq 'off' -or $arg -eq 'none') {
            $script:SystemMsg = $null
            Write-Host "`nSystem message cleared.`n" -ForegroundColor Green
        } else {
            $script:SystemMsg = $arg
            Write-Host "`nSystem message set.`n" -ForegroundColor Green
        }
        return
    }

    # ── Conversation ──────────────────────────────────────────────
    if ($f -match '^/context(?:\s+(.+))?$') {
        $arg = if ($Matches[1]) { $Matches[1].Trim().ToLower() } else { 'show' }
        if ($arg -eq 'on') {
            $script:ContextMode = $true
            Write-Host "`nMulti-turn context: ON`n" -ForegroundColor Green
        } elseif ($arg -eq 'off') {
            $script:ContextMode = $false
            Write-Host "`nMulti-turn context: OFF (history kept; /forget to clear)`n" -ForegroundColor Yellow
        } elseif ($arg -eq 'show') {
            $s = if ($script:ContextMode) { "ON ($($script:Conversation.Count / 2) turns)" } else { 'OFF' }
            Write-Host "`nContext: $s`n" -ForegroundColor Cyan
        } else {
            Write-Host "`nUsage: /context on|off|show`n" -ForegroundColor DarkRed
        }
        return
    }
    if ($f -eq '/forget') {
        $script:Conversation = @()
        Write-Host "`nConversation history cleared.`n" -ForegroundColor Green
        return
    }
    if ($f -eq '/history') {
        if ($script:PromptHistory.Count -eq 0) {
            Write-Host "`nNo prompts yet.`n" -ForegroundColor DarkGray
            return
        }
        Write-Host ""
        Write-Host "=== Prompt history ===" -ForegroundColor Yellow
        for ($i = 0; $i -lt $script:PromptHistory.Count; $i++) {
            $p = $script:PromptHistory[$i]
            $short = if ($p.Length -gt 100) { $p.Substring(0, 97) + '...' } else { $p }
            Write-Host ("  [{0}] {1}" -f ($i + 1), $short)
        }
        Write-Host ""
        return
    }
    if ($f -eq '/redo') {
        if (-not $script:LastUserMsg) {
            Write-Host "`nNothing to redo.`n" -ForegroundColor DarkRed
            return
        }
        Write-Host "`n(redo) $script:LastUserMsg" -ForegroundColor DarkGray
        Send-AI $script:LastUserMsg
        $script:PromptHistory += $script:LastUserMsg
        return
    }
    if ($f -eq '/copy') {
        if (-not $script:LastResponse) {
            Write-Host "`nNothing to copy.`n" -ForegroundColor DarkRed
            return
        }
        try {
            Set-Clipboard -Value $script:LastResponse
            Write-Host "`nCopied $($script:LastResponse.Length) chars to clipboard.`n" -ForegroundColor Green
        } catch {
            Write-Host "`nClipboard unavailable: $_`n" -ForegroundColor DarkRed
        }
        return
    }

    # ── Prompt templates ──────────────────────────────────────────
    if ($f -match '^/explain\s+(.+)$') {
        $t = $Matches[1]
        Send-AI "Explain the following clearly and concisely:`n`n$t"
        $script:PromptHistory += $f
        return
    }
    if ($f -match '^/summarize\s+(.+)$') {
        $t = $Matches[1]
        Send-AI "Summarize the following in a few sentences. Keep the key facts.`n`n$t"
        $script:PromptHistory += $f
        return
    }
    if ($f -match '^/translate\s+(\S+)\s+(.+)$') {
        $lang = $Matches[1]; $t = $Matches[2]
        Send-AI "Translate the following text to ${lang}. Reply with only the translation, no commentary.`n`n$t"
        $script:PromptHistory += $f
        return
    }
    if ($f -match '^/code\s+(.+)$') {
        $task = $Matches[1]
        Send-AI "Write code that does the following: $task`n`nReply with a single code block first (in the most appropriate language), then a brief explanation."
        $script:PromptHistory += $f
        return
    }
    if ($f -match '^/review\s+(.+)$') {
        $t = $Matches[1]
        Send-AI "Review the following code or text. Identify issues (correctness, security, style, performance) and suggest improvements. Be specific.`n`n$t"
        $script:PromptHistory += $f
        return
    }
    if ($f -match '^/debug\s+(.+)$') {
        $t = $Matches[1]
        Send-AI "Help me debug the following. Identify the most likely cause and suggest the fix.`n`n$t"
        $script:PromptHistory += $f
        return
    }

    # ── PowerShell + git integration ──────────────────────────────
    if ($f -match '^/run\s+(.+)$') {
        $cmd = $Matches[1]
        try { Invoke-Expression $cmd } catch { Write-Host "PS Error: $_" -ForegroundColor DarkRed }
        return
    }
    if ($f -eq '/diff') {
        try {
            $diff = git diff 2>&1 | Out-String
            if (-not $diff -or $diff.Trim() -eq '') {
                Write-Host "`nNo unstaged diff. Try staged: 'git diff --cached'.`n" -ForegroundColor DarkGray
                return
            }
            Send-AI "Summarize this git diff in plain language. Group changes by file, highlight risks, and call out anything that looks wrong:`n`n``````diff`n$diff`n``````"
            $script:PromptHistory += $f
        } catch {
            Write-Host "`ngit not available or not in a repo: $_`n" -ForegroundColor DarkRed
        }
        return
    }
    if ($f -match '^/why\s+(.+)$') {
        $cmd = $Matches[1]
        Send-AI "Explain what this PowerShell command does, what its flags mean, and any side effects or gotchas:`n`n``````powershell`n$cmd`n``````"
        $script:PromptHistory += $f
        return
    }

    # ── Persistence ───────────────────────────────────────────────
    if ($f -match '^/save\s+(\S+)$') {
        $name = $Matches[1] -replace '[^a-zA-Z0-9_\-]', '_'
        if (-not (Test-Path $script:SessionDir)) {
            New-Item -ItemType Directory -Path $script:SessionDir -Force | Out-Null
        }
        $path = Join-Path $script:SessionDir "$name.json"
        $payload = @{
            saved_at      = (Get-Date).ToString('o')
            model         = $script:M
            provider      = $script:P
            temperature   = $script:Temp
            max_tokens    = $script:MaxTokens
            system        = $script:SystemMsg
            context_mode  = $script:ContextMode
            conversation  = $script:Conversation
            prompt_history = $script:PromptHistory
        }
        try {
            $payload | ConvertTo-Json -Depth 10 | Set-Content -Path $path -Encoding UTF8
            Write-Host "`nSaved -> $path`n" -ForegroundColor Green
        } catch {
            Write-Host "`nSave failed: $_`n" -ForegroundColor DarkRed
        }
        return
    }
    if ($f -match '^/export\s+(.+)$') {
        $file = $Matches[1].Trim('"').Trim("'")
        $lines = @()
        $lines += "# INFERX session export"
        $lines += ""
        $lines += "- Model: $script:M"
        $lines += "- Provider: $script:P"
        $lines += "- Exported: $((Get-Date).ToString('o'))"
        $lines += ""
        if ($script:Conversation.Count -eq 0 -and $script:PromptHistory.Count -eq 0) {
            $lines += "_No conversation history._"
        } elseif ($script:Conversation.Count -gt 0) {
            foreach ($turn in $script:Conversation) {
                $role = if ($turn.role -eq 'user') { '## You' } else { '## InferX' }
                $lines += $role
                $lines += ""
                $lines += $turn.content
                $lines += ""
            }
        } else {
            $lines += "## Prompts (single-turn mode, responses not retained)"
            $lines += ""
            foreach ($p in $script:PromptHistory) {
                $lines += "- $p"
            }
        }
        try {
            $lines -join "`r`n" | Set-Content -Path $file -Encoding UTF8
            Write-Host "`nExported -> $file`n" -ForegroundColor Green
        } catch {
            Write-Host "`nExport failed: $_`n" -ForegroundColor DarkRed
        }
        return
    }

    Write-Host "`nUnknown command. /help for options.`n" -ForegroundColor DarkRed
}

# ── REPL loop ──────────────────────────────────────────────────────
Write-Host " Commands: /help | ><ps-cmd> | exit | <text>" -ForegroundColor DarkGray
Write-Host ""

while (-not $script:ShouldExit) {
    $in = Read-Host "`nInferX ($script:User)"

    if ([string]::IsNullOrWhiteSpace($in)) { continue }

    # Exit (bare words)
    if ($in -eq 'exit' -or $in -eq 'quit' -or $in -eq 'q') {
        break
    }

    # PS command passthrough
    if ($in -match '^>(.*)') {
        $cmd = $Matches[1].Trim()
        if ($cmd) {
            try { Invoke-Expression $cmd } catch { Write-Host "PS Error: $_" -ForegroundColor DarkRed }
        }
        continue
    }

    # Slash command
    if ($in -match '^/') {
        Handle-Cmd $in
        continue
    }

    # AI query (bare text)
    Send-AI $in
    $script:PromptHistory += $in
}

Write-Host ""
Write-Host "Exiting INFERX. Goodbye!" -ForegroundColor Yellow
