#Requires -Version 5.1

# ---------------------------[ Script Start Timestamp ]---------------------------
$scriptStartTime = Get-Date

# ---------------------------[ Script Name ]---------------------------
$scriptName = "Set-PersonalizationDefaults"

# ===========================================================================
#                            CONFIGURATION
# ===========================================================================
# Customize Windows personalization by setting values below.
# Set any option to $null to skip that setting entirely.
# ---------------------------------------------------------------------------

# --- Theme ---
$configTaskbarTheme                 = "dark"      # "dark" | "light" | $null
$configExplorerTheme                = "light"     # "dark" | "light" | $null

# --- Color ---
$configAutoColorization             = $true       # $true | $false  | $null
$configAccentColorHex               = $null       # "#RRGGBB" or "RRGGBB" | $null (set $configAutoColorization = $false for a fixed accent)
$configColorPrevalenceStartTaskbar  = $null       # accent on Start & taskbar: $true | $false | $null
$configColorPrevalenceTitleBars     = $null       # accent on title bars & window borders: $true | $false | $null
$configTransparency                 = $null       # $true | $false  | $null

# --- Explorer ---
$configLaunchTo                     = "computer"  # "computer" | "quick-access" | $null
$configShowFileExtensions           = $true       # $true | $false  | $null
$configShowCheckboxes               = $false      # $true | $false  | $null

# --- Taskbar ---
$configShowTaskView                 = $false      # $true | $false  | $null

# --- Wallpaper ---
# "branding" is %ProgramData%\Branding\Wallpaper.jpg, provisioned by the Branding-Wallpaper
# Win32 app. The script waits for that file to appear.
$configWallpaper                    = "default"   # "default" | "branding" | "C:\path\to\image.jpg" | $null
# Optional: wait for exactly this image instead of any file. Leave $null unless every user
# should get the wallpaper applied again - Intune reruns this script for all of them whenever
# its content changes, and that rerun resets every setting above as well.
$configWallpaperSha256              = $null       # "<SHA256>" | $null

# ---------------------------------------------------------------------------
#                         WINDOWS 10 ONLY
# ---------------------------------------------------------------------------

# --- Taskbar ---
$configSearchbarModeWin10           = "icon"      # "hidden" | "icon" | "box" | $null
$configShowCortana                  = $false      # $true | $false  | $null
$configShowNewsAndInterests         = $false      # $true | $false  | $null

# --- System Tray ---
$configShowAllTrayIcons             = $true       # $true | $false  | $null

# ---------------------------------------------------------------------------
#                         WINDOWS 11 ONLY
# ---------------------------------------------------------------------------

# --- Taskbar ---
$configSearchbarModeWin11           = "icon"      # "hidden" | "icon" | "box" | "icon-label" | $null
$configStartAlignment               = "left"      # "left" | "center" | $null

# --- Explorer ---
$configClassicContextMenu           = $true       # $true | $false  | $null

# ===========================================================================
#                          END OF CONFIGURATION
# ===========================================================================

# ---------------------------[ Constants ]---------------------------
$brandingWallpaperPath = "$env:ProgramData\Branding\Wallpaper.jpg"
# Intune stops a platform script after 30 minutes. Exit 1 on timeout makes Intune retry it.
$brandingWallpaperWaitMinutes = 15
$brandingWallpaperPollSeconds = 10
$defaultWallpaperPaths = @{
    Windows10 = "$env:SystemRoot\Web\Wallpaper\Windows\img0.jpg"
    Windows11 = "$env:SystemRoot\Web\Wallpaper\Windows\img19.jpg"
}

$windows10FirstBuild = 10240
$windows11FirstBuild = 22000

$explorerRestartWaitSeconds = 2

# Windows keeps accent colors inside this HSL lightness range.
$accentMinimumLightness    = 0.25
$accentMaximumLightness    = 0.75
# AccentPalette holds eight shades, lightest to darkest, with the accent itself fifth.
$accentPaletteLighterSteps = @(0.90, 0.75, 0.60, 0.50)
$accentPaletteDarkerSteps  = @(0.35, 0.25, 0.15)

