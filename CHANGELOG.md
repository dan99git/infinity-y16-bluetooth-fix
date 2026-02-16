# Changelog

All notable changes to this project will be documented in this file.

## [1.0.0] — 2026-02-16

### Added
- `BT_Recovery.ps1` — main recovery script
  - EC register fix via OEM WMIWriteECRAM (writes EC[0xD8]=0, EC[0xD9]=0)
  - Fallback to ACPIDriverDll.dll direct EC write
  - PnP device re-enable for disabled BT adapter
  - XHC2 USB controller restart for re-enumeration
  - Hardware scan and verification
  - Detailed logging to `bt_recovery_log.txt`
- `Fix_Bluetooth.bat` — double-click launcher with auto admin elevation
- `README.md` — full documentation with symptoms, quick fix, root cause analysis
- `TECHNICAL.md` — reverse engineering deep dive (EC registers, WMI ACPI, SMRW protocol, GCUService internals)
- `TROUBLESHOOTING.md` — scenario-based troubleshooting guide
- `docs/AFFECTED-MODELS.md` — list of affected Tongfang/Clevo rebrand partners
- Issue templates for bug reports and model confirmations
