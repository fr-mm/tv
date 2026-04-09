<#
.SYNOPSIS
    Roku TV Remote Control CLI for PowerShell
.DESCRIPTION
    Control your Philco Roku TV over the local network using the
    Roku External Control Protocol (ECP).
.NOTES
    Author : Chico
    Version: 1.2
    Requires: PowerShell 5.1+, Roku TV with 'Control by mobile apps' enabled
#>

param(
    [Parameter(Position = 0)]
    [string]$Command,

    [Parameter(Position = 1, ValueFromRemainingArguments)]
    [string[]]$Args
)

# -- Configuration --
$CONFIG_FILE = Join-Path $env:USERPROFILE '.tv-config'
$ALIASES_FILE = Join-Path $env:USERPROFILE '.tv-aliases'
$TV_PORT = 8060

function Get-TvAliases {
    if (Test-Path $ALIASES_FILE) {
        return (Get-Content $ALIASES_FILE -Raw | ConvertFrom-Json)
    }
    return @{}
}

function Save-TvAliases {
    param($Aliases)
    $Aliases | ConvertTo-Json | Set-Content -Path $ALIASES_FILE
}

function Resolve-TvIp {
    param([string]$Value)
    # If it looks like an IP, return as-is
    if ($Value -match '^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$') {
        return $Value
    }
    # Otherwise look up alias
    $aliases = Get-TvAliases
    $ip = $aliases.$Value
    if ($ip) { return $ip }
    return $null
}

if (Test-Path $CONFIG_FILE) {
    $TV_IP = (Get-Content $CONFIG_FILE -Raw).Trim()
}
else {
    $TV_IP = $null
}

if ($TV_IP) {
    $BASE = "http://$($TV_IP):$($TV_PORT)"
}
else {
    $BASE = $null
}

function Assert-Connected {
    if (-not $TV_IP) {
        Write-Err 'No TV configured. Run: tv connect [IP]'
        exit 1
    }
}

# -- Colors & Formatting --
function Write-Banner {
    Write-Host 'ROKU TV REMOTE v1.2 - Philco Roku TV Controller' -ForegroundColor Cyan
}

function Write-Success { param([string]$msg) Write-Host "OK: $msg" -ForegroundColor Green }
function Write-Info { param([string]$msg) Write-Host "INFO: $msg" -ForegroundColor DarkCyan }
function Write-Warn { param([string]$msg) Write-Host "WARN: $msg" -ForegroundColor Yellow }
function Write-Err { param([string]$msg) Write-Host "ERR: $msg" -ForegroundColor Red }

# -- HTTP Helpers --
function Send-Key {
    param([string]$Key)
    try {
        Invoke-WebRequest -Uri "$BASE/keypress/$Key" -Method Post -UseBasicParsing -TimeoutSec 5 | Out-Null
        return $true
    }
    catch {
        Write-Err "Failed to send key '$Key': $($_.Exception.Message)"
        return $false
    }
}

function Get-RokuData {
    param([string]$Endpoint)
    try {
        $response = Invoke-WebRequest -Uri "$BASE$Endpoint" -UseBasicParsing -TimeoutSec 5
        return ([xml]$response.Content)
    }
    catch {
        Write-Err "Failed to query '$Endpoint': $($_.Exception.Message)"
        return $null
    }
}

# -- Commands --

