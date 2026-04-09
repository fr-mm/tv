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
$DATA_FILE = Join-Path $env:USERPROFILE '.tv.json'
$TV_PORT = 8060

function Get-TvData {
    if (Test-Path $DATA_FILE) {
        $raw = Get-Content $DATA_FILE -Raw
        if ($raw) { 
            $data = ($raw | ConvertFrom-Json)
            # Filter out nulls or objects without names
            $data.users = @($data.users | Where-Object { $null -ne $_ -and $null -ne $_.name -and $_.name -ne "" })
            return $data
        }
    }
    # Migration or default
    $users = @()
    if (Test-Path (Join-Path $env:USERPROFILE '.tv-users.json')) {
        $users = @(Get-Content (Join-Path $env:USERPROFILE '.tv-users.json') -Raw | ConvertFrom-Json | Where-Object { $null -ne $_ -and $null -ne $_.name -and $_.name -ne "" })
    }
    
    $ip = $null
    if (Test-Path (Join-Path $env:USERPROFILE '.tv-config')) {
        $ip = (Get-Content (Join-Path $env:USERPROFILE '.tv-config') -Raw).Trim()
    }

    return [PSCustomObject]@{
        currentIp = $ip
        users     = $users
    }
}

function Save-TvData {
    param($Data)
    $Data | ConvertTo-Json -Depth 5 | Set-Content -Path $DATA_FILE
}

# Initialize state
$TV_DATA = Get-TvData
$TV_IP = $TV_DATA.currentIp

function Resolve-TvIp {
    param([string]$Value)
    if ($Value -match '^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$') { return $Value }
    foreach ($u in @($TV_DATA.users)) {
        if ($u.name -eq $Value) { return $u.ip }
    }
    return $null
}

function Get-TvUser {
    param([string]$Name)
    foreach ($u in @($TV_DATA.users)) {
        if ($u.name -eq $Name) { return $u }
    }
    return $null
}

# State was initialized above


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
    Write-Host '  vol set [value]           Calibrate current volume level'
    Write-Host '  vol [value]               Set volume to absolute value'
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
    Write-Host '  connect [IP or user]      Connect to a TV'
    Write-Host '  list                      Scan network for Roku TVs'
    Write-Host '  user create               Setup a new TV profile'
    Write-Host '  user remove [name]        Remove a profile'
    Write-Host '  user                      List saved profiles'
    Write-Host '  status                    Check TV connectivity'
    Write-Host '  info                      Device information'
    Write-Host '  remote                    Interactive remote mode'
    Write-Host '  type [text]               Type text on screen'
    Write-Host ''
    Write-Host 'DISPLAY LAYOUT:' -ForegroundColor White
    Write-Host '  pair                      Extend PC screen to TV'
    Write-Host '  pair off                  Disconnect external display'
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

function Get-TvVolume {
    foreach ($u in @($TV_DATA.users)) {
        if ($u.ip -eq $TV_IP -and $null -ne $u.PSObject.Properties['volume']) {
            return [int]$u.volume
        }
    }
    return $null
}

function Set-TvVolume {
    param([int]$Vol)
    $updated = $false
    foreach ($u in @($TV_DATA.users)) {
        if ($u.ip -eq $TV_IP) {
            if ($null -eq $u.PSObject.Properties['volume']) {
                $u | Add-Member -NotePropertyName volume -NotePropertyValue $Vol
            }
            else {
                $u.volume = $Vol
            }
            $updated = $true
            break
        }
    }
    if ($updated) {
        Save-TvData $TV_DATA
    }
}

