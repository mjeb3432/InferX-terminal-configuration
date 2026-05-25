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

# ── Banner ─────────────────────────────────────────────────────────
$w = $host.UI.RawUI.WindowSize.Width
if ($w -gt 0) {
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
    Write-Host "  Model: $($x.Model)" -ForegroundColor Yellow
    Write-Host "  Provider: $($x.Id)" -ForegroundColor DarkGray
    Write-Host "  URL: $($x.URL)" -ForegroundColor DarkGray
    Write-Host $ht -ForegroundColor DarkGray
    Write-Host ""
}

# ── AI API call ────────────────────────────────────────────────────
function Call-AI($msg) {
    $jsonBody = @{
        model       = $script:M
        messages    = @(@{role = 'user'; content = $msg})
        max_tokens  = 1024
        temperature = 0.7
    } | ConvertTo-Json -Compress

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
    return $parsed.choices[0].message.content
}

# ── Slash command handler ─────────────────────────────────────────
function Handle-Cmd($line) {
    $f = $line.Trim()
    $keys = $script:provKeys

    if ($f -eq '/help' -or $f -eq '/h') {
        Write-Host ""
        Write-Host "=== InferX Commands ===" -ForegroundColor Yellow
        Write-Host "  /models         List all models"
        Write-Host "  /1 /2 /3 ...    Switch to that model"
        Write-Host "  /status         Show current model"
        Write-Host "  /help           Show this help"
        Write-Host "  ><command>      Run a PowerShell command"
        Write-Host "  exit/quit/q     Exit INFERX CLI"
        Write-Host "  <text>          Send to AI API"
        Write-Host ""
        return
    }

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

    if ($f -eq '/status') {
        Write-Host "`nCurrent: $($script:P)/$($script:M)" -ForegroundColor Yellow
        Write-Host "URL: $($script:U)`n" -ForegroundColor Cyan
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

    Write-Host "`nUnknown command. /help for options.`n" -ForegroundColor DarkRed
}

# ── REPL loop ──────────────────────────────────────────────────────
Write-Host " Commands: /help | ><ps-cmd> | exit | <text>" -ForegroundColor DarkGray
Write-Host ""

$script:history = @()

while ($true) {
    $in = Read-Host "`nInferX ($script:User)"

    if ([string]::IsNullOrWhiteSpace($in)) { continue }

    # Exit
    if ($in -eq 'exit' -or $in -eq 'quit' -or $in -eq 'q') {
        Write-Host ""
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

    # AI query
    Write-Host ""
    try {
        $resp = Call-AI $in
        Write-Host $resp
    } catch {
        Write-Host "INFERX API error: $_" -ForegroundColor DarkRed
    }
}

Write-Host "Exiting INFERX. Goodbye!" -ForegroundColor Yellow
