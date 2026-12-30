#Requires -Version 5.1

# ---------------------------[ Script Start Timestamp ]---------------------------
$scriptStartTime = Get-Date

# ---------------------------[ Script Name ]---------------------------
$scriptName = "Remove-BuiltInApps"

# ---------------------------[ Configuration ]---------------------------
$protectedApps = @(
    "Microsoft.NET.Native.Framework.2.2",
    "Microsoft.VCLibs.140.00",
    "Microsoft.UI.Xaml.2.8",
    "Microsoft.VCLibs.140.00.UWPDesktop",
    "Microsoft.WindowsStore",
    "Microsoft.DesktopAppInstaller",
    "Microsoft.StorePurchaseApp",
    "Microsoft.WindowsTerminal",
    "Microsoft.ScreenSketch",
    "Microsoft.WindowsNotepad",
    "Microsoft.Windows.Photos"
)

# Removing the provisioned package is what keeps an app from coming back for new users
# and, per Microsoft, keeps Windows updates from reinstalling new Outlook.
$removeProvisionedOnWindows11 = $true

# Apps that Windows puts back by itself. After such an app is removed:
#   RegistryKeys    are deleted - they make the Update Orchestrator install the app
#   BlockedUpdater  is added to BlockedOobeUpdaters (Windows 10 only), which stops the install
# Outlook: documented by Microsoft (Control the installation and use of new Outlook).
# Dev Home: community findings, no Microsoft documentation.
$orchestratorOobeKey = "HKLM:\SOFTWARE\Microsoft\WindowsUpdate\Orchestrator\UScheduler_Oobe"
$incomingAppsKey     = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\ProvisionApplications\Incoming"

$reinstallTriggers = @{
    "Microsoft.OutlookForWindows" = @{
        RegistryKeys   = @("$orchestratorOobeKey\OutlookUpdate")
        BlockedUpdater = "MS_Outlook"
    }
    "Microsoft.Windows.DevHome" = @{
        RegistryKeys   = @(
            "$orchestratorOobeKey\DevHomeUpdate",
            "$incomingAppsKey\Microsoft.Windows.DevHome_8wekyb3d8bbwe"
        )
        BlockedUpdater = $null
    }
}

$targetApps = @(
    "Microsoft.Microsoft3DViewer",
    "Microsoft.WindowsAlarms",
    "Microsoft.Copilot",
    "Microsoft.549981C3F5F10",                  # Cortana
    "Microsoft.WindowsFeedbackHub",
    "Microsoft.ZuneVideo",
    "Microsoft.ZuneMusic",
    "Microsoft.GetHelp",
    "Microsoft.YourPhone",
    "microsoft.windowscommunicationsapps",      # Mail and Calendar
    "Microsoft.WindowsCamera",
    "Microsoft.WindowsMaps",
    "Microsoft.People",
    "Microsoft.MicrosoftSolitaireCollection",
    "Microsoft.MixedReality.Portal",
    "Microsoft.MicrosoftOfficeHub",
    "Microsoft.Office.OneNote",
    "Microsoft.OutlookForWindows",
    "Microsoft.MSPaint",
    "Microsoft.SkypeApp",
    "Microsoft.WindowsSoundRecorder",
    "Microsoft.MicrosoftStickyNotes",
    "Microsoft.BingWeather",
    "Microsoft.Getstarted",
    "Microsoft.Windows.DevHome",
    "Clipchamp.Clipchamp",
    "Microsoft.Todos",
    "Microsoft.BingNews",
    "MicrosoftCorporationII.QuickAssist",
    "Microsoft.PowerAutomateDesktop",
    "Microsoft.Whiteboard",
    "MicrosoftCorporationII.MicrosoftFamily",
    "Microsoft.MicrosoftJournal",
    "MicrosoftTeams",
    "Microsoft.BingSearch",
    "Microsoft.XboxApp",
    "Microsoft.GamingApp",
    "Microsoft.XboxGamingOverlay",
    "Microsoft.XboxGameOverlay",
    "Microsoft.XboxIdentityProvider",
    "Microsoft.XboxSpeechToTextOverlay",
    "Microsoft.Xbox.TCUI"
)

