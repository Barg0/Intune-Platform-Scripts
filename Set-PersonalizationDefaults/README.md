# 🎨 Set-PersonalizationDefaults

PowerShell script that applies Windows **10** and **11** 🪟 personalization defaults for the **current user** via registry (`HKCU`) and the Win32 wallpaper API. Intended for **Microsoft Intune** ☁️ platform scripts running in **user context** 👤.

## 📋 What it does

- 📄 Reads the **`CONFIGURATION`** block at the top of `Set-PersonalizationDefaults.ps1`.
- 🔍 Detects **Windows 10 vs 11** and only applies settings valid for that OS.
- ⚡ Applies registry values with **`reg.exe`** and reads each one back, **restarts Explorer** 🔄 if any registry value changed, then applies the wallpaper 🖼️. For the **branding wallpaper** it waits until `%ProgramData%\Branding\Wallpaper.jpg` has been provisioned.
- 📝 Writes a **per-user log** under ProgramData (see [Logging](#logging)).

## 🚀 Quick start

1. ✏️ Open **`Set-PersonalizationDefaults.ps1`** in an editor.
2. 🎛️ In the **`CONFIGURATION`** section (lines marked by the banner comments), set each **`$config…`** variable to the value you want, or **`$null`** to **skip** that setting (leave Windows default unchanged).
3. ☁️ Save the file and assign it as an **Intune** → **Scripts** (or **Remediations**) item, **running as the logged-on user** (see [Intune deployment](#intune-deployment)).
4. ✅ After a run, check the log file and exit code: **`0`** means every setting is in place; **`1`** means at least one step failed or the configuration is invalid.

You can also run the script manually on a test machine 🧪 (same user context) to validate behavior before packaging for Intune.

## 💻 Supported platforms

| OS | Status |
| --- | --- |
| 🪟 Windows 11 | ✅ Supported |
| 🪟 Windows 10 | ✅ Supported |

Other OS versions cause the script to exit with code **`1`** ⛔ without applying settings.

## ⚙️ Configuration reference

Every option lives in the **`CONFIGURATION`** block. Allowed values are shown in the table; **`$null`** always means “do not change this setting.” ⏭️

### 🌓 Theme

| Variable | Values | Description |
| --- | --- | --- |
| `$configTaskbarTheme` | `"dark"` \| `"light"` \| `$null` | Light/dark for the system shell (e.g. taskbar) via `Themes\Personalize` |
| `$configExplorerTheme` | `"dark"` \| `"light"` \| `$null` | Light/dark for apps / Explorer via `Themes\Personalize` |

### 🎨 Color

| Variable | Values | Description |
| --- | --- | --- |
| `$configAutoColorization` | `$true` \| `$false` \| `$null` | **Automatic accent from wallpaper** 🖼️ (`Control Panel\Desktop\AutoColorization`). Set **`$false`** if you want a **fixed** accent from `$configAccentColorHex`. |
| `$configAccentColorHex` | `"#RRGGBB"`, `"RRGGBB"`, or `$null` | Custom accent 🎯. When not `$null`, the script writes **`AccentColor`** / **`AccentColorMenu`** under `...\Explorer\Accent`, **`AccentColor`** under `...\DWM`, and a generated **`AccentPalette`** (`REG_BINARY`). Colors are **clamped to Windows’ HSL luminance range (25–75%)** 📊 before encoding; if clamping changes the color, an **Info** log line records input → output hex. |
| `$configColorPrevalenceStartTaskbar` | `$true` \| `$false` \| `$null` | **Accent on Start and taskbar** — `Themes\Personalize\ColorPrevalence` |
| `$configColorPrevalenceTitleBars` | `$true` \| `$false` \| `$null` | **Accent on title bars and window borders** — `DWM\ColorPrevalence` (separate from the Personalize toggle) |
| `$configTransparency` | `$true` \| `$false` \| `$null` | **Transparency effects** ✨ — `Themes\Personalize\EnableTransparency` |

**💡 Windows 11 note (in-script comment):** Windows 11 may still override accent colors for contrast, especially with a **light** taskbar theme. For the most predictable custom accent, keep **`$configTaskbarTheme = "dark"`** when using a fixed hex accent.

### 📁 Explorer

| Variable | Values | Description |
| --- | --- | --- |
| `$configLaunchTo` | `"computer"` \| `"quick-access"` \| `$null` | Default location when opening a new Explorer window |
| `$configShowFileExtensions` | `$true` \| `$false` \| `$null` | Show file extensions for known types |
| `$configShowCheckboxes` | `$true` \| `$false` \| `$null` | Item checkboxes in Explorer |

### 📌 Taskbar

| Variable | Values | Description |
| --- | --- | --- |
| `$configShowTaskView` | `$true` \| `$false` \| `$null` | Task View button visibility |

### 🖼️ Wallpaper

| Variable | Values | Description |
| --- | --- | --- |
| `$configWallpaper` | `"default"` \| `"branding"` \| full path to an image \| `$null` | Desktop wallpaper. `"default"` uses the built-in Windows image (`img0.jpg` on Windows 10, `img19.jpg` on Windows 11). `"branding"` uses `%ProgramData%\Branding\Wallpaper.jpg`. |
| `$configWallpaperSha256` | SHA256 string \| `$null` | Optional, `"branding"` only. Wait for exactly this image instead of any file at that path. |

**Branding wallpaper** 🏢 — this script does not ship the image. The **`Branding-Wallpaper`** Win32 app (toolkit `Branding-Files` in repo `Intune-Win32-Scripts`) creates `%ProgramData%\Branding` in system context (Administrators and SYSTEM full control, Users read) and copies `Wallpaper.jpg` there. With `$configWallpaper = "branding"` this script:

- ⏳ waits up to **15 minutes** for the file, checking every 10 seconds;
- ⛔ exits **`1`** if it does not appear, so Intune runs the script again later;
- 🖼️ applies the wallpaper on every run, because Windows shows a cached copy when a new image arrives at the same path.

⚠️ **About `$configWallpaperSha256`:** Intune reruns a platform script for every user as soon as its content changes, and that rerun resets all settings above, not only the wallpaper. Leave it `$null` and a new image from the Win32 app reaches new users only. Set it to the new hash when existing users should get the new wallpaper too. The app's install log prints the hash.

### 🪟 Windows 10 only

| Variable | Values | Description |
| --- | --- | --- |
| `$configSearchbarModeWin10` | `"hidden"` \| `"icon"` \| `"box"` \| `$null` | Taskbar search appearance |
| `$configShowCortana` | `$true` \| `$false` \| `$null` | Cortana button on the taskbar |
| `$configShowNewsAndInterests` | `$true` \| `$false` \| `$null` | News and interests on the taskbar |
| `$configShowAllTrayIcons` | `$true` \| `$false` \| `$null` | Show all notification area icons |

### 🪟 Windows 11 only

| Variable | Values | Description |
| --- | --- | --- |
| `$configSearchbarModeWin11` | `"hidden"` \| `"icon"` \| `"box"` \| `"icon-label"` \| `$null` | Taskbar search appearance |
| `$configStartAlignment` | `"left"` \| `"center"` \| `$null` | Start button alignment on the taskbar |
| `$configClassicContextMenu` | `$true` \| `$false` \| `$null` | Classic context menu (registry-based; Windows 11 only). Sets both CLSID keys: `{86ca1aa0-...}` for the menu up to 25H2 and `{51668040-...}` for the redesigned menu of 26H2. |

## ☁️ Intune deployment

| Setting | Recommended value |
| --- | --- |
| Run this script using the logged on credentials | ✅ **Yes** |
| Run script in 64-bit PowerShell host | ✅ **Yes** |

The script only touches **`HKEY_CURRENT_USER`** 🔑. It does **not** require elevation, but it **must** run as the user whose profile you want to personalize.

## 📝 Logging

Log file path (per user running the script):

```text
%ProgramData%\IntuneLogs\Scripts\<Username>\Set-PersonalizationDefaults\<yyyyMMdd>.log
```

Example:

```text
C:\ProgramData\IntuneLogs\Scripts\JaneDoe\Set-PersonalizationDefaults\20261227.log
```

One folder per user and script, one file per day; the newest **7** are kept (`$logFileRetention`).

### 🏷️ Log tags

| Tag | Meaning |
| --- | --- |
| `start` / `end` | 🟢 Script lifecycle |
| `get` | 🔍 OS / environment information |
| `run` | ⚡ A change is being applied |
| `o.k.` | ✅ Applied and confirmed, or already correct |
| `error` | ❌ Failure, invalid configuration, or value not confirmed after writing |
| `info` | ℹ️ General messages (including accent luminance clamp notices) |
| `debug` | 🐛 Extra detail (registry path and data of each write) |

Enable **`$logDebug = $true`** in the logging section of the script for troubleshooting; turn it off afterward.

## 🔄 How it works

1. 🔍 **OS detection** — Classifies Windows 10 vs 11 from the build number.
2. 📋 **Build settings** — Builds a list of registry operations from your config, filtered by OS. An invalid config value stops the script here, before anything is changed.
3. ⚡ **Apply and verify** — Skips values that already match, otherwise runs `reg add` and reads the value back.
4. 🔄 **Explorer restart** — Only when a registry value changed, stops and starts `explorer.exe` so shell colors and taskbar update.
5. ⏳ **Wait** — With `"branding"`, waits for `%ProgramData%\Branding\Wallpaper.jpg` (and the SHA256, if set).
6. 🖼️ **Wallpaper** — If configured, sets wallpaper via `SystemParametersInfo`.
7. 🏁 **Exit code** — **`0`** if nothing failed, **`1`** otherwise.

## 🔢 Exit codes

| Code | Meaning |
| --- | --- |
| `0` | ✅ All settings in place |
| `1` | ⛔ Unsupported OS, invalid configuration, or at least one setting, wallpaper or Explorer restart step failed, or the branding wallpaper was not provisioned in time |
