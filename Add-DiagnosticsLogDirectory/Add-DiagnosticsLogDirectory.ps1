#Requires -Version 5.1

# ---------------------------[ Script Start Timestamp ]---------------------------
$scriptStartTime = Get-Date

# ---------------------------[ Script Name ]---------------------------
$scriptName = "Add-DiagnosticsLogDirectory"

# ---------------------------[ Configuration ]---------------------------
# Adds %ProgramData%\IntuneLogs to what "Collect diagnostics" in Intune picks up.
# The value name is the file pattern; subfolders are included.
# HKLM\SOFTWARE is redirected for 32-bit processes: run the script in the 64-bit PowerShell host.
$registryKey       = "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\MdmDiagnostics\Area\DeviceProvisioning\FileEntry"
$registryValueName = '%ProgramData%\IntuneLogs*.*'
$registryValueData = 255

# ---------------------------[ Logging Setup ]---------------------------
# Logging configuration
$log           = $true
$logDebug      = $false   # Set to $true for verbose DEBUG logging
$logGet        = $true    # enable/disable all [Get] logs
$logRun        = $true    # enable/disable all [Run] logs
$enableLogFile = $true

# One folder per user and script, one file per day (20261227.log); the newest $logFileRetention are kept.
# The script runs as SYSTEM, so the user folder is the computer account (PC01$).
$logFileRetention   = 7
$logFileName        = "$(Get-Date -Format 'yyyyMMdd').log"
$logFileNamePattern = '^\d{8}\.log$'
$logFileDirectory   = "$env:ProgramData\IntuneLogs\Scripts\$env:USERNAME\$scriptName"
$logFile            = "$logFileDirectory\$logFileName"

if ($enableLogFile -and -not (Test-Path -Path $logFileDirectory)) {
    try {
        $null = New-Item -ItemType Directory -Path $logFileDirectory -Force -ErrorAction Stop
    }
    catch {
        Write-Warning "Failed to create log directory '$logFileDirectory': $($_.Exception.Message)"
    }
}

# ---------------------------[ Logging Function ]---------------------------
function Write-Log {
    [CmdletBinding()]
    param (
        [string]$Message,
        [string]$Tag = "Info"
    )

    if (-not $log) { return }

    if (($Tag -eq "Debug") -and (-not $logDebug)) { return }
    if (($Tag -eq "Get")   -and (-not $logGet))   { return }
    if (($Tag -eq "Run")   -and (-not $logRun))   { return }

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    # Five characters wide so the message column lines up. "Success" and "Warning" still
    # map, so older call sites keep working; an unknown tag renders as error so a typo is loud.
    $tagMap = @{
        "start"   = "start"
        "get"     = "get"
        "run"     = "run"
        "info"    = "info"
        "warn"    = "warn"
        "warning" = "warn"
        "ok"      = "o.k."
        "success" = "o.k."
        "error"   = "error"
        "debug"   = "debug"
        "end"     = "end"
    }

    $key = $Tag.Trim().ToLowerInvariant()
    $shown = $tagMap[$key]
    if ([string]::IsNullOrWhiteSpace($shown)) { $shown = "error" }
    $rawTag = $shown.PadRight(5)

    $color = switch ($shown) {
        "start" { "Cyan" }
        "get"   { "Blue" }
        "run"   { "Magenta" }
        "info"  { "Yellow" }
        "warn"  { "DarkYellow" }
        "o.k."  { "Green" }
        "error" { "Red" }
        "debug" { "DarkGray" }
        "end"   { "Cyan" }
        default { "White" }
    }

    $logMessage = "$timestamp [ $rawTag ] $Message"

    if ($enableLogFile) {
        # A locked log file is transient (someone tailing it): retry briefly, then drop the
        # line - logging must never block the run.
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            try {
                Add-Content -Path $logFile -Value $logMessage -Encoding UTF8 -ErrorAction Stop
                break
            }
            catch {
                if ($attempt -eq 3) { break }
                Start-Sleep -Milliseconds 120
            }
        }
    }

    Write-Host "$timestamp " -NoNewline
    Write-Host "[ " -NoNewline -ForegroundColor White
    Write-Host "$rawTag" -NoNewline -ForegroundColor $color
    Write-Host " ] " -NoNewline -ForegroundColor White
    Write-Host "$Message"
}

