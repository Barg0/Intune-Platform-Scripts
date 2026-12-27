# Set-KerberosFarKdcTimeout

This **Platform Script** for **Microsoft Intune** configures the `FarKdcTimeout` registry value under Kerberos settings to `0`. This optimization ensures faster Kerberos ticket retrieval in VPN scenarios involving **Windows Hello for Business** with **Microsoft Entra Kerberos for on-prem authentication** on **Entra-joined (cloud-native) devices**.

---

## ⚙️ What It Does

The script sets the following registry value:

| Registry Path                                                                 | Value Name      | Type    | Data |
| ----------------------------------------------------------------------------- | --------------- | ------- | ---- |
| `HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters` | `FarKdcTimeout` | `DWORD` | `0`  |

---

### 💡 Why Are We Doing This?

When users start their devices outside the corporate network, they typically rely on a VPN to access on-prem resources such as file shares. During login process, the system may attempt to request Kerberos tickets before the VPN is connected — causing failures due to lack of connectivity with a domain controller.

By setting `FarKdcTimeout = 0`, the system avoids waiting for retries.

🔗 Microsoft Documentation:
[Entra Private Access - On-Prem SSO](https://microsoft.github.io/GlobalSecureAccess/Entra%20Private%20Access/OnPremSSO/)

---

## 📄 Logging

### Example Log Output:

```
2026-12-27 15:20:54 [ start ] ==================== Start ====================
2026-12-27 15:20:54 [ info  ] WS-81F690CC7DE6 | WS-81F690CC7DE6$ | Set-KerberosFarKdcTimeout
2026-12-27 15:20:54 [ get   ] HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters\FarKdcTimeout is (not set)
2026-12-27 15:20:54 [ run   ] HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters\FarKdcTimeout = 0 - writing
2026-12-27 15:20:54 [ o.k.  ] HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Control\Lsa\Kerberos\Parameters\FarKdcTimeout = 0 - set
2026-12-27 15:20:54 [ info  ] Runtime 00:00:00.02
2026-12-27 15:20:54 [ info  ] Exit 0
2026-12-27 15:20:54 [ end   ] ==================== End ====================
```

Exit code `0`: value set and read back, or already set. Exit code `1`: write failed or the value could not be confirmed.

> [!TIP]
> The **📄 Log file** for this script is saved per day, the newest 7 are kept:
>
> ```
> C:  
> ├─📁 ProgramData
> │  └─📁 IntuneLogs
> │     └─📁 Scripts
> │        └─📁 PC01$            (computer account: the script runs as SYSTEM)
> │           └─📁 Set-KerberosFarKdcTimeout
> │              └─📄 20261227.log
> ```
> To enable log collection from this custom directory using the **Collect diagnostics** feature in Intune, deploy the following platform script:
>
> [Add-DiagnosticsLogDirectory](https://github.com/Barg0/Intune-Platform-Scripts/tree/main/Add-DiagnosticsLogDirectory)

---

## 📋 Intune Script Settings

In the [Intune Admin Center](https://intune.microsoft.com):

Navigate to:
`Devices` → `Windows` → `Scripts and remediations` → `Platform scripts` → `Create`

Use these settings:

| Setting                                     | Value |
| ------------------------------------------- | ----- |
| Run this script using logged-on credentials | No    |
| Enforce script signature check              | No    |
| Run script in 64-bit PowerShell             | Yes   |

---
