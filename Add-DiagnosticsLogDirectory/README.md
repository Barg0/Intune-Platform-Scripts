# Add-DiagnosticsLogDirectory

This **platform script** for **Microsoft Intune** configures a custom directory for the **Collect diagnostics** feature to pull logs from.

---

## 🛠️ Configuration

`Add-DiagnosticsLogDirectory.ps1` writes one registry value. The value name is the file pattern to collect:

```powershell
$registryKey       = "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\MdmDiagnostics\Area\DeviceProvisioning\FileEntry"
$registryValueName = '%ProgramData%\IntuneLogs*.*'
$registryValueData = 255
```

> [!Note]
> The pattern must end in `*.*` so all files are included. Subfolders are collected too.

---

## </> Behavior

Collected logs will be included in the `.cab` file under the `FoldersFiles temp_MDMDiagnostics_mdmlogs` directory.

### Example:

```
📦 DiagLogs-WS-612C05C43D39-20250529T111442Z.zip   
├─📁 (77) FoldersFiles temp_MDMDiagnostics_mdmlogs-2025-05-29-11-05-38_cab
│  └─📦 mdmlogs-2025-05-29-11-05-38.cab
│     ├─📄 IntuneLogs-Applications-7-Zip-detection.log
│     ├─📄 IntuneLogs-Applications-7-Zip-install.log
│     ├─📄 IntuneLogs-Scripts-PC01$-Set-KerberosFarKdcTimeout-20261227.log
│     └─📄 IntuneLogs-Scripts-PC01$-Remove-BuiltInApps-20261227.log
```

---

## ✅ Why Use a Custom Log Folder?

The default folder used by the  `Intune Management Extension` is:

```
C:\ProgramData\Microsoft\IntuneManagementExtension\Logs
```
It is possible to write logs there; however, if your script runs with **logged-on user credentials**, it may not have permission to write there. A custom folder like `%ProgramData%\IntuneLogs` ensures that logs are written successfully regardless of the execution context.

---

## 📋 Intune Script Settings

In the [Intune Admin Center](https://intune.microsoft.com):

Navigate to:
`Devices` → `Windows` → `Scripts and remediations` → `Platform scripts` → `Create`

| Setting                                     | Value |
| ------------------------------------------- | ----- |
| Run this script using logged-on credentials | `No`  |
| Enforce script signature check              | `No`  |
| Run script in 64-bit PowerShell             | `Yes` |

---

## 📝 Logging

```
%ProgramData%\IntuneLogs\Scripts\<UserName>\Add-DiagnosticsLogDirectory\<yyyyMMdd>.log
```

One file per day, the newest 7 are kept. As SYSTEM, `<UserName>` is the computer account (`PC01$`).

## ✅ Exit Codes

| Code | Meaning |
|------|---------|
| `0` | Value set and read back, or already set |
| `1` | Write failed or the value could not be confirmed |