function Show-Help {
    Write-Banner
    Write-Host ''
    if ($TV_IP) {
        Write-Host "Connected to: $TV_IP" -ForegroundColor Green
    }
    else {
        Write-Host 'No TV connected. Run: tv connect [IP]' -ForegroundColor Yellow
    }
    Write-Host ''
    Write-Host 'USAGE:' -ForegroundColor White
    Write-Host '  tv <command> [arguments]'
    Write-Host ''
    Write-Host 'REMOTE CONTROL:' -ForegroundColor White
    Write-Host '  up, down, left, right     Navigation'
    Write-Host '  ok / select               Confirm selection'
    Write-Host '  back                      Go back'
    Write-Host '  home                      Home screen'
    Write-Host '  play / pause              Toggle play/pause'
    Write-Host '  fwd / rev                 Forward / Rewind'
    Write-Host '  replay                    Instant replay'
    Write-Host '  info                      Options / Info'
    Write-Host ''
    Write-Host 'POWER and VOLUME:' -ForegroundColor White
    Write-Host '  power                     Toggle power'
    Write-Host '  on / off                  Power on / off'
    Write-Host '  vol+ / vol- [steps]       Volume up/down (e.g., tv vol+ 5)'
    Write-Host '  mute                      Toggle mute'
    Write-Host ''
    Write-Host 'TV and INPUTS:' -ForegroundColor White
    Write-Host '  hdmi1, hdmi2, hdmi3, hdmi4  Switch HDMI input'
    Write-Host '  av / av1                  AV input'
    Write-Host '  tuner                     Tuner input'
    Write-Host ''
    Write-Host 'APPS:' -ForegroundColor White
    Write-Host '  apps                      List installed apps'
    Write-Host '  launch [name]             Launch an app'
    Write-Host '  active                    Show active app'
    Write-Host ''
    Write-Host 'SYSTEM:' -ForegroundColor White
    Write-Host '  connect [IP or alias]     Connect to a TV'
    Write-Host '  list                      Scan network for Roku TVs'
    Write-Host '  alias [name] [IP]         Save a named TV'
    Write-Host '  alias remove [name]       Remove a saved TV'
    Write-Host '  alias                     List saved TVs'
    Write-Host '  status                    Check TV connectivity'
    Write-Host '  info                      Device information'
    Write-Host '  remote                    Interactive remote mode'
    Write-Host '  type [text]               Type text on screen'
    Write-Host ''
}

function Get-DeviceInfo {
    Assert-Connected
    $xml = Get-RokuData '/query/device-info'
    if (-not $xml) { return }

    $dev = $xml.'device-info'
    Write-Host 'DEVICE INFORMATION' -ForegroundColor Cyan
    
    $fields = @(
        @('Model', "$($dev.'friendly-model-name') ($($dev.'model-number'))"),
        @('Name', $dev.'friendly-device-name'),
        @('Vendor', $dev.'vendor-name'),
        @('Serial', $dev.'serial-number'),
        @('Software', $dev.'software-version'),
        @('Power State', $dev.'power-mode'),
        @('Network', $dev.'network-name')
    )

    foreach ($f in $fields) {
        if ($f[1]) {
            Write-Host "$($f[0].PadRight(15)): $($f[1])"
        }
    }
}

function Get-InstalledApps {
    Assert-Connected
    $xml = Get-RokuData '/query/apps'
    if (-not $xml) { return }

    $apps = $xml.apps.app
    Write-Host 'INSTALLED APPS' -ForegroundColor Cyan
    foreach ($app in $apps) {
        Write-Host "$($app.id.PadRight(10)) : $($app.'#text')"
    }
}

function Start-App {
    param([string]$AppQuery)
    
    if (-not $AppQuery) {
        Write-Err 'Usage: tv launch [app-name or app-id]'
        return
    }

    if ($AppQuery -match '^\d+$') {
        try {
            Invoke-WebRequest -Uri "$BASE/launch/$AppQuery" -Method Post -UseBasicParsing -TimeoutSec 5 | Out-Null
            Write-Success "Launched app ID: $AppQuery"
            return
        }
        catch {
            Write-Err "Failed to launch app ID '$AppQuery'"
            return
        }
    }

    $xml = Get-RokuData '/query/apps'
    if (-not $xml) { return }

    $match = $xml.apps.app | Where-Object { $_.'#text' -like "*$AppQuery*" } | Select-Object -First 1

    if ($match) {
        try {
            Invoke-WebRequest -Uri "$BASE/launch/$($match.id)" -Method Post -UseBasicParsing -TimeoutSec 5 | Out-Null
            Write-Success "Launching: $($match.'#text') (ID: $($match.id))"
        }
        catch {
            Write-Err "Failed to launch '$($match.'#text')'"
        }
    }
    else {
        Write-Err "No app found matching '$AppQuery'"
    }
}

function Get-ActiveApp {
    $xml = Get-RokuData '/query/active-app'
    if (-not $xml) { return }

    $app = $xml.'active-app'.app
    if ($app -and $app.'#text') {
        Write-Host 'ACTIVE APP' -ForegroundColor Cyan
        Write-Host "Name : $($app.'#text')"
        Write-Host "ID   : $($app.id)"
    }
    else {
        Write-Info 'No app currently active (Home screen).'
    }
}

