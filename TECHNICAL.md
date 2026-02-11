# Technical Deep Dive: Infinity Y16 Bluetooth Disappearing Issue

This document covers the full reverse-engineering effort to understand and fix the Bluetooth disappearing issue on Tongfang/Clevo-based laptops using OEM Control Center 3.

---

## Table of Contents

1. [System Architecture](#system-architecture)
2. [USB Topology](#usb-topology)
3. [Embedded Controller (EC)](#embedded-controller-ec)
4. [OEM Control Center 3 Architecture](#oem-control-center-3-architecture)
5. [WMI ACPI Interface](#wmi-acpi-interface)
6. [GCUService.exe Internals](#gcuserviceexe-internals)
7. [The SMRW Protocol](#the-smrw-protocol)
8. [GetSetULong2 Packing Format](#getsetulong2-packing-format)
9. [ACPIDriverDll.dll Exports](#acpidriverdll-exports)
10. [Failed Approaches](#failed-approaches)
11. [The Working Fix](#the-working-fix)
12. [EC Register Reference](#ec-register-reference)
13. [Reverse Engineering Methodology](#reverse-engineering-methodology)

---

## System Architecture

### Hardware Overview

```
┌────────────────────────────────────────────────────────┐
│  CPU: AMD Ryzen 9 9955HX3D (Zen 5 + 3D V-Cache)      │
│  Chipset: AMD (PCI Bus 7/8)                            │
├────────────────────────────────────────────────────────┤
│                                                        │
│  XHC0 (USB 3.0) ── Root Hub ── External USB ports      │
│  VEN_1022&DEV_15B8                                     │
│                                                        │
│  XHC2 (USB 3.0) ── Root Hub ── Internal USB hub        │
│  VEN_1022&DEV_15B8             VID_05E3&PID_0608       │
│  SUBSYS_50041D05               └── MediaTek MT7922 BT  │
│                                    VID_13D3&PID_3585   │
│                                                        │
│  MediaTek MT7922 WiFi ── PCIe (separate interface)     │
│                                                        │
│  Embedded Controller (EC) ── ACPI ── WMI ── OS         │
│  Registers 0xD8, 0xD9 = BT USB power gate             │
│                                                        │
│  OEM Control Center 3                                  │
│  └── GCUService.exe (manages EC via WMI ACPI)          │
│  └── GCUBridge.exe (IPC service, port 13688)           │
│  └── SystrayComponent.exe (system tray UI)             │
│  └── OSDTpDetect.exe (on-screen display)               │
└────────────────────────────────────────────────────────┘
```

### Key Insight: WiFi and Bluetooth Are Separate

The MediaTek MT7922 is a **combo card** with two interfaces:
- **WiFi**: Connected via PCIe — always powered, never affected by this bug
- **Bluetooth**: Connected via USB through an internal hub on XHC2 — powered by EC

This is why WiFi keeps working while Bluetooth completely vanishes.

---

## USB Topology

The Bluetooth adapter sits behind **three levels** of USB hierarchy:

```
XHC2 (PCI\VEN_1022&DEV_15B8\4&E055AD3&0&0043)
└── USB Root Hub (USB\ROOT_HUB30\...)
    └── Port #1: Generic USB Hub (USB\VID_05E3&PID_0608\6&11814C72&0&1)
        └── Port #2: USB Composite Device (USB\VID_13D3&PID_3585\000000000)
            ├── MI_00: MediaTek Bluetooth Adapter
            └── MI_02: Bluetooth Radio (software component)
```

ACPI path: `_SB_/PCI0/GP19/XHC2/RHUB/GHUB/HSBT/BTMD`

When EC[0xD8] is set to a nonzero value, **the entire USB hub** (`VID_05E3&PID_0608`) loses power. It's not just the BT adapter that disappears — the hub itself becomes phantom, as if physically disconnected.

---

## Embedded Controller (EC)

The EC is a microcontroller on the laptop motherboard that manages:
- Keyboard backlight
- Fan speed
- Battery charging
- Power management
- **Bluetooth USB port power** (registers 0xD8, 0xD9)

### EC Bluetooth Registers

| Offset | Purpose | ON Value | OFF Values |
|--------|---------|----------|------------|
| `0xD8` | BT power state primary | `0x00` | `0x01`–`0x07` (incrementing) |
| `0xD9` | BT power state secondary | `0x00` | `0x01`–`0x07` (tracks 0xD8) |

**Important observations:**
- When `SetULong(12)` (OSD_BTON) is fired, EC[0xD8] **increments** (e.g., 0x03 → 0x04) instead of going to 0x00. This is a firmware bug or feature — the OSD event alone doesn't toggle BT power.
- Direct EC writes via `ACPIDriverDll.WriteEC()` are **overridden by firmware** within milliseconds. The EC firmware monitors these registers and reverts unauthorized writes.
- The only reliable EC write path is through the OEM's internal `WMIWriteECRAM` method, which uses the proper ACPI method that the EC firmware accepts.

### EC Snapshot Comparison (BT ON vs BT OFF)

| Offset | BT ON | BT OFF | Notes |
|--------|-------|--------|-------|
| `0x25` | `0x2C` | `0x29` | Status flags |
| `0xD0`–`0xD7` | `0x89` | `0x89` | Unchanged |
| `0xD8` | `0x00` | `0x05`+ | **BT power primary** |
| `0xD9` | `0x00` | `0x05`+ | **BT power secondary** |
| `0xDC` | `0x35` | `0x35` | Unchanged |
| `0xDF` | `0x65` | `0x62` | Related flags (firmware-controlled, can't be written) |

---

## OEM Control Center 3 Architecture

Control Center 3 is a UWP/Win32 hybrid app by Tongfang (rebranded by Infinity) that manages hardware features.

### Installed Components

```
C:\Program Files\OEM\Control Center\AiStoneService\
├── MyControlCenter\
│   ├── GCUService.exe          (15.9 MB, .NET assembly — main service)
│   ├── ACPIDriverDll.dll       (native — direct EC/PCI/IO access)
│   ├── UWAirplane.dll          (native — airplane mode control)
│   ├── BTSavingSettings\
│   │   └── BTSavingSettings.json   (empty file — BT state not persisted!)
│   └── Config\
│       └── DeviceBase64.dll        (binary config data)
├── GCUBridge.exe               (IPC bridge, TCP port 13688)
└── ...
```

### Services and Processes

| Process | Role | Details |
|---------|------|---------|
| `GCUService.exe` | Main service | .NET, manages EC/WMI, 15.9 MB |
| `GCUBridge.exe` | IPC bridge | Listens on TCP port 13688, binary .NET protocol |
| `OSDTpDetect.exe` | OSD handler | Detects Fn keys, displays on-screen popups |
| `SystrayComponent.exe` | System tray | Quick-access control panel |
| `ControlCenter3` | UWP app | v5.55.51.56, main UI |

### Critical Bug: BTSavingSettings.json is EMPTY

The BT state configuration file at `BTSavingSettings\BTSavingSettings.json` is a **zero-byte empty file**. This means Control Center has no persistent record of the BT toggle state. If the service restarts or the toggle logic encounters an error, it has no way to restore the previous state.

---

## WMI ACPI Interface

The laptop exposes EC and hardware control through WMI (Windows Management Instrumentation) backed by ACPI methods.

### WMI Classes (root\WMI namespace)

| Class | Instances | Purpose |
|-------|-----------|---------|
| `AcpiTest_MULong` | 10 (index 0–9) | Hardware control methods |
| `AcpiTest_MPackage` | 3 (index 0–2) | Package-based methods |
| `AcpiTest_EventULong` | Event class | Hotkey/OSD event notifications |

### AcpiTest_MULong Methods

```
GetULong()              → returns UInt32 (empty on all instances)
SetULong(Data: UInt32)  → fires OSD event
FireULong(Hack: UInt32) → event trigger (returns empty)
GetSetULong(Data: UInt64) → packed read/write to ACPI
GetButton(Data: UInt64) → returns 0xFFFFFFFF always
```

### Instance 7 — The OSD/Control Instance

Instance `ACPI\PNP0C14\1_7` is the one used by Control Center for hardware toggle events:

| OSD Code | `SetULong` Value | Meaning |
|----------|-----------------|---------|
| OSD_BTON | 12 | Bluetooth ON event |
| OSD_BTOFF | 13 | Bluetooth OFF event |
| OSD_Radio_On | (varies) | All radios on |
| OSD_Radio_Off | (varies) | All radios off |

**Important**: `SetULong(12)` fires the OSD_BTON *event* — it doesn't directly write EC registers. It's a notification to the OSD handler that the user wants BT on. The actual EC write is supposed to be performed by GCUService in response, but this path is unreliable.

### WMI Filter Escaping Gotcha

When using `Get-WmiObject -Filter`, backslashes in instance names need **double-escaping**:

```powershell
# WRONG — returns null:
Get-WmiObject -Namespace root\WMI -Class AcpiTest_MULong -Filter "InstanceName='ACPI\PNP0C14\1_7'"

# CORRECT:
Get-WmiObject -Namespace root\WMI -Class AcpiTest_MULong -Filter "InstanceName='ACPI\\PNP0C14\\1_7'"

# ALSO CORRECT — use Where-Object instead:
Get-WmiObject -Namespace root\WMI -Class AcpiTest_MULong | Where-Object { $_.InstanceName -like '*1_7*' }
```

---

## GCUService.exe Internals

GCUService.exe is a 15.9 MB .NET assembly containing all the hardware management logic.

### Relevant Types

| Type | Namespace | Notes |
|------|-----------|-------|
| `WMIEC` | `MyRGBKeyboard` | **Static** methods for EC access (the working one) |
| `WMIEC` | `MyControlCenter` | Instance methods, requires constructor args |
| `Smrw` | (internal) | Low-level SMRW protocol wrapper |
| `GetSetULong2` | (internal) | Packs parameters into UInt64 for WMI |

### Key Methods in MyRGBKeyboard.WMIEC (Static)

```csharp
// Read an EC register via WMI
static Boolean WMIReadECRAM(UInt64 Addr, ref Object data)

// Write an EC register via WMI — THIS IS THE ONE THAT WORKS
static Void WMIWriteECRAM(UInt64 Addr, UInt64 Value)

// Low-level SMRW wrapper
static Void Smrw(UInt64 Cmd, UInt64 Value, ref Object RetData)

// Pack and call GetSetULong
static Void GetSetULong2(UInt64 Cmd, ref Object RetData)

// 5-param overload for full control
static Void GetSetULong2(UInt64 Cmd, UInt64 Addr, UInt64 Offset, UInt64 Value, ref Object RetData)
```

### How to Invoke WMIWriteECRAM from PowerShell

```powershell
$gcuPath = "C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter\GCUService.exe"
$gcuDir = Split-Path $gcuPath

# Register assembly resolver for dependencies
$handler = [System.ResolveEventHandler]{
    param($sender, $args)
    $name = $args.Name.Split(',')[0]
    $dll = Join-Path $gcuDir "$name.dll"
    if (Test-Path $dll) { return [System.Reflection.Assembly]::LoadFrom($dll) }
    return $null
}
[System.AppDomain]::CurrentDomain.add_AssemblyResolve($handler)

# Load GCUService and get the static WMIEC class
$asm = [System.Reflection.Assembly]::LoadFrom($gcuPath)
$wmiec = $asm.GetType("MyRGBKeyboard.WMIEC")
$writeMethod = $wmiec.GetMethod("WMIWriteECRAM", [Type[]]@([UInt64],[UInt64]))

# Write EC[0xD8] = 0 (enable BT power)
$writeMethod.Invoke($null, @([UInt64]0xD8, [UInt64]0x00))
$writeMethod.Invoke($null, @([UInt64]0xD9, [UInt64]0x00))
```

---

## The SMRW Protocol

SMRW ("Smart Read/Write"?) is a low-level protocol used by GCUService to communicate with the EC via WMI `SetULong`.

### SMRW Constants (from .NET metadata)

| Constant | Value | Purpose |
|----------|-------|---------|
| `SMRW_CMD_OFFSET` | 0 | Command field at bit 0 |
| `SMRW_VALUE_OFFSET` | 8 | Value field at bit 8 |
| `SMRW_CMD_READ` | `0xBB` | Read command |
| `SMRW_CMD_WRITE` | `0xAA` | Write command |
| `SMRW_CMD_MIN` | `0x00` | Minimum valid command |
| `SMRW_CMD_MAX` | `0xFF` | Maximum valid command |

### SMRW UInt32 Packing (for SetULong)

```
Bits  0–7:  CMD    (0xBB=read, 0xAA=write)
Bits  8–15: VALUE  (data byte to read/write)
Bits 16–31: (address/offset — exact layout uncertain)
```

When `WMIWriteECRAM` is called, it constructs an SMRW-packed UInt32 and passes it to `SetULong` on WMI instance 7. The ACPI method associated with that instance interprets the packed value and performs the actual EC register write.

---

## GetSetULong2 Packing Format

The `GetSetULong(UInt64)` method on `AcpiTest_MULong` uses a different packing format, primarily for Smart APC Table access:

### Constants (from .NET Constant table)

| Constant | Value | Purpose |
|----------|-------|---------|
| `GETSETULONG2_ADDR_OFFSET` | 0 | Address at bit 0 (32-bit) |
| `GETSETULONG2_VALUE_OFFSET` | 32 | Value at bit 32 (8-bit) |
| `GETSETULONG2_OFFSET_OFFSET` | 40 | Register offset at bit 40 (16-bit) |
| `GETSETULONG2_CMD_OFFSET` | 56 | Command at bit 56 (8-bit) |
| `GETSETULONG2_CMD_READ_SMART_APC_TABLE` | 12 (0x0C) | Read Smart APC |
| `GETSETULONG2_CMD_WRITE_SMART_APC_TABLE` | 13 (0x0D) | Write Smart APC |

### UInt64 Layout

```
Byte 7    Byte 6    Byte 5    Byte 4    Byte 3-0
┌────────┬─────────┬─────────┬─────────┬────────────────────┐
│  CMD   │ OFFSET  │ OFFSET  │  VALUE  │       ADDR         │
│ bit 56 │ bit 48  │ bit 40  │ bit 32  │     bits 0-31      │
└────────┴─────────┴─────────┴─────────┴────────────────────┘
```

**Note**: Commands 0x0C and 0x0D are specifically for **Smart APC Table** access, NOT direct EC register access. When used for EC reads/writes, GetSetULong always returns 0 — it's an echo chamber. The actual EC access uses the SMRW protocol through `SetULong(UInt32)`, not `GetSetULong(UInt64)`.

---

## ACPIDriverDll.dll Exports

This native DLL provides direct hardware access. Exported functions:

```
ReadEC(byte offset) → byte         // Read EC register
WriteEC(byte offset, byte value)   // Write EC register (firmware may override)
ReadPCI(...)                       // Read PCI config space
WritePCI(...)                      // Write PCI config space
ReadMEMB(...)                      // Read memory-mapped I/O
WriteMEMB(...)                     // Write memory-mapped I/O
ReadCMOS(...)                      // Read CMOS/BIOS settings
WriteCMOS(...)                     // Write CMOS/BIOS settings
```

### EC Write Limitation

`ACPIDriverDll.WriteEC()` performs a direct I/O port write to the EC (ports 0x62/0x66). However, the EC firmware **monitors these registers and overrides unauthorized writes** within milliseconds. This makes it unreliable for persistent changes.

The OEM's `WMIWriteECRAM` works because it goes through the proper ACPI method path, which the EC firmware recognizes as an authorized write source.

---

## Failed Approaches

During debugging, the following approaches were tried and failed:

### 1. Direct EC Writes via ACPIDriverDll
- Wrote EC[0xD8]=0x00 via `WriteEC(0xD8, 0)` 
- EC firmware overrode the value back within milliseconds
- **Verdict**: Not viable — firmware rejects direct I/O writes

### 2. WMI SetULong(12) — OSD BT ON Event
- Fired on instance 7, which is the correct OSD handler instance
- EC[0xD8] incremented (0x03→0x04→0x05) instead of going to 0x00
- The event fires but nobody handles it correctly for EC writes
- **Verdict**: OSD events are notifications, not direct hardware commands

### 3. WMI GetSetULong(UInt64) for EC Access
- Packed various combinations with CMD=0x0C/0x0D
- Always returned 0 or echoed the input
- These commands are for Smart APC Table, not EC registers
- **Verdict**: Wrong interface — GetSetULong is not for EC access

### 4. XHC2 Controller Disable/Enable
- Disabled and re-enabled the USB controller
- When EC power is off, the hub doesn't come back
- When EC power is on AND device is PnP-enabled, it helps
- **Verdict**: Necessary but not sufficient on its own

### 5. PnP Device Removal + Rescan
- Removed phantom ghost devices via `pnputil /remove-device`
- Scanned for hardware changes via `pnputil /scan-devices`
- Devices didn't re-enumerate because USB port was still powered off
- **Verdict**: Only works after EC power is restored

### 6. MyControlCenter.WMIEC (Instance Class)
- Tried to invoke `WMIWriteECRAM` from the instance WMIEC class
- Failed with "No parameterless constructor" — requires GCUService context
- **Verdict**: Wrong class — use `MyRGBKeyboard.WMIEC` (static) instead

---

## The Working Fix

The fix requires addressing both layers:

### Step 1: EC Power Restore (if applicable)

Use .NET reflection to call `MyRGBKeyboard.WMIEC.WMIWriteECRAM`:
```powershell
$writeMethod.Invoke($null, @([UInt64]0xD8, [UInt64]0x00))
$writeMethod.Invoke($null, @([UInt64]0xD9, [UInt64]0x00))
```

If GCUService.exe isn't available, a full power drain (unplug + hold power 30s) resets the EC.

### Step 2: PnP Device Enable

```powershell
$bt = Get-PnpDevice | Where-Object { $_.InstanceId -like 'USB\VID_13D3&PID_3585*' }
Enable-PnpDevice -InstanceId $bt.InstanceId -Confirm:$false
```

### Step 3: USB Controller Restart

```powershell
$xhc2 = Get-PnpDevice | Where-Object { $_.InstanceId -like '*VEN_1022&DEV_15B8*' }
pnputil /restart-device "$($xhc2.InstanceId)"
```

### Step 4: PnP Scan

```powershell
pnputil /scan-devices
```

After steps 1-4, the MediaTek BT adapter should reappear. If a "restart required" notification appears for the USB eXtensible Host Controller, restart the laptop and BT will be working.

---

## EC Register Reference

### Known EC Regions

| Range | Purpose |
|-------|---------|
| `0x00`–`0x0F` | System status |
| `0x25` | Flags (bit 2 correlates with BT state) |
| `0xD0`–`0xD7` | Usually `0x89` (static/unused?) |
| `0xD8` | **BT power state primary** |
| `0xD9` | **BT power state secondary** |
| `0xDC` | Usually `0x35` |
| `0xDF` | Related flags (firmware-controlled, read-only in practice) |

---

## Reverse Engineering Methodology

### Tools Used
- **PowerShell** with `Get-WmiObject`, `Invoke-WmiMethod`, `Get-PnpDevice`
- **Python** with `ctypes` for DLL interaction and binary parsing
- **.NET Reflection** for analyzing GCUService.exe
- **PE/.NET metadata parsing** — custom Python code to navigate ECMA-335 tables
- `pnputil` for device management
- `ACPIDriverDll.dll` for direct EC reads

### .NET Metadata Parsing

To find the SMRW and GetSetULong2 constants, we parsed the .NET PE metadata manually:

1. Found BSJB signature (`.NET metadata header`) at file offset `0x86A428`
2. Located `#~` stream (metadata tables) at offset `0x86A494`
3. Parsed Field table (table 4, 10242 rows) to find fields by name
4. Cross-referenced Constant table (table 11, 2801 rows) to get literal values
5. Used HasConstant coded index (2-bit tag: 0=Field, 1=Param, 2=Property) to match fields to their constant values

Key fields found:
- Fields #6965–#6976: SMRW and GETSETULONG2 constants
- Fields #2458–#2459: Duplicate SMRW_CMD_READ/WRITE in a different class

### Timeline

The full debugging session took approximately 2 hours across ~16 script iterations:

1. EC register identification and direct write attempts
2. WMI ACPI interface enumeration and OSD event testing
3. Control Center reinstallation and service verification
4. GCUBridge TCP protocol probing (binary, non-HTTP)
5. GCUService.exe string analysis and .NET type discovery
6. WMI method signature enumeration
7. .NET PE metadata parsing for constant extraction
8. GetSetULong2 format decode (found Smart APC, not EC)
9. SMRW protocol identification
10. .NET reflection to find static WMIWriteECRAM method
11. EC write + PnP enable = working BT

---

*Last updated: February 2026*