# Decimal on purpose: PowerShell reads 0xFF000000 and 0xFFFFFFFF as negative Int32.
$opaqueAlphaChannel = 4278190080
$dwordBitMask       = 4294967295

$feedsFallbackMachineId = "{C283D224-5CAD-4502-95F0-2569E4C85074}"
# Input length Windows itself passes to HashData for the feeds hash. Do not derive it from the input.
$feedsHashInputLength   = 0x53

# ---------------------------[ Logging Setup ]---------------------------
$log           = $true
$logDebug      = $false   # Set to $true for verbose DEBUG logging
$logGet        = $true    # enable/disable all [Get] logs
$logRun        = $true    # enable/disable all [Run] logs
$enableLogFile = $true

# One folder per user and script, one file per day (20261227.log); the newest $logFileRetention are kept.
# The user folder comes first: the script runs in user context, and a standard user can
# neither append to nor delete a log file another user created.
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

# ---------------------------[ OS Detection ]---------------------------
function Get-WindowsRelease {
    $buildNumber = [int](Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop).BuildNumber
    Write-Log "Windows build $buildNumber" -Tag "Get"

    if ($buildNumber -ge $windows11FirstBuild) { return "Windows11" }
    if ($buildNumber -ge $windows10FirstBuild) { return "Windows10" }

    throw "Windows build $buildNumber is not supported, Windows 10 or 11 required"
}

# ---------------------------[ Accent Color ]---------------------------
function ConvertFrom-HexColor {
    param ([string]$HexColor)

    $hexDigits = $HexColor.Trim().TrimStart('#')
    if ($hexDigits -notmatch '^[0-9A-Fa-f]{6}$') {
        throw "Invalid configAccentColorHex '$HexColor', expected #RRGGBB or RRGGBB"
    }

    return @{
        Red   = [Convert]::ToInt32($hexDigits.Substring(0, 2), 16)
        Green = [Convert]::ToInt32($hexDigits.Substring(2, 2), 16)
        Blue  = [Convert]::ToInt32($hexDigits.Substring(4, 2), 16)
    }
}

function ConvertTo-HexColor {
    param ([hashtable]$RgbColor)

    return '#{0:x2}{1:x2}{2:x2}' -f $RgbColor.Red, $RgbColor.Green, $RgbColor.Blue
}

function ConvertTo-HslColor {
    param ([hashtable]$RgbColor)

    $red   = $RgbColor.Red / 255.0
    $green = $RgbColor.Green / 255.0
    $blue  = $RgbColor.Blue / 255.0

    $maximum   = [math]::Max($red, [math]::Max($green, $blue))
    $minimum   = [math]::Min($red, [math]::Min($green, $blue))
    $chroma    = $maximum - $minimum
    $lightness = ($maximum + $minimum) / 2.0

    $isGray = $chroma -lt 1e-9
    if ($isGray) {
        return @{ Hue = 0.0; Saturation = 0.0; Lightness = $lightness }
    }

    if ($lightness -lt 0.5) {
        $saturation = $chroma / ($maximum + $minimum)
    }
    else {
        $saturation = $chroma / (2.0 - $maximum - $minimum)
    }

    if ($maximum -eq $red) {
        $hueSector = ($green - $blue) / $chroma
    }
    elseif ($maximum -eq $green) {
        $hueSector = (($blue - $red) / $chroma) + 2.0
    }
    else {
        $hueSector = (($red - $green) / $chroma) + 4.0
    }

    $hue = 60.0 * $hueSector
    if ($hue -lt 0) { $hue += 360.0 }

    return @{ Hue = $hue; Saturation = $saturation; Lightness = $lightness }
}