function Send-Text {
    param([string]$Text)
    
    if (-not $Text) {
        Write-Err 'Usage: tv type [text]'
        return
    }

    Write-Info "Typing: $Text"
    foreach ($char in $Text.ToCharArray()) {
        $encoded = [System.Uri]::EscapeDataString($char)
        $success = Send-Key "Lit_$encoded"
        if (-not $success) {
            Write-Err "Failed at character '$char'"
            return
        }
        Start-Sleep -Milliseconds 50
    }
    Write-Success 'Text typed successfully.'
}

function Test-TvConnection {
    Assert-Connected
    try {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $response = Invoke-WebRequest -Uri "$BASE/query/device-info" -UseBasicParsing -TimeoutSec 3
        $sw.Stop()
        
        $xml = [xml]$response.Content
        $name = $xml.'device-info'.'friendly-device-name'
        $power = $xml.'device-info'.'power-mode'

        Write-Host 'CONNECTION STATUS' -ForegroundColor Green
        Write-Host "Status  : Connected"
        Write-Host "Device  : $name"
        Write-Host "Power   : $power"
        Write-Host "Latency : $($sw.ElapsedMilliseconds)ms"
    }
    catch {
        Write-Err "Disconnected: $($_.Exception.Message)"
    }
}

function Invoke-VolumeSteps {
    param([string]$Key, [int]$Steps)
    
    if ($Steps -le 0) { $Steps = 1 }
    if ($Steps -gt 50) { $Steps = 50 } # cap at 50 to prevent runaways

    for ($i = 0; $i -lt $Steps; $i++) {
        Invoke-WebRequest -Uri "$BASE/keypress/$Key" -Method Post -UseBasicParsing -ErrorAction SilentlyContinue | Out-Null
    }
}