# ---------------------------[ Log Retention ]---------------------------
function Remove-ExpiredLogFile {
    # File names start with yyyyMMdd, so sorting by name is sorting by date.
    $expiredLogFiles = Get-ChildItem -Path $logFileDirectory -Filter "*.log" -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $logFileNamePattern } |
        Sort-Object Name -Descending |
        Select-Object -Skip $logFileRetention

    foreach ($expiredLogFile in $expiredLogFiles) {
        try {
            Remove-Item -LiteralPath $expiredLogFile.FullName -Force -ErrorAction Stop
            Write-Log "Log removed: $($expiredLogFile.Name) (keeping $logFileRetention)" -Tag "Debug"
        }
        catch {
            Write-Log "Log not removed: $($expiredLogFile.Name) - $($_.Exception.Message)" -Tag "Warn"
        }
    }
}

# ---------------------------[ Exit Function ]---------------------------
function Complete-Script {
    # The Intune portal shows only the last output line of a run: $PortalSummaryLine is
    # written last and to the console only.
    param(
        [int]$ExitCode,
        [string]$PortalSummaryLine
    )

    $scriptEndTime = Get-Date
    $duration      = $scriptEndTime - $scriptStartTime

    Write-Log "Runtime $($duration.ToString('hh\:mm\:ss\.ff'))" -Tag "Info"
    Write-Log "Exit $ExitCode" -Tag "Info"
    Write-Log "==================== End ====================" -Tag "End"

    if ($PortalSummaryLine) { Write-Host $PortalSummaryLine }

    exit $ExitCode
}

# ---------------------------[ Registry ]---------------------------
# The .NET registry class, not the PowerShell provider: it takes the value name literally,
# also one with * in it, and creates a missing key on write.
function Get-RegistryDword {
    return [Microsoft.Win32.Registry]::GetValue($registryKey, $registryValueName, $null)
}

function Set-RegistryDword {
    [Microsoft.Win32.Registry]::SetValue($registryKey, $registryValueName, $registryValueData, [Microsoft.Win32.RegistryValueKind]::DWord)
}

function Test-RegistryDwordSet {
    $currentData = Get-RegistryDword
    return ($currentData -is [int]) -and ($currentData -eq $registryValueData)
}

# ---------------------------[ Script Start ]---------------------------
Write-Log "==================== Start ====================" -Tag "Start"
Write-Log "$env:COMPUTERNAME | $env:USERNAME | $scriptName" -Tag "Info"
Remove-ExpiredLogFile

# ---------------------------[ Set Registry Value ]---------------------------
$settingText = "$registryKey\$registryValueName = $registryValueData"

try {
    if (Test-RegistryDwordSet) {
        Write-Log "$settingText - already set" -Tag "Ok"
        Complete-Script -ExitCode 0
    }

    $currentData = Get-RegistryDword
    if ($null -eq $currentData) { $currentData = "(not set)" }
    Write-Log "$registryKey\$registryValueName is $currentData" -Tag "Get"

    Write-Log "$settingText - writing" -Tag "Run"
    Set-RegistryDword

    if (-not (Test-RegistryDwordSet)) {
        throw "registry holds '$(Get-RegistryDword)' after writing"
    }
    Write-Log "$settingText - set" -Tag "Ok"
}
catch {
    Write-Log "$settingText - failed, $($_.Exception.Message)" -Tag "Error"
    Complete-Script -ExitCode 1
}

Complete-Script -ExitCode 0