function ConvertFrom-HslColor {
    param ([hashtable]$HslColor)

    $chroma          = (1.0 - [math]::Abs(2.0 * $HslColor.Lightness - 1.0)) * $HslColor.Saturation
    $hueSector       = $HslColor.Hue / 60.0
    $secondComponent = $chroma * (1.0 - [math]::Abs(($hueSector % 2.0) - 1.0))
    $lightnessOffset = $HslColor.Lightness - ($chroma / 2.0)

    $componentsBySector = @(
        @($chroma, $secondComponent, 0.0),
        @($secondComponent, $chroma, 0.0),
        @(0.0, $chroma, $secondComponent),
        @(0.0, $secondComponent, $chroma),
        @($secondComponent, 0.0, $chroma),
        @($chroma, 0.0, $secondComponent)
    )
    $red, $green, $blue = $componentsBySector[[int][math]::Floor($hueSector) % 6]

    return @{
        Red   = [int][math]::Round(($red + $lightnessOffset) * 255.0)
        Green = [int][math]::Round(($green + $lightnessOffset) * 255.0)
        Blue  = [int][math]::Round(($blue + $lightnessOffset) * 255.0)
    }
}

function Get-ColorShade {
    param (
        [hashtable]$HslColor,
        [double]$Lightness
    )

    return ConvertFrom-HslColor -HslColor @{
        Hue        = $HslColor.Hue
        Saturation = $HslColor.Saturation
        Lightness  = $Lightness
    }
}

function Get-AccentColor {
    param ([string]$HexColor)

    $requestedColor = ConvertFrom-HexColor -HexColor $HexColor
    $hslColor       = ConvertTo-HslColor -RgbColor $requestedColor
    $lightness      = [math]::Max($accentMinimumLightness, [math]::Min($accentMaximumLightness, $hslColor.Lightness))
    $accentColor    = Get-ColorShade -HslColor $hslColor -Lightness $lightness

    $requestedHex = ConvertTo-HexColor -RgbColor $requestedColor
    $accentHex    = ConvertTo-HexColor -RgbColor $accentColor
    if ($accentHex -ne $requestedHex) {
        Write-Log "Accent color $requestedHex is outside 25-75% lightness, using $accentHex" -Tag "Info"
    }

    return $accentColor
}

function ConvertTo-AccentDword {
    param ([hashtable]$RgbColor)

    # Windows stores accent colors as ABGR.
    return [uint32]($opaqueAlphaChannel + ($RgbColor.Blue -shl 16) + ($RgbColor.Green -shl 8) + $RgbColor.Red)
}

function ConvertTo-AccentPaletteHex {
    param ([hashtable]$RgbColor)

    $hslColor = ConvertTo-HslColor -RgbColor $RgbColor

    $paletteColors = @(
        $accentPaletteLighterSteps | ForEach-Object { Get-ColorShade -HslColor $hslColor -Lightness $_ }
        $RgbColor
        $accentPaletteDarkerSteps | ForEach-Object { Get-ColorShade -HslColor $hslColor -Lightness $_ }
    )

    $paletteEntries = $paletteColors | ForEach-Object { '{0:x2}{1:x2}{2:x2}00' -f $_.Red, $_.Green, $_.Blue }
    return -join $paletteEntries
}