function Find-RokuDevices {
    Write-Info 'Scanning network for Roku TVs...'

    $found = @{}

    # --- Phase 1: SSDP discovery ---
    try {
        $ssdpAddr = '239.255.255.250'
        $ssdpPort = 1900
        $searchMsg = "M-SEARCH * HTTP/1.1`r`nHost: $($ssdpAddr):$($ssdpPort)`r`nMan: `"ssdp:discover`"`r`nST: roku:ecp`r`nMX: 3`r`n`r`n"
        $msgBytes = [System.Text.Encoding]::UTF8.GetBytes($searchMsg)

        $udp = New-Object System.Net.Sockets.UdpClient
        $udp.Client.ReceiveTimeout = 3000
        $udp.Client.SetSocketOption([System.Net.Sockets.SocketOptionLevel]::Socket, [System.Net.Sockets.SocketOptionName]::ReuseAddress, $true)

        $endpoint = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Parse($ssdpAddr), $ssdpPort)
        $udp.Send($msgBytes, $msgBytes.Length, $endpoint) | Out-Null

        $deadline = (Get-Date).AddSeconds(3)
        while ((Get-Date) -lt $deadline) {
            try {
                $remoteEP = New-Object System.Net.IPEndPoint([System.Net.IPAddress]::Any, 0)
                $data = $udp.Receive([ref]$remoteEP)
                $response = [System.Text.Encoding]::UTF8.GetString($data)
                if ($response -match 'LOCATION:\s*(http://([\d\.]+):(\d+))') {
                    $found[$Matches[2]] = $true
                }
            }
            catch { break }
        }
        $udp.Close()
    }
    catch {}

    # --- Phase 2: ARP fallback if SSDP found nothing ---
    if ($found.Count -eq 0) {
        Write-Info 'SSDP got no replies, falling back to ARP scan...'
        $arpLines = arp -a | Select-String '^\s+(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})' | ForEach-Object { $_.Matches[0].Groups[1].Value }

        # Filter out broadcast and multicast addresses
        $arpLines = $arpLines | Where-Object {
            -not ($_ -match '\.255$') -and
            -not ($_ -match '^22[4-9]\.') -and
            -not ($_ -match '^2[3-5]\d\.') -and
            -not ($_ -eq '255.255.255.255')
        }

        $jobs = @()
        foreach ($ip in $arpLines) {
            try {
                $client = New-Object System.Net.Sockets.TcpClient
                $task = $client.ConnectAsync($ip, $TV_PORT)
                $jobs += @{ IP = $ip; Task = $task; Client = $client }
            }
            catch {}
        }

        # Wait up to 1.5s for all probes
        Start-Sleep -Milliseconds 1500

        foreach ($j in $jobs) {
            try {
                if ($j.Task.IsCompleted -and -not $j.Task.IsFaulted) {
                    $found[$j.IP] = $true
                }
                $j.Client.Close()
            }
            catch {
                try { $j.Client.Close() } catch {}
            }
        }
    }

    if ($found.Count -eq 0) {
        Write-Warn 'No Roku devices found on the network.'
        return
    }

    Write-Host "ROKU DEVICES FOUND ($($found.Count))" -ForegroundColor Cyan
    foreach ($ip in $found.Keys) {
        try {
            $resp = Invoke-WebRequest -Uri "http://$($ip):$($TV_PORT)/query/device-info" -UseBasicParsing -TimeoutSec 2
            $xml = [xml]$resp.Content
            $name = $xml.'device-info'.'friendly-device-name'
            $model = $xml.'device-info'.'friendly-model-name'
            Write-Host "$($ip.PadRight(18)) $name ($model)"
        }
        catch {
            # Port 8060 open but not a Roku — skip silently
        }
    }
}

function Start-InteractiveRemote {
    Write-Banner
    Write-Host 'INTERACTIVE REMOTE MODE' -ForegroundColor Magenta
    Write-Host 'Arrow Keys .. Navigate'
    Write-Host 'Enter ....... Select'
    Write-Host 'Backspace ... Back'
    Write-Host 'Esc / H ..... Home'
    Write-Host 'Space ....... Play/Pause'
    Write-Host '+ / - ....... Vol Up/Down'
    Write-Host 'Q ........... Quit'
    Write-Host ''

    $running = $true
    while ($running) {
        $key = [System.Console]::ReadKey($true)
        $rokuKey = $null
        $label = ''

        switch ($key.Key) {
            'UpArrow' { $rokuKey = 'Up'; $label = 'Up' }
            'DownArrow' { $rokuKey = 'Down'; $label = 'Down' }
            'LeftArrow' { $rokuKey = 'Left'; $label = 'Left' }
            'RightArrow' { $rokuKey = 'Right'; $label = 'Right' }
            'Enter' { $rokuKey = 'Select'; $label = 'Select' }
            'Backspace' { $rokuKey = 'Back'; $label = 'Back' }
            'Escape' { $rokuKey = 'Home'; $label = 'Home' }
            'Spacebar' { $rokuKey = 'Play'; $label = 'Play/Pause' }
            'Q' { $running = $false; $label = 'Quit' }
            'H' { $rokuKey = 'Home'; $label = 'Home' }
            'P' { $rokuKey = 'Power'; $label = 'Power' }
            'M' { $rokuKey = 'VolumeMute'; $label = 'Mute' }
            'I' { $rokuKey = 'Info'; $label = 'Info' }
            default {
                if ($key.KeyChar -eq '+' -or $key.KeyChar -eq '=') {
                    $rokuKey = 'VolumeUp'
                    $label = 'Vol+'
                }
                elseif ($key.KeyChar -eq '-') {
                    $rokuKey = 'VolumeDown'
                    $label = 'Vol-'
                }
            }
        }

        if (-not $running) {
            Write-Host "`r"
            Write-Success 'Exiting interactive remote.'
            break
        }

        if ($rokuKey) {
            Write-Host "`r$label          " -NoNewline -ForegroundColor Cyan
            Send-Key $rokuKey | Out-Null
        }
    }
}

# -- Main Command Router --

$keyMap = @{
    'up' = 'Up'; 'down' = 'Down'; 'left' = 'Left'; 'right' = 'Right'
    'ok' = 'Select'; 'select' = 'Select'; 'enter' = 'Select'
    'back' = 'Back'; 'home' = 'Home'
    'play' = 'Play'; 'pause' = 'Play'
    'fwd' = 'Fwd'; 'rev' = 'Rev'
    'replay' = 'InstantReplay'
    'info' = 'Info'; 'power' = 'Power'
    'on' = 'PowerOn'; 'off' = 'PowerOff'
    'vol+' = 'VolumeUp'; 'vol-' = 'VolumeDown'
    'mute' = 'VolumeMute'; 'hdmi1' = 'InputHDMI1'
    'hdmi2' = 'InputHDMI2'; 'hdmi3' = 'InputHDMI3'
    'hdmi4' = 'InputHDMI4'; 'av' = 'InputAV1'
    'tuner' = 'InputTuner'
}

