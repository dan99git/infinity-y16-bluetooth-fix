# Infinity Y16 Bluetooth Fix — MediaTek MT7922 Disappearing on Tongfang/Clevo Laptops

> **One-click fix for Bluetooth randomly disappearing on Infinity Y16 (and other Tongfang/Clevo-based) gaming laptops running OEM Control Center 3**

[![OS](https://img.shields.io/badge/Windows-11-blue)](https://www.microsoft.com/windows)
[![License](https://img.shields.io/badge/license-MIT-green)](#license)
[![Laptop](https://img.shields.io/badge/Infinity-Y16-red)](#affected-models)

---

## The Problem

Your Bluetooth completely disappears. The MediaTek Bluetooth adapter vanishes from Device Manager, Settings → Bluetooth shows "Bluetooth is turned off" with no toggle, and your Bluetooth mouse/keyboard/headphones stop working. A reboot doesn't fix it. Toggling airplane mode doesn't fix it. Nothing in the Windows UI can bring it back.

**This affects:**
- **Infinity Y16** (model FRR9R8BW-999-X3D and variants)
- Likely other Tongfang/Clevo-based laptops using **OEM Control Center 3** with **MediaTek MT7922** WiFi/Bluetooth combo card
- Related brands: **Eluktronics**, **XMG**, **Schenker**, **PCSPECIALIST**, **Metabox**, **Maingear**, **Aftershock**, **Illegear**, **Tuxedo** — all use Tongfang/Clevo chassis

### Symptoms
- Bluetooth adapter gone from Device Manager (not even showing as disabled — completely phantom)
- `USB\VID_13D3&PID_3585` (MediaTek BT) not present
- `USB\VID_05E3&PID_0608` (internal USB hub that hosts BT) also gone
- WiFi continues working normally (it's on a separate PCIe interface)
- The XHC2 USB controller (`PCI\VEN_1022&DEV_15B8`) shows OK but its child devices are missing
- Control Center may show Bluetooth as "off" but toggling it does nothing
- May happen after using **Fn+F10** (wireless toggle), after a Windows update, after sleep/hibernate, or seemingly randomly

## Quick Fix

### Option A: Run the Script (Recommended)

1. Download [`Fix_Bluetooth.bat`](Fix_Bluetooth.bat) and [`BT_Recovery.ps1`](BT_Recovery.ps1)
2. Place both files in the same folder (e.g., `C:\Scripts\`)
3. **Double-click `Fix_Bluetooth.bat`** — click Yes on the admin prompt
4. Wait for it to complete

If it says "BLUETOOTH RECOVERED SUCCESSFULLY" — you're done.

### Option B: If Option A Doesn't Work

1. **Shut down** the laptop (full shutdown, not restart/sleep)
2. **Unplug the AC power adapter**
3. **Hold the power button for 30 seconds** (this drains residual charge and resets the Embedded Controller)
4. Plug power back in
5. Boot up
6. Run `Fix_Bluetooth.bat` again
7. **Restart** when prompted (you may see "USB eXtensible Host Controller needs restart")

### Option C: Manual Steps

Open PowerShell **as Administrator** and run:

```powershell
# Enable the Bluetooth USB device if it's disabled
$bt = Get-PnpDevice | Where-Object { $_.InstanceId -like 'USB\VID_13D3&PID_3585*' }
if ($bt) {
    Enable-PnpDevice -InstanceId $bt.InstanceId -Confirm:$false
}

# Restart the XHC2 USB controller to force re-enumeration
$xhc2 = Get-PnpDevice | Where-Object { $_.InstanceId -like '*VEN_1022&DEV_15B8*' }
if ($xhc2) {
    pnputil /restart-device "$($xhc2.InstanceId)"
}

# Scan for hardware changes
pnputil /scan-devices
```

## Root Cause Analysis

The issue has **two layers**:

### Layer 1: EC (Embedded Controller) Power Gate

The laptop's Embedded Controller (EC) firmware uses registers at offsets `0xD8` and `0xD9` to gate USB power to the Bluetooth chip. When these registers are set to a nonzero value, the USB port that hosts the MediaTek BT adapter is physically powered off — the device disappears from the USB bus entirely.

The OEM Control Center 3 software manages these registers through a proprietary WMI ACPI interface. Specifically, it uses:
- `AcpiTest_MULong` WMI class, instance 7 (`ACPI\PNP0C14\1_7`)
- `MyRGBKeyboard.WMIEC.WMIWriteECRAM(UInt64, UInt64)` — a static method inside `GCUService.exe`

When you press Fn+F10 or use Control Center to toggle Bluetooth, it writes to EC[0xD8]/EC[0xD9]. But sometimes the "turn back on" path fails silently, leaving these registers in an "off" state.

### Layer 2: PnP Device Disable

Even when EC power is restored, Windows may still have the BT USB Composite Device (`USB\VID_13D3&PID_3585`) in a `CM_PROB_DISABLED` state. This is a software-level disable that persists across reboots. The device needs to be explicitly re-enabled via `Enable-PnpDevice` or Device Manager.

### Why the Full-Drain Fix Works

Holding the power button for 30 seconds with AC unplugged resets the EC to its default state. On the next boot, the EC initializes with BT power enabled (EC[0xD8]=0x00), and the USB controller enumerates the BT device fresh. Combined with running the recovery script to clear the PnP disable flag, this reliably restores Bluetooth.

## Affected Hardware

| Component | Detail |
|-----------|--------|
| **Laptop** | Infinity Y16 (Tongfang chassis, model FRR9R8BW-999-X3D) |
| **BIOS** | American Megatrends N.1.12COM03 |
| **CPU** | AMD Ryzen 9 9955HX3D (Zen 5 + 3D V-Cache) |
| **WiFi/BT** | MediaTek MT7922 (WiFi 6E 160MHz + Bluetooth 5.3) |
| **BT USB ID** | `USB\VID_13D3&PID_3585` (Azurewave/IMC Networks) |
| **USB Hub** | `USB\VID_05E3&PID_0608` (Genesys Logic internal hub) |
| **USB Controller** | AMD USB 3.0 eXtensible Host Controller (XHC2) — `PCI\VEN_1022&DEV_15B8` |
| **OEM Software** | Control Center 3 v5.55.51.56 (GCUService.exe + GCUBridge.exe) |
| **OS** | Windows 11 Home (build 26200+) |

## Potentially Affected Models

This issue likely affects **any Tongfang/Clevo laptop** using OEM Control Center 3 with the MediaTek MT7922 combo card. Known Tongfang/Clevo rebrand partners include:

| Brand | Region | Common Models |
|-------|--------|---------------|
| **Infinity** | Australia | Y16, W17, X17 |
| **Eluktronics** | USA | various |
| **XMG** | Europe | various |
| **Schenker** | Germany | various |
| **PCSPECIALIST** | UK | various |
| **Metabox** | Australia | various |
| **Maingear** | USA | various |
| **Aftershock** | Singapore | various |
| **Illegear** | Malaysia | various |
| **Tuxedo** | Germany | various |
| **Mechrevo** | China | various |
| **Hasee (神舟)** | China | various |

If your laptop has `GCUService.exe`, `GCUBridge.exe`, or "Control Center 3" installed, and uses a MediaTek WiFi/BT card, this fix may work for you.

## Technical Deep Dive

See [TECHNICAL.md](TECHNICAL.md) for the full reverse-engineering writeup, including:

- EC register mapping and ACPI WMI interface details
- How GCUService.exe communicates with the EC
- The `GetSetULong(UInt64)` packing format
- The `Smrw` (SMRW_CMD_READ=0xBB / SMRW_CMD_WRITE=0xAA) protocol
- Why direct EC writes via ACPIDriverDll don't persist
- USB power topology on XHC2
- .NET metadata reverse engineering of GCUService.exe

## Files

| File | Description |
|------|-------------|
| [`Fix_Bluetooth.bat`](Fix_Bluetooth.bat) | Double-click launcher (requests admin) |
| [`BT_Recovery.ps1`](BT_Recovery.ps1) | Main recovery script |
| [`TECHNICAL.md`](TECHNICAL.md) | Full technical analysis & reverse engineering |
| [`TROUBLESHOOTING.md`](TROUBLESHOOTING.md) | Scenario-based troubleshooting guide |
| [`docs/AFFECTED-MODELS.md`](docs/AFFECTED-MODELS.md) | Full list of affected laptop brands & models |
| [`CHANGELOG.md`](CHANGELOG.md) | Version history |

## FAQ

**Q: Will this break anything?**
A: No. The script only re-enables the Bluetooth device and restarts the USB controller. It doesn't modify BIOS, drivers, or system files.

**Q: Do I need to run this every time?**
A: Only when Bluetooth disappears. If it keeps happening, consider:
- Avoiding Fn+F10 (wireless toggle hotkey)
- Updating Control Center to the latest version
- Checking for BIOS updates from Infinity/Tongfang
- Disabling Fast Startup in Windows (`powercfg /h off`)

**Q: Will this work on other MediaTek BT issues?**
A: This specifically fixes the EC power-gate + PnP disable issue on Tongfang/Clevo laptops. If your BT disappeared for a different reason (driver corruption, Windows Update, etc.), this may not help — but it won't hurt to try.

**Q: My laptop is from a different brand but uses the same chassis. Will this work?**
A: Likely yes, if you have Control Center 3 / GCUService.exe installed. The EC register offsets and WMI interface are part of the Tongfang firmware, shared across all rebrand partners.

**Q: What if Bluetooth works but my devices don't reconnect?**
A: Go to Settings → Bluetooth & Devices, toggle Bluetooth off then on. Your paired devices should reconnect.

## Keywords (SEO)

Infinity Y16 Bluetooth not working, Infinity laptop Bluetooth disappeared, MediaTek MT7922 Bluetooth missing, Tongfang Bluetooth fix, Clevo Bluetooth disappeared, Control Center 3 Bluetooth bug, VID_13D3 PID_3585 missing, Bluetooth adapter phantom device, XHC2 USB controller Bluetooth, GCUService Bluetooth, Fn+F10 Bluetooth broken, AMD laptop Bluetooth gone, WiFi works but Bluetooth missing, Bluetooth vanished after sleep, MediaTek WiFi 6E Bluetooth not showing, Eluktronics Bluetooth fix, XMG Bluetooth fix, Schenker Bluetooth fix, OEM Control Center Bluetooth toggle broken, EC register Bluetooth power, embedded controller Bluetooth disable

## License

MIT License — use freely. If this saved you hours of frustration, consider starring the repo.

## Contributing

Found a variation of this issue? Have a fix for a different model? PRs and Issues welcome.