# ---------------------------[ Feeds Hash (Win 10) ]---------------------------
# Windows 10 ignores the News and Interests setting unless it carries a hash of the machine id.
function Get-FeedsHashValue {
    param ([int]$ViewMode)

    $hashDataSignature = @'
    [DllImport("Shlwapi.dll", CharSet = CharSet.Unicode, ExactSpelling = true, SetLastError = false)]
    public static extern int HashData(byte[] pbData, int cbData, byte[] piet, int outputLen);
'@

    $shlwapi   = Add-Type -MemberDefinition $hashDataSignature -Name 'Shlwapi' -Namespace 'Win32' -PassThru
    $machineId = (Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\SQMClient' -Name 'MachineId' -ErrorAction SilentlyContinue).MachineId
    if ([string]::IsNullOrEmpty($machineId)) { $machineId = $feedsFallbackMachineId }

    $hashInput     = "${machineId}_$ViewMode"
    $reversedInput = -join $hashInput[($hashInput.Length - 1)..0]
    $inputBytes    = [System.Text.Encoding]::Unicode.GetBytes($reversedInput)
    $hashBytes     = [byte[]]::new(4)

    $hashResult = $shlwapi::HashData($inputBytes, $feedsHashInputLength, $hashBytes, $hashBytes.Count)
    if ($hashResult -ne 0) {
        throw "HashData failed with HRESULT $hashResult"
    }

    return [System.BitConverter]::ToUInt32($hashBytes, 0)
}

# ---------------------------[ Settings Builder ]---------------------------
function ConvertTo-RegistryData {
    param (
        [string]$ConfigName,
        [object]$ConfigValue,
        [hashtable]$ValueMap
    )

    if ($ValueMap.ContainsKey($ConfigValue)) {
        return $ValueMap[$ConfigValue]
    }

    $expectedValues = ($ValueMap.Keys | ForEach-Object { "$_" } | Sort-Object) -join ", "
    throw "Invalid $ConfigName '$ConfigValue', expected $expectedValues"
}

function Get-MappedSettings {
    $personalizeKey = "Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    $advancedKey    = "Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
    $searchKey      = "Software\Microsoft\Windows\CurrentVersion\Search"
    $dwmKey         = "Software\Microsoft\Windows\DWM"

    $allWindows  = @("Windows10", "Windows11")
    $windows10   = @("Windows10")
    $windows11   = @("Windows11")

    $themeMap    = @{ "dark" = 0; "light" = 1 }
    $enabledMap  = @{ $true = 1; $false = 0 }
    $invertedMap = @{ $true = 0; $false = 1 }

    $definitions = @(
        @{
            ConfigName = "configTaskbarTheme"; ConfigValue = $configTaskbarTheme; ValueMap = $themeMap
            Description = "Taskbar theme"; KeyPath = $personalizeKey; ValueName = "SystemUsesLightTheme"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configExplorerTheme"; ConfigValue = $configExplorerTheme; ValueMap = $themeMap
            Description = "Explorer theme"; KeyPath = $personalizeKey; ValueName = "AppsUseLightTheme"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configAutoColorization"; ConfigValue = $configAutoColorization; ValueMap = $enabledMap
            Description = "Automatic accent color"; KeyPath = "Control Panel\Desktop"; ValueName = "AutoColorization"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configColorPrevalenceStartTaskbar"; ConfigValue = $configColorPrevalenceStartTaskbar; ValueMap = $enabledMap
            Description = "Accent on Start and taskbar"; KeyPath = $personalizeKey; ValueName = "ColorPrevalence"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configColorPrevalenceTitleBars"; ConfigValue = $configColorPrevalenceTitleBars; ValueMap = $enabledMap
            Description = "Accent on title bars and borders"; KeyPath = $dwmKey; ValueName = "ColorPrevalence"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configTransparency"; ConfigValue = $configTransparency; ValueMap = $enabledMap
            Description = "Transparency effects"; KeyPath = $personalizeKey; ValueName = "EnableTransparency"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configLaunchTo"; ConfigValue = $configLaunchTo; ValueMap = @{ "computer" = 1; "quick-access" = 2 }
            Description = "Explorer opens to"; KeyPath = $advancedKey; ValueName = "LaunchTo"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configShowFileExtensions"; ConfigValue = $configShowFileExtensions; ValueMap = $invertedMap
            Description = "File extensions visible"; KeyPath = $advancedKey; ValueName = "HideFileExt"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configShowCheckboxes"; ConfigValue = $configShowCheckboxes; ValueMap = $enabledMap
            Description = "Item checkboxes"; KeyPath = $advancedKey; ValueName = "AutoCheckSelect"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configShowTaskView"; ConfigValue = $configShowTaskView; ValueMap = $enabledMap
            Description = "Task View button"; KeyPath = $advancedKey; ValueName = "ShowTaskViewButton"; SupportedOS = $allWindows
        }
        @{
            ConfigName = "configSearchbarModeWin10"; ConfigValue = $configSearchbarModeWin10; ValueMap = @{ "hidden" = 0; "icon" = 1; "box" = 2 }
            Description = "Search bar mode"; KeyPath = $searchKey; ValueName = "SearchboxTaskbarMode"; SupportedOS = $windows10
        }
        @{
            ConfigName = "configSearchbarModeWin11"; ConfigValue = $configSearchbarModeWin11; ValueMap = @{ "hidden" = 0; "icon" = 1; "box" = 2; "icon-label" = 3 }
            Description = "Search bar mode"; KeyPath = $searchKey; ValueName = "SearchboxTaskbarMode"; SupportedOS = $windows11
        }
        @{
            ConfigName = "configShowCortana"; ConfigValue = $configShowCortana; ValueMap = $enabledMap
            Description = "Cortana button"; KeyPath = $advancedKey; ValueName = "ShowCortanaButton"; SupportedOS = $windows10
        }
        @{
            ConfigName = "configShowAllTrayIcons"; ConfigValue = $configShowAllTrayIcons; ValueMap = $invertedMap
            Description = "All tray icons visible"; KeyPath = "Software\Microsoft\Windows\CurrentVersion\Explorer"; ValueName = "EnableAutoTray"; SupportedOS = $windows10
        }
        @{
            ConfigName = "configStartAlignment"; ConfigValue = $configStartAlignment; ValueMap = @{ "left" = 0; "center" = 1 }
            Description = "Start alignment"; KeyPath = $advancedKey; ValueName = "TaskbarAl"; SupportedOS = $windows11
        }
    )

    foreach ($definition in $definitions) {
        if ($null -eq $definition.ConfigValue) { continue }

        @{
            Action      = "Set"
            Description = "$($definition.Description) = $($definition.ConfigValue)"
            KeyPath     = $definition.KeyPath
            ValueName   = $definition.ValueName
            ValueType   = "REG_DWORD"
            ValueData   = ConvertTo-RegistryData -ConfigName $definition.ConfigName -ConfigValue $definition.ConfigValue -ValueMap $definition.ValueMap
            SupportedOS = $definition.SupportedOS
        }
    }
}

function Get-AccentColorSettings {
    if ($null -eq $configAccentColorHex) { return }

    $accentKey   = "Software\Microsoft\Windows\CurrentVersion\Explorer\Accent"
    $accentColor = Get-AccentColor -HexColor $configAccentColorHex
    $accentDword = ConvertTo-AccentDword -RgbColor $accentColor
    $allWindows  = @("Windows10", "Windows11")

    $accentValues = @(
        @{ Description = "Accent color (Explorer)";   KeyPath = $accentKey; ValueName = "AccentColor";     ValueType = "REG_DWORD";  ValueData = $accentDword }
        @{ Description = "Accent color (Start)";      KeyPath = $accentKey; ValueName = "AccentColorMenu"; ValueType = "REG_DWORD";  ValueData = $accentDword }
        @{ Description = "Accent palette";            KeyPath = $accentKey; ValueName = "AccentPalette";   ValueType = "REG_BINARY"; ValueData = ConvertTo-AccentPaletteHex -RgbColor $accentColor }
        @{ Description = "Accent color (title bars)"; KeyPath = "Software\Microsoft\Windows\DWM"; ValueName = "AccentColor"; ValueType = "REG_DWORD"; ValueData = $accentDword }
    )

    foreach ($accentValue in $accentValues) {
        $accentValue.Action      = "Set"
        $accentValue.Description = "$($accentValue.Description) = $configAccentColorHex"
        $accentValue.SupportedOS = $allWindows
        $accentValue
    }
}

function Get-ContextMenuSettings {
    if ($null -eq $configClassicContextMenu) { return }

    # An empty default value on InprocServer32 of these CLSIDs turns the Windows 11 menu off.
    # The first is the menu up to 25H2. The redesigned menu of 26H2 (also rolled out to
    # 24H2 and 25H2 in November 2026) needs the second one as well.
    $modernMenuClassIds = @(
        "{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}"
        "{51668040-5e31-4023-bbe3-149163bd80f1}"
    )

    foreach ($modernMenuClassId in $modernMenuClassIds) {
        $classKey = "Software\Classes\CLSID\$modernMenuClassId"

        if ($configClassicContextMenu) {
            @{
                Action      = "Set"
                Description = "Classic context menu = True $modernMenuClassId"
                KeyPath     = "$classKey\InprocServer32"
                ValueName   = ""
                ValueType   = "REG_SZ"
                ValueData   = ""
                SupportedOS = @("Windows11")
            }
        }
        else {
            @{
                Action      = "Remove"
                Description = "Classic context menu = False $modernMenuClassId"
                KeyPath     = $classKey
                SupportedOS = @("Windows11")
            }
        }
    }
}

function Get-NewsAndInterestsSettings {
    if ($null -eq $configShowNewsAndInterests) { return }

    $viewMode = ConvertTo-RegistryData -ConfigName "configShowNewsAndInterests" -ConfigValue $configShowNewsAndInterests -ValueMap @{ $true = 0; $false = 2 }

    return @{
        Action      = "Set"
        Description = "News and Interests = $configShowNewsAndInterests"
        KeyPath     = "Software\Microsoft\Windows\CurrentVersion\Feeds"
        ValueName   = "EnShellFeedsTaskbarViewMode"
        ValueType   = "REG_DWORD"
        ValueData   = Get-FeedsHashValue -ViewMode $viewMode
        SupportedOS = @("Windows10")
    }
}

function Get-PersonalizationSettings {
    param ([string]$OperatingSystem)

    $settings = @(
        Get-MappedSettings
        Get-AccentColorSettings
        Get-ContextMenuSettings
        if ($OperatingSystem -eq "Windows10") { Get-NewsAndInterestsSettings }
    )

    return $settings | Where-Object { $_.SupportedOS -contains $OperatingSystem }
}

# ---------------------------[ Registry ]---------------------------
function ConvertTo-UnsignedDword {
    param ([object]$Value)

    # PowerShell reads a REG_DWORD above 0x7FFFFFFF back as a negative Int32.
    $signedValue = [int64]0
    if ([int64]::TryParse("$Value", [ref]$signedValue)) {
        return [uint32]($signedValue -band $dwordBitMask)
    }

    return $null
}

function Get-RegistryValueData {
    param ([hashtable]$Setting)

    $propertyName = $Setting.ValueName
    if ([string]::IsNullOrEmpty($propertyName)) { $propertyName = "(default)" }

    $property = Get-ItemProperty -Path "HKCU:\$($Setting.KeyPath)" -Name $propertyName -ErrorAction SilentlyContinue
    if ($null -eq $property) { return $null }

    return $property.$propertyName
}

function Test-RegistryValueMatch {
    param ([hashtable]$Setting)

    $currentData = Get-RegistryValueData -Setting $Setting
    if ($null -eq $currentData) { return $false }

    if ($Setting.ValueType -eq "REG_DWORD") {
        $currentDword = ConvertTo-UnsignedDword -Value $currentData
        return ($null -ne $currentDword) -and ($currentDword -eq (ConvertTo-UnsignedDword -Value $Setting.ValueData))
    }

    if ($Setting.ValueType -eq "REG_BINARY") {
        $currentHex = -join (@($currentData) | ForEach-Object { '{0:x2}' -f $_ })
        return $currentHex -eq $Setting.ValueData
    }

    return "$currentData" -eq "$($Setting.ValueData)"
}

function Test-SettingApplied {
    param ([hashtable]$Setting)

    if ($Setting.Action -eq "Remove") {
        $isKeyPresent = Test-Path -Path "HKCU:\$($Setting.KeyPath)"
        return -not $isKeyPresent
    }

    return Test-RegistryValueMatch -Setting $Setting
}

function Set-RegistryValue {
    param ([hashtable]$Setting)

    $registryKey = "HKCU\$($Setting.KeyPath)"

    if ([string]::IsNullOrEmpty($Setting.ValueName)) {
        # The only default value this script writes is an empty one, and reg.exe wants no /d for that.
        $regOutput = reg.exe add $registryKey /ve /f 2>&1
    }
    else {
        $regOutput = reg.exe add $registryKey /v $Setting.ValueName /t $Setting.ValueType /d "$($Setting.ValueData)" /f 2>&1
    }

    if ($LASTEXITCODE -ne 0) {
        throw "reg.exe exit $LASTEXITCODE, $regOutput"
    }
}

function Invoke-SettingChange {
    param ([hashtable]$Setting)

    if ($Setting.Action -eq "Remove") {
        Remove-Item -Path "HKCU:\$($Setting.KeyPath)" -Recurse -Force -ErrorAction Stop
        return
    }

    Set-RegistryValue -Setting $Setting
}

function Set-PersonalizationSetting {
    param ([hashtable]$Setting)

    $description = $Setting.Description

    if (Test-SettingApplied -Setting $Setting) {
        Write-Log "$description - already set" -Tag "Ok"
        return "Unchanged"
    }

    Write-Log "$description - writing" -Tag "Run"
    Write-Log "HKCU\$($Setting.KeyPath)\$($Setting.ValueName) = $($Setting.ValueData) ($($Setting.ValueType))" -Tag "Debug"

    try {
        Invoke-SettingChange -Setting $Setting
    }
    catch {
        Write-Log "$description - failed, $($_.Exception.Message)" -Tag "Error"
        return "Failed"
    }

    if (Test-SettingApplied -Setting $Setting) {
        Write-Log "$description - set" -Tag "Ok"
        return "Changed"
    }

    Write-Log "$description - failed, registry does not hold the written value" -Tag "Error"
    return "Failed"
}

# ---------------------------[ Wallpaper ]---------------------------
function Test-BrandingWallpaperProvisioned {
    $isFilePresent = Test-Path -Path $brandingWallpaperPath -PathType Leaf
    if (-not $isFilePresent) { return $false }

    if ($null -eq $configWallpaperSha256) { return $true }

    # A file that cannot be read yet yields no hash and counts as not provisioned.
    $fileHash = (Get-FileHash -Path $brandingWallpaperPath -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash
    return $fileHash -eq $configWallpaperSha256.Trim()
}

function Wait-BrandingWallpaper {
    $deadline = (Get-Date).AddMinutes($brandingWallpaperWaitMinutes)

    while (-not (Test-BrandingWallpaperProvisioned)) {
        if ((Get-Date) -ge $deadline) {
            throw "not provisioned within $brandingWallpaperWaitMinutes minutes"
        }
        Start-Sleep -Seconds $brandingWallpaperPollSeconds
    }
}

function Resolve-WallpaperPath {
    param (
        [string]$Wallpaper,
        [string]$OperatingSystem
    )

    if ($Wallpaper -eq "default")  { return $defaultWallpaperPaths[$OperatingSystem] }
    if ($Wallpaper -eq "branding") { return $brandingWallpaperPath }

    return $Wallpaper
}

function Set-DesktopWallpaper {
    param ([string]$Path)

    if (-not (Test-Path -Path $Path -PathType Leaf)) {
        throw "file not found"
    }

    $systemParametersInfoSignature = @'
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
'@

    $user32              = Add-Type -MemberDefinition $systemParametersInfoSignature -Name 'User32' -Namespace 'Win32Wallpaper' -PassThru
    $spiSetDeskWallpaper = 0x0014
    $spifUpdateAndNotify = 0x03

    $isApplied = $user32::SystemParametersInfo($spiSetDeskWallpaper, 0, $Path, $spifUpdateAndNotify) -ne 0
    if (-not $isApplied) {
        throw "SystemParametersInfo rejected the image"
    }
}

# ---------------------------[ Explorer Restart ]---------------------------
function Restart-ExplorerProcess {
    Get-Process -Name explorer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction Stop
    Start-Sleep -Seconds $explorerRestartWaitSeconds

    # Windows normally restarts the shell by itself; start it only when that did not happen.
    $isExplorerRunning = $null -ne (Get-Process -Name explorer -ErrorAction SilentlyContinue)
    if (-not $isExplorerRunning) {
        Start-Process -FilePath "explorer.exe" -ErrorAction Stop
    }
}

# ---------------------------[ Script Start ]---------------------------
Write-Log "==================== Start ====================" -Tag "Start"
Write-Log "$env:COMPUTERNAME | $env:USERNAME | $scriptName" -Tag "Info"
Remove-ExpiredLogFile

# ---------------------------[ Build Settings ]---------------------------
try {
    $operatingSystem         = Get-WindowsRelease
    $personalizationSettings = @(Get-PersonalizationSettings -OperatingSystem $operatingSystem)
}
catch {
    Write-Log "Nothing changed, $($_.Exception.Message)" -Tag "Error"
    Complete-Script -ExitCode 1
}

Write-Log "$operatingSystem, $($personalizationSettings.Count) registry settings configured" -Tag "Info"

# ---------------------------[ Apply Registry Settings ]---------------------------
$changedCount = 0
$failedCount  = 0

foreach ($setting in $personalizationSettings) {
    $settingState = Set-PersonalizationSetting -Setting $setting

    if ($settingState -eq "Changed") { $changedCount++ }
    if ($settingState -eq "Failed")  { $failedCount++ }
}

Write-Log "Registry: $changedCount changed, $failedCount failed" -Tag "Info"

# ---------------------------[ Explorer Restart ]---------------------------
# Before the wallpaper, so the settings are visible while the script waits for the image.
if ($changedCount -gt 0) {
    Write-Log "Restarting Explorer to load $changedCount changed settings" -Tag "Run"
    try {
        Restart-ExplorerProcess
        Write-Log "Explorer restarted" -Tag "Ok"
    }
    catch {
        Write-Log "Explorer restart failed, $($_.Exception.Message)" -Tag "Error"
        $failedCount++
    }
}

# ---------------------------[ Desktop Wallpaper ]---------------------------
if ($null -ne $configWallpaper) {
    $wallpaperPath = Resolve-WallpaperPath -Wallpaper $configWallpaper -OperatingSystem $operatingSystem

    try {
        if ($wallpaperPath -eq $brandingWallpaperPath) {
            Write-Log "Branding wallpaper $brandingWallpaperPath - waiting up to $brandingWallpaperWaitMinutes minutes" -Tag "Run"
            Wait-BrandingWallpaper
            Write-Log "Branding wallpaper $brandingWallpaperPath - provisioned" -Tag "Ok"
        }

        # Applied on every run: Windows shows a cached copy, so a new image at the same path needs a reload.
        Write-Log "Desktop wallpaper $wallpaperPath - applying" -Tag "Run"
        Set-DesktopWallpaper -Path $wallpaperPath
        Write-Log "Desktop wallpaper $wallpaperPath - set" -Tag "Ok"
    }
    catch {
        Write-Log "Desktop wallpaper $wallpaperPath - failed, $($_.Exception.Message)" -Tag "Error"
        $failedCount++
    }
}

# ---------------------------[ Exit ]---------------------------
if ($failedCount -eq 0) {
    Complete-Script -ExitCode 0
}

Complete-Script -ExitCode 1