# ---------------------------[ Constants ]---------------------------
$windows10FirstBuild = 10240
$windows11FirstBuild = 22000

$blockedOobeUpdatersValueName = "BlockedOobeUpdaters"

# ---------------------------[ Logging Setup ]---------------------------
# Logging configuration
$log           = $true
$logDebug      = $false   # Set to $true for verbose DEBUG logging
$logGet        = $true    # enable/disable all [Get] logs
$logRun        = $true    # enable/disable all [Run] logs
$enableLogFile = $true

# One folder per script, one file per day (20261227.log); the newest $logFileRetention are kept.
# System context: no user folder, there is only one writer.
$logFileRetention   = 7
$logFileName        = "$(Get-Date -Format 'yyyyMMdd').log"
$logFileNamePattern = '^\d{8}\.log$'
$logFileDirectory   = "$env:ProgramData\IntuneLogs\Scripts\$scriptName"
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

# ---------------------------[ Environment ]---------------------------
function Test-Administrator {
    $identity  = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-WindowsRelease {
    $buildNumber = [int](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).BuildNumber
    Write-Log "Windows build $buildNumber" -Tag "Get"

    if ($buildNumber -ge $windows11FirstBuild) { return "Windows11" }
    if ($buildNumber -ge $windows10FirstBuild) { return "Windows10" }

    throw "Windows build $buildNumber is not supported, Windows 10 or 11 required"
}

# ---------------------------[ Steps ]---------------------------
function Invoke-Step {
    # Runs one change and logs how it went. Returns $true when it worked.
    param (
        [string]$Description,
        [scriptblock]$Action
    )

    Write-Log $Description -Tag "Run"
    try {
        $null = & $Action
        Write-Log "$Description - done" -Tag "Ok"
        return $true
    }
    catch {
        Write-Log "$Description - failed, $($_.Exception.Message)" -Tag "Error"
        return $false
    }
}

# ---------------------------[ Installed Packages ]---------------------------
function Remove-PackageForAllUsers {
    param ([object]$Package)

    Invoke-Step -Description "Remove $($Package.PackageFullName) for all users" -Action {
        Remove-AppxPackage -Package $Package.PackageFullName -AllUsers -ErrorAction Stop
    }
}

function Remove-PackageForEachUser {
    param ([object]$Package)

    $installedUsers = @($Package.PackageUserInformation | Where-Object { "$($_.InstallState)" -eq "Installed" })

    foreach ($installedUser in $installedUsers) {
        # Read from the object, not from its text: Entra ID users have S-1-12-1 SIDs,
        # local and domain users S-1-5-21.
        $userSid = "$($installedUser.UserSecurityId.Sid)"

        Invoke-Step -Description "Remove $($Package.PackageFullName) for user $userSid" -Action {
            if ([string]::IsNullOrWhiteSpace($userSid)) { throw "user SID not readable" }
            Remove-AppxPackage -Package $Package.PackageFullName -User $userSid -ErrorAction Stop
        }
    }
}

function Remove-InstalledApp {
    # Returns one $true / $false per removal that was tried.
    param (
        [string]$AppName,
        [string]$OperatingSystem
    )

    $installedPackages = @(Get-AppxPackage -Name $AppName -AllUsers -ErrorAction Stop)
    if ($installedPackages.Count -eq 0) {
        Write-Log "$AppName - not installed for any user" -Tag "Debug"
        return
    }

    foreach ($installedPackage in $installedPackages) {
        if ($OperatingSystem -eq "Windows11") {
            Remove-PackageForAllUsers -Package $installedPackage
        }
        else {
            Remove-PackageForEachUser -Package $installedPackage
        }
    }
}

# ---------------------------[ Provisioned Packages ]---------------------------
function Remove-ProvisionedApp {
    # Returns one $true / $false per removal that was tried.
    param (
        [string]$AppName,
        [object[]]$ProvisionedPackages
    )

    $appPackages = @($ProvisionedPackages | Where-Object { $_.DisplayName -eq $AppName })
    if ($appPackages.Count -eq 0) {
        Write-Log "$AppName - not provisioned" -Tag "Debug"
        return
    }

    foreach ($appPackage in $appPackages) {
        Invoke-Step -Description "Remove provisioned $($appPackage.PackageName)" -Action {
            Remove-AppxProvisionedPackage -Online -PackageName $appPackage.PackageName -ErrorAction Stop
        }
    }
}

# ---------------------------[ Reinstall Prevention ]---------------------------
function Remove-ReinstallTrigger {
    # Returns $true / $false when something was there to remove, nothing otherwise.
    param ([string]$RegistryPath)

    # Microsoft calls OutlookUpdate a "registry value", the community deletes it as a key.
    # Both forms are removed, whichever exists.
    $parentKey = Split-Path -Path $RegistryPath -Parent
    $leafName  = Split-Path -Path $RegistryPath -Leaf

    $isKeyPresent   = Test-Path -LiteralPath $RegistryPath
    $isValuePresent = $null -ne (Get-ItemProperty -LiteralPath $parentKey -Name $leafName -ErrorAction SilentlyContinue)

    $isTriggerPresent = $isKeyPresent -or $isValuePresent
    if (-not $isTriggerPresent) {
        Write-Log "Reinstall trigger $RegistryPath - not present" -Tag "Debug"
        return
    }

    Invoke-Step -Description "Delete reinstall trigger $RegistryPath" -Action {
        if ($isKeyPresent)   { Remove-Item -LiteralPath $RegistryPath -Recurse -Force -ErrorAction Stop }
        if ($isValuePresent) { Remove-ItemProperty -LiteralPath $parentKey -Name $leafName -Force -ErrorAction Stop }
    }
}

function Add-BlockedOobeUpdater {
    # Returns $true / $false when the value had to be written, nothing otherwise.
    param ([string]$UpdaterName)

    # The value is a JSON list in a REG_SZ, e.g. ["MS_Outlook"]. Entries already there are
    # kept; a value that cannot be read fails the step instead of being overwritten.
    $currentData     = (Get-ItemProperty -Path $orchestratorOobeKey -Name $blockedOobeUpdatersValueName -ErrorAction SilentlyContinue).$blockedOobeUpdatersValueName
    $blockedUpdaters = @()
    try {
        if (-not [string]::IsNullOrWhiteSpace($currentData)) {
            $parsedData      = $currentData | ConvertFrom-Json -ErrorAction Stop
            $blockedUpdaters = @($parsedData)
        }
    }
    catch {
        Write-Log "$blockedOobeUpdatersValueName holds '$currentData', not a JSON list - left unchanged" -Tag "Error"
        return $false
    }

    if ($blockedUpdaters -contains $UpdaterName) {
        Write-Log "$UpdaterName - already in $blockedOobeUpdatersValueName" -Tag "Debug"
        return
    }

    $quotedUpdaters = @($blockedUpdaters) + $UpdaterName | ForEach-Object { '"' + $_ + '"' }
    $newData        = "[" + ($quotedUpdaters -join ",") + "]"

    Invoke-Step -Description "Set $blockedOobeUpdatersValueName to $newData" -Action {
        if (-not (Test-Path -Path $orchestratorOobeKey)) {
            New-Item -Path $orchestratorOobeKey -Force -ErrorAction Stop
        }
        Set-ItemProperty -Path $orchestratorOobeKey -Name $blockedOobeUpdatersValueName -Value $newData -Type String -ErrorAction Stop
    }
}

function Disable-AppReinstall {
    # Returns one $true / $false per change that was tried.
    param (
        [string]$AppName,
        [string]$OperatingSystem
    )

    $reinstallTrigger = $reinstallTriggers[$AppName]

    foreach ($registryKey in $reinstallTrigger.RegistryKeys) {
        Remove-ReinstallTrigger -RegistryPath $registryKey
    }

    # Microsoft documents BlockedOobeUpdaters for Windows 10 only.
    $isUpdaterBlockNeeded = ($OperatingSystem -eq "Windows10") -and ($null -ne $reinstallTrigger.BlockedUpdater)
    if ($isUpdaterBlockNeeded) {
        Add-BlockedOobeUpdater -UpdaterName $reinstallTrigger.BlockedUpdater
    }
}

# ---------------------------[ Script Start ]---------------------------
Write-Log "==================== Start ====================" -Tag "Start"
Write-Log "$env:COMPUTERNAME | $env:USERNAME | $scriptName" -Tag "Info"
Remove-ExpiredLogFile

# ---------------------------[ Preconditions ]---------------------------
try {
    if (-not (Test-Administrator)) {
        throw "not elevated - run in system context (logged-on credentials: No)"
    }
    $operatingSystem = Get-WindowsRelease
}
catch {
    Write-Log "Nothing removed, $($_.Exception.Message)" -Tag "Error"
    Complete-Script -ExitCode 1
}

$appsToRemove = @($targetApps | Where-Object { $protectedApps -notcontains $_ })
foreach ($protectedTarget in @($targetApps | Where-Object { $protectedApps -contains $_ })) {
    Write-Log "$protectedTarget - protected, skipped" -Tag "Info"
}

$isProvisionedRemovalWanted = ($operatingSystem -eq "Windows10") -or $removeProvisionedOnWindows11
Write-Log "$operatingSystem, $($appsToRemove.Count) apps to remove, provisioned packages included: $isProvisionedRemovalWanted" -Tag "Info"

# ---------------------------[ Removal ]---------------------------
$stepResults = New-Object System.Collections.Generic.List[bool]

# One query for all apps: every call to DISM takes seconds.
$provisionedPackages = @()
if ($isProvisionedRemovalWanted) {
    try {
        $provisionedPackages = @(Get-AppxProvisionedPackage -Online -ErrorAction Stop)
        Write-Log "$($provisionedPackages.Count) provisioned packages on this device" -Tag "Get"
    }
    catch {
        Write-Log "Provisioned packages not readable, none removed - $($_.Exception.Message)" -Tag "Error"
        $stepResults.Add($false)
        $isProvisionedRemovalWanted = $false
    }
}

foreach ($appName in $appsToRemove) {
    # Provisioned first: on Windows 11, Remove-AppxPackage -AllUsers deprovisions the app too,
    # and the provisioned package read at the start would no longer be there to remove.
    if ($isProvisionedRemovalWanted) {
        foreach ($stepResult in @(Remove-ProvisionedApp -AppName $appName -ProvisionedPackages $provisionedPackages)) { $stepResults.Add($stepResult) }
    }

    try {
        foreach ($stepResult in @(Remove-InstalledApp -AppName $appName -OperatingSystem $operatingSystem)) { $stepResults.Add($stepResult) }
    }
    catch {
        Write-Log "$appName - installed packages not readable, $($_.Exception.Message)" -Tag "Error"
        $stepResults.Add($false)
    }

    if ($reinstallTriggers.ContainsKey($appName)) {
        foreach ($stepResult in @(Disable-AppReinstall -AppName $appName -OperatingSystem $operatingSystem)) { $stepResults.Add($stepResult) }
    }
}

# ---------------------------[ Exit ]---------------------------
$failedCount = @($stepResults | Where-Object { -not $_ }).Count
$doneCount   = $stepResults.Count - $failedCount
Write-Log "$doneCount changes done, $failedCount failed" -Tag "Info"

if ($failedCount -eq 0) {
    Complete-Script -ExitCode 0
}

Complete-Script -ExitCode 1