$cmd = if ($Command) { $Command.ToLower() } else { '' }

switch ($cmd) {
    '' { Show-Help }
    'help' { Show-Help }
    'connect' {
        $target = $Args -join ''
        if (-not $target) {
            Write-Err 'Usage: tv connect [IP or alias]'
            break
        }
        $ip = Resolve-TvIp $target
        if (-not $ip) {
            Write-Err "Unknown alias '$target'. Use 'tv alias' to list saved TVs."
            break
        }
        try {
            $response = Invoke-WebRequest -Uri "http://$($ip):$($TV_PORT)/query/device-info" -UseBasicParsing -TimeoutSec 3
            $xml = [xml]$response.Content
            $name = $xml.'device-info'.'friendly-device-name'
            Set-Content -Path $CONFIG_FILE -Value $ip -NoNewline
            Write-Success "Connected to: $name ($ip)"
        }
        catch {
            Write-Err "Could not reach a Roku TV at $ip"
        }
    }
    'alias' {
        $sub = if ($Args -and $Args.Count -gt 0) { $Args[0] } else { $null }

        if ($sub -eq 'remove') {
            $aliasName = if ($Args.Count -gt 1) { $Args[1] } else { $null }
            if (-not $aliasName) {
                Write-Err 'Usage: tv alias remove [name]'
                break
            }
            $aliases = Get-TvAliases
            if ($aliases.$aliasName) {
                $aliases.PSObject.Properties.Remove($aliasName)
                Save-TvAliases $aliases
                Write-Success "Removed alias '$aliasName'."
            }
            else {
                Write-Err "Alias '$aliasName' not found."
            }
            break
        }

        # tv alias [name] [ip]
        if ($sub -and $Args.Count -ge 2) {
            $aliasName = $Args[0]
            $aliasIp = $Args[1]
            $aliases = Get-TvAliases
            $aliases | Add-Member -NotePropertyName $aliasName -NotePropertyValue $aliasIp -Force
            Save-TvAliases $aliases
            Write-Success "Saved alias '$aliasName' -> $aliasIp"
            break
        }

        # tv alias (list all)
        $aliases = Get-TvAliases
        $props = $aliases.PSObject.Properties | Where-Object { $_.MemberType -eq 'NoteProperty' }
        if ($props) {
            foreach ($p in $props) {
                Write-Host "$($p.Name.PadRight(15)) : $($p.Value)"
            }
        }
        else {
            Write-Info 'No aliases saved. Use: tv alias [name] [IP]'
        }
    }
    'list' { Find-RokuDevices }
    'info' { Get-DeviceInfo }
    'apps' { Get-InstalledApps }
    'active' { Get-ActiveApp }
    'status' { Test-TvConnection }
    'remote' { Start-InteractiveRemote }
    'launch' { Start-App ($Args -join ' ') }
    'type' { Send-Text ($Args -join ' ') }
    'vol+' {
        $steps = if ($Args -and $Args[0] -match '^\d+$') { [int]$Args[0] } else { 1 }
        Invoke-VolumeSteps -Key 'VolumeUp' -Steps $steps
    }
    'vol-' {
        $steps = if ($Args -and $Args[0] -match '^\d+$') { [int]$Args[0] } else { 1 }
        Invoke-VolumeSteps -Key 'VolumeDown' -Steps $steps
    }
    '+' {
        $steps = if ($Args -and $Args[0] -match '^\d+$') { [int]$Args[0] } else { 1 }
        Invoke-VolumeSteps -Key 'VolumeUp' -Steps $steps
    }
    '-' {
        $steps = if ($Args -and $Args[0] -match '^\d+$') { [int]$Args[0] } else { 1 }
        Invoke-VolumeSteps -Key 'VolumeDown' -Steps $steps
    }
    default {
        if ($keyMap.ContainsKey($cmd)) {
            $rokuKey = $keyMap[$cmd]
            $null = Send-Key $rokuKey
        }
        else {
            Write-Err "Unknown command: '$cmd'"
        }
    }
}