function Invoke-VolumeSteps {
    param([string]$Key, [int]$Steps)
    
    if ($Steps -le 0) { $Steps = 1 }
    if ($Steps -gt 50) { $Steps = 50 } # cap at 50 to prevent runaways

    for ($i = 0; $i -lt $Steps; $i++) {
        Invoke-WebRequest -Uri "$BASE/keypress/$Key" -Method Post -UseBasicParsing -ErrorAction SilentlyContinue | Out-Null
    }

    # Track state if it's calibrated
    $currentVol = Get-TvVolume
    if ($null -ne $currentVol) {
        if ($Key -eq 'VolumeUp') {
            Set-TvVolume ($currentVol + $Steps)
        }
        elseif ($Key -eq 'VolumeDown') {
            $newVol = $currentVol - $Steps
            if ($newVol -lt 0) { $newVol = 0 }
            Set-TvVolume $newVol
        }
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
    Write-Host 'H ........... Home'
    Write-Host 'Space ....... Play/Pause'
    Write-Host '+ / - ....... Vol Up/Down'
    Write-Host 'T ........... Type Mode'
    Write-Host 'Esc ......... Quit'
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
            'Escape' { $running = $false; $label = 'Quit' }
            'Spacebar' { $rokuKey = 'Play'; $label = 'Play/Pause' }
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
                elseif ($key.KeyChar -eq 't' -or $key.KeyChar -eq 'T') {
                    Write-Host "`r[TYPE MODE] Type text (Esc to exit)...          " -ForegroundColor Yellow
                    while ($true) {
                        $tKey = [System.Console]::ReadKey($true)
                        if ($tKey.Key -eq 'Escape') {
                            Write-Host "`r[REMOTE MODE] Resumed.                          " -ForegroundColor Magenta
                            break
                        }
                        
                        if ($tKey.Key -eq 'Enter') {
                            Send-Key 'Select' | Out-Null
                            Write-Host "`r`n> " -NoNewline -ForegroundColor Yellow
                            continue
                        }
                        
                        if ($tKey.Key -eq 'Backspace') {
                            Send-Key 'Backspace' | Out-Null
                            Write-Host "`b `b" -NoNewline
                            continue
                        }

                        $char = $tKey.KeyChar
                        if ($char -ne 0) {
                            Write-Host $char -NoNewline
                            $encoded = [System.Uri]::EscapeDataString($char)
                            Send-Key "Lit_$encoded" | Out-Null
                        }
                    }
                    continue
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
            Write-Err 'Usage: tv connect [IP or user]'
            break
        }
        $ip = Resolve-TvIp $target
        if (-not $ip) {
            Write-Err "Unknown user '$target'. Use 'tv user' to list profiles."
            break
        }
        try {
            $response = Invoke-WebRequest -Uri "http://$($ip):$($TV_PORT)/query/device-info" -UseBasicParsing -TimeoutSec 3
            $xml = [xml]$response.Content
            $name = $xml.'device-info'.'friendly-device-name'
            
            # Save to consolidated data
            $TV_DATA.currentIp = $ip
            Save-TvData $TV_DATA
            
            Write-Success "Connected to: $name ($ip)"
        }
        catch {
            Write-Err "Could not reach a Roku TV at $ip"
        }
    }
    'user' {
        $sub = if ($Args -and $Args.Count -gt 0) { $Args[0] } else { $null }

        if ($sub -eq 'create') {
            # Step 1: Profile name (from arg or prompt)
            $profileName = if ($Args.Count -gt 1) { $Args[1] } else { $null }
            if (-not $profileName) {
                Write-Host 'Enter a name for this profile' -ForegroundColor White
                $profileName = Read-Host '  Name'
            }
            if (-not $profileName) {
                Write-Err 'Name cannot be empty.'
                break
            }

            # Check if name already exists
            $existing = Get-TvUser $profileName
            if ($existing) {
                $overwrite = Read-Host "  Profile '$profileName' already exists. Overwrite? (y/n)"
                if ($overwrite -ne 'y') {
                    Write-Err 'Cancelled.'
                    break
                }
            }

            Write-Host ''

            # Step 2: Scan network and pick a TV
            Write-Host 'Select a TV from the network' -ForegroundColor White
            Write-Info 'Scanning...'

            # Reuse discovery logic (ARP-based)
            $tvList = @()
            $arpLines = arp -a | Select-String '^\s+(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})' | ForEach-Object { $_.Matches[0].Groups[1].Value }
            $arpLines = $arpLines | Where-Object {
                -not ($_ -match '\.255$') -and
                -not ($_ -match '^22[4-9]\.') -and
                -not ($_ -match '^2[3-5]\d\.') -and
                -not ($_ -eq '255.255.255.255')
            }

            foreach ($ip in $arpLines) {
                try {
                    $resp = Invoke-WebRequest -Uri "http://$($ip):$($TV_PORT)/query/device-info" -UseBasicParsing -TimeoutSec 1
                    $xml = [xml]$resp.Content
                    $tvName = $xml.'device-info'.'friendly-device-name'
                    if ($tvName) {
                        $tvList += @{ IP = $ip; Name = $tvName }
                    }
                }
                catch {}
            }

            if ($tvList.Count -eq 0) {
                Write-Err 'No Roku TVs found on the network.'
                break
            }

            for ($i = 0; $i -lt $tvList.Count; $i++) {
                Write-Host "  $($i + 1)) $($tvList[$i].Name) ($($tvList[$i].IP))"
            }
            $tvChoice = Read-Host '  Choose'
            $tvIdx = [int]$tvChoice - 1
            if ($tvIdx -lt 0 -or $tvIdx -ge $tvList.Count) {
                Write-Err 'Invalid choice.'
                break
            }
            $selectedIp = $tvList[$tvIdx].IP
            $selectedTvName = $tvList[$tvIdx].Name

            Write-Host ''

            # Step 3: Pick Miracast display device
            Write-Host 'Select the Miracast display device' -ForegroundColor White
            $displays = @(Get-PnpDevice | Where-Object {
                    ($_.Class -eq 'Miracast' -or $_.Class -eq 'Monitor' -or $_.Class -eq 'SoftwareDevice') -and
                    ($_.FriendlyName -like '*TV*' -or $_.FriendlyName -like '*Display*' -or $_.FriendlyName -like '*Roku*' -or $_.FriendlyName -like '*Philco*' -or $_.FriendlyName -like '*Miracast*')
                } | Select-Object FriendlyName, InstanceId, Status)

            if ($displays.Count -eq 0) {
                Write-Warn 'No Miracast display devices found. Skipping.'
                $selectedDeviceId = $null
            }
            else {
                for ($i = 0; $i -lt $displays.Count; $i++) {
                    Write-Host "  $($i + 1)) $($displays[$i].FriendlyName) [$($displays[$i].Status)]"
                    Write-Host "     $($displays[$i].InstanceId)" -ForegroundColor DarkGray
                }
                Write-Host "  0) Skip"
                $devChoice = Read-Host '  Choose'
                $devIdx = [int]$devChoice - 1
                if ($devIdx -lt 0 -or $devIdx -ge $displays.Count) {
                    $selectedDeviceId = $null
                }
                else {
                    $selectedDeviceId = $displays[$devIdx].InstanceId
                }
            }

            # Save user profile
            $users = @($TV_DATA.users)
            # Remove existing profile with same name
            $users = @($users | Where-Object { $_.name -ne $profileName })
            $newUser = [PSCustomObject]@{
                name     = $profileName
                ip       = $selectedIp
                tvName   = $selectedTvName
                deviceId = $selectedDeviceId
            }
            $users += $newUser
            
            $TV_DATA.users = $users
            Save-TvData $TV_DATA

            Write-Host ''
            Write-Success "Profile '$profileName' created."
            Write-Host "  TV     : $selectedTvName" -ForegroundColor DarkGray
            Write-Host "  IP     : $selectedIp" -ForegroundColor DarkGray
            if ($selectedDeviceId) {
                Write-Host "  Device : $selectedDeviceId" -ForegroundColor DarkGray
            }
            break
        }

        if ($sub -eq 'remove' -or $sub -eq 'delete') {
            $userName = if ($Args.Count -gt 1) { $Args[1] } else { $null }
            if (-not $userName) {
                Write-Err "Usage: tv user $sub [name]"
                break
            }
            
            $users = @($TV_DATA.users)
            # Find the user (case-insensitive)
            $toKeep = @($users | Where-Object { $_.name -ne $userName })
            
            if ($toKeep.Count -lt $users.Count) {
                $TV_DATA.users = $toKeep
                Save-TvData $TV_DATA
                Write-Success "Removed profile '$userName'."
            }
            else {
                Write-Err "Profile '$userName' not found."
            }
            break
        }

        # tv user (list all)
        $users = @($TV_DATA.users)
        if ($users.Count -gt 0) {
            # Header
            $hUser = "USER".PadRight(12)
            $hIp = "IP".PadRight(16)
            $hName = "NAME".PadRight(25)
            $hId = "ID"
            Write-Host "$hUser $hIp $hName $hId" -ForegroundColor Cyan

            foreach ($u in $users) {
                if ($null -eq $u -or -not $u.name) { continue }
                $user = if ($u.name) { $u.name.PadRight(12) } else { "".PadRight(12) }
                $ip = if ($u.ip) { $u.ip.PadRight(16) } else { "".PadRight(16) }
                $name = if ($u.tvName) { $u.tvName.PadRight(25) } else { "".PadRight(25) }
                $id = if ($u.deviceId) { $u.deviceId } else { "-" }
                Write-Host "$user $ip $name $id"
            }
        }
        else {
            Write-Info 'No profiles saved. Use: tv user create'
        }
    }
    'list' { Find-RokuDevices }
    'pair' {
        $sub = if ($Args -and $Args.Count -gt 0) { $Args[0].ToLower() } else { '' }
        if ($sub -eq 'off') {
            Write-Info 'Disconnecting external display...'
            Start-Process 'displayswitch.exe' -ArgumentList '/internal'
        }
        else {
            Write-Info 'Opening Cast menu. Please select your TV...'
            Start-Process "ms-settings-connectabledevices:devicediscovery"
        }
    }
    'info' { Get-DeviceInfo }
    'apps' { Get-InstalledApps }
    'active' { Get-ActiveApp }
    'status' { Test-TvConnection }
    'remote' { Start-InteractiveRemote }
    'launch' { Start-App ($Args -join ' ') }
    'type' { Send-Text ($Args -join ' ') }
    'vol' {
        $sub = if ($Args -and $Args.Count -gt 0) { $Args[0] } else { $null }

        if ($sub -eq 'set') {
            $val = if ($Args.Count -gt 1) { [int]$Args[1] } else { -1 }
            if ($val -ge 0) {
                Set-TvVolume $val
                Write-Success "Base volume set to $val"
            }
            else {
                Write-Err 'Usage: tv vol set [value]'
            }
        }
        elseif ($sub -match '^\d+$') {
            $target = [int]$sub
            $current = Get-TvVolume
            if ($null -eq $current) {
                Write-Err 'Current volume unknown. Calibrate it first with: tv vol set [tv_current_volume]'
            }
            else {
                $diff = $target - $current
                if ($diff -gt 0) {
                    Invoke-VolumeSteps -Key 'VolumeUp' -Steps $diff
                    Write-Success "Volume increased to $target"
                }
                elseif ($diff -lt 0) {
                    Invoke-VolumeSteps -Key 'VolumeDown' -Steps $([Math]::Abs($diff))
                    Write-Success "Volume decreased to $target"
                }
                else {
                    Write-Info "Volume is already $target"
                }
            }
        }
        else {
            Write-Err 'Usage: tv vol [value] OR tv vol set [value]'
        }
    }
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
