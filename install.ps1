$scriptPath = Join-Path $PSScriptRoot "tv.ps1"

# Use the current user's profile
$profilePath = $PROFILE

# Make sure the profile file exists
if (-not (Test-Path $profilePath)) {
    Write-Host "Creating PowerShell profile..." -ForegroundColor Cyan
    New-Item -Type File -Path $profilePath -Force | Out-Null
    $profileContent = ""
} else {
    $profileContent = Get-Content $profilePath -Raw -ErrorAction SilentlyContinue
}

$aliasCommand = "`nfunction tv { & `"$scriptPath`" @args }"

if ($profileContent -match 'function tv \{') {
    Write-Host "WARN: Alias 'tv' is already configured in your profile." -ForegroundColor Yellow
    $prompt = Read-Host "Do you want to update it to the current path? (y/n)"
    
    if ($prompt -eq 'y') {
        # Remove old version
        $regex = '(?m)^function tv \{.*?\}$\r?\n?'
        $newContent = $profileContent -replace $regex, ''
        Set-Content -Path $profilePath -Value $newContent
        Write-Host "INFO: Cleaning up old alias..." -ForegroundColor Cyan
    } else {
        Write-Host "ABORT: Installation cancelled by user." -ForegroundColor Red
        exit
    }
}

# Append the wrapper function to the profile
Add-Content -Path $profilePath -Value $aliasCommand
Write-Host "OK: Successfully added 'tv' alias to your PowerShell profile!" -ForegroundColor Green
Write-Host "-> $profilePath" -ForegroundColor DarkGray
Write-Host ""
Write-Host "To use it immediately in this window, run:" -ForegroundColor Cyan
Write-Host "  . `$PROFILE"
Write-Host ""
Write-Host "Or open a new window and type: tv status" -ForegroundColor Cyan
