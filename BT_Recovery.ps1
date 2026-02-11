<#
.SYNOPSIS
    BT_Recovery.ps1 - One-click Bluetooth recovery for Infinity Y16 / Tongfang / Clevo laptops
    
.DESCRIPTION
    Fixes the recurring issue where the MediaTek MT7922 Bluetooth adapter
    (USB\VID_13D3&PID_3585) disappears or becomes disabled/phantom.
    
    Root cause: The OEM Control Center 3 / EC firmware can disable the BT 
    USB composite device at the PnP level (CM_PROB_DISABLED) and/or cut 
    USB port power via EC registers 0xD8/0xD9.
    
    This script performs the fix in order:
      1. Write EC[0xD8]=0, EC[0xD9]=0 via OEM's WMIWriteECRAM 
      2. Enable the BT USB composite device if disabled
      3. Restart the XHC2 USB controller to force re-enumeration
      4. PnP scan for hardware changes
      5. Verify BT adapter is present and working
    
    If this doesn't work, try: shut down → unplug power → hold power 
    button 30 seconds → plug in → boot → run this script → restart.
    
.NOTES
    MUST RUN AS ADMINISTRATOR
    GitHub: https://github.com/YOUR_USERNAME/infinity-y16-bluetooth-fix
    
    Tested on:
      - Infinity Y16 (FRR9R8BW-999-X3D)
      - Control Center 3 v5.55.51.56
      - Windows 11 Home (build 26200+)
      - MediaTek MT7922 WiFi/BT
      
    Should work on any Tongfang/Clevo laptop using Control Center 3
    with MediaTek MT7922 or similar combo WiFi/BT card.
#>

param(
    [switch]$Silent  # Run without pausing at the end
)

$ErrorActionPreference = 'Continue'

# ── Self-elevate to admin if needed ──
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "Requesting administrator privileges..." -ForegroundColor Yellow
    $args = "-ExecutionPolicy Bypass -File `"$PSCommandPath`""
    if ($Silent) { $args += " -Silent" }
    Start-Process powershell -Verb RunAs -ArgumentList $args
    exit
}

# ── Logging ──
$scriptDir = Split-Path -Parent $PSCommandPath
$logFile = Join-Path $scriptDir "bt_recovery_log.txt"
"" | Out-File $logFile -Encoding UTF8

function Log($msg, [string]$Color = "White") {
    $ts = Get-Date -Format "HH:mm:ss"
    $line = "[$ts] $msg"
    Write-Host $line -ForegroundColor $Color
    $line | Out-File $logFile -Append -Encoding UTF8
}

Log "=== Bluetooth Recovery Script ===" "Cyan"
Log "System: $((Get-CimInstance Win32_ComputerSystem).Model)"
Log ""

# ══════════════════════════════════════════════════════
# Step 1: EC Register Fix via OEM WMIWriteECRAM
# ══════════════════════════════════════════════════════
Log "── Step 1: EC Register Fix ──" "Yellow"

$gcuPath = "C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter\GCUService.exe"
$ecFixed = $false

if (Test-Path $gcuPath) {
    try {
        $gcuDir = Split-Path $gcuPath
        
        # Register assembly resolver so GCUService can load its dependencies
        $handler = [System.ResolveEventHandler]{
            param($sender, $args)
            $name = $args.Name.Split(',')[0]
            $searchDirs = @(
                "C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter"
            )
            foreach ($dir in $searchDirs) {
                $dll = Join-Path $dir "$name.dll"
                if (Test-Path $dll) { 
                    return [System.Reflection.Assembly]::LoadFrom($dll) 
                }
            }
            return $null
        }
        [System.AppDomain]::CurrentDomain.add_AssemblyResolve($handler)
        
        $asm = [System.Reflection.Assembly]::LoadFrom($gcuPath)
        $wmiec = $asm.GetType("MyRGBKeyboard.WMIEC")
        
        if ($wmiec) {
            $writeMethod = $wmiec.GetMethod("WMIWriteECRAM", [Type[]]@([UInt64],[UInt64]))
            $readMethod = $wmiec.GetMethod("WMIReadECRAM")
            
            if ($writeMethod) {
                # Read current EC state if possible
                if ($readMethod) {
                    try {
                        $params = @([UInt64]0xD8, $null)
                        $readMethod.Invoke($null, $params)
                        Log "  EC[0xD8] before: $($params[1])"
                        $params = @([UInt64]0xD9, $null)
                        $readMethod.Invoke($null, $params)
                        Log "  EC[0xD9] before: $($params[1])"
                    } catch {
                        Log "  (Could not read EC - continuing with write)" "DarkGray"
                    }
                }
                
                # Write EC registers to enable BT power
                $writeMethod.Invoke($null, @([UInt64]0xD8, [UInt64]0x00))
                $writeMethod.Invoke($null, @([UInt64]0xD9, [UInt64]0x00))
                Log "  EC[0xD8] and EC[0xD9] set to 0x00 (BT power ON)" "Green"
                $ecFixed = $true
            } else {
                Log "  WARNING: WMIWriteECRAM method not found in GCUService" "DarkYellow"
            }
        } else {
            Log "  WARNING: MyRGBKeyboard.WMIEC type not found" "DarkYellow"
        }
        
        [System.AppDomain]::CurrentDomain.remove_AssemblyResolve($handler)
    } catch {
        Log "  EC write error: $($_.Exception.Message)" "DarkYellow"
    }
}

if (-not $ecFixed) {
    Log "  GCUService not available - trying ACPIDriverDll fallback" "DarkYellow"
    $dllPath = "C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter\ACPIDriverDll.dll"
    if (Test-Path $dllPath) {
        try {
            Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public class ACPIRecovery {
    [DllImport("$($dllPath.Replace('\','\\'))", CallingConvention = CallingConvention.Cdecl)]
    public static extern byte ReadEC(byte offset);
    [DllImport("$($dllPath.Replace('\','\\'))", CallingConvention = CallingConvention.Cdecl)]
    public static extern void WriteEC(byte offset, byte value);
}
"@ -ErrorAction SilentlyContinue
            Log "  EC[0xD8] before: 0x$([ACPIRecovery]::ReadEC(0xD8).ToString('X2'))"
            [ACPIRecovery]::WriteEC(0xD8, 0x00)
            [ACPIRecovery]::WriteEC(0xD9, 0x00)
            Log "  EC written via DLL (note: firmware may override this)" "Yellow"
        } catch {
            Log "  DLL fallback failed: $($_.Exception.Message)" "Red"
        }
    } else {
        Log "  No EC write method available. Try: shut down, unplug, hold power 30s" "Red"
    }
}

Start-Sleep -Seconds 1

# ══════════════════════════════════════════════════════
# Step 2: Enable BT USB Composite Device
# ══════════════════════════════════════════════════════
Log ""
Log "── Step 2: Enable BT Device ──" "Yellow"

$btComposite = Get-PnpDevice | Where-Object { $_.InstanceId -like 'USB\VID_13D3&PID_3585*' } | Select-Object -First 1

if ($btComposite) {
    Log "  Found: $($btComposite.FriendlyName) — Status: $($btComposite.Status)"
    if ($btComposite.Status -ne 'OK') {
        try {
            Enable-PnpDevice -InstanceId $btComposite.InstanceId -Confirm:$false -ErrorAction Stop
            Log "  Device enabled" "Green"
        } catch {
            Log "  Enable failed: $($_.Exception.Message)" "Red"
        }
    } else {
        Log "  Already OK — no action needed" "Green"
    }
} else {
    Log "  BT composite device not found in PnP — will try controller reset" "DarkYellow"
}

Start-Sleep -Seconds 1

# ══════════════════════════════════════════════════════
# Step 3: Restart XHC2 USB Controller
# ══════════════════════════════════════════════════════
Log ""
Log "── Step 3: XHC2 Controller Reset ──" "Yellow"

$xhc2 = Get-PnpDevice | Where-Object { $_.InstanceId -like '*VEN_1022&DEV_15B8*' } | Select-Object -First 1

if ($xhc2) {
    # Only reset if BT isn't already working
    $btCheck = Get-PnpDevice | Where-Object { $_.InstanceId -like 'USB\VID_13D3&PID_3585*' -and $_.Status -eq 'OK' } | Select-Object -First 1
    if (-not $btCheck) {
        Log "  Restarting $($xhc2.FriendlyName)..."
        try {
            $null = & pnputil /restart-device "$($xhc2.InstanceId)" 2>&1
            Start-Sleep -Seconds 3
            Log "  Controller restarted" "Green"
        } catch {
            Log "  Restart failed, trying disable/enable..." "DarkYellow"
            Disable-PnpDevice -InstanceId $xhc2.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 2
            Enable-PnpDevice -InstanceId $xhc2.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
            Start-Sleep -Seconds 3
        }
    } else {
        Log "  BT already working — skipping reset" "Green"
    }
} else {
    Log "  XHC2 controller not found (VEN_1022&DEV_15B8)" "Red"
}

# ══════════════════════════════════════════════════════
# Step 4: PnP Hardware Scan
# ══════════════════════════════════════════════════════
Log ""
Log "── Step 4: Scanning for Hardware Changes ──" "Yellow"
$null = & pnputil /scan-devices 2>&1
Start-Sleep -Seconds 3
Log "  Scan complete"

# Re-enable BT if it appeared after reset but is disabled
$btRecheck = Get-PnpDevice | Where-Object { $_.InstanceId -like 'USB\VID_13D3&PID_3585*' } | Select-Object -First 1
if ($btRecheck -and $btRecheck.Status -ne 'OK') {
    Log "  BT appeared but disabled — enabling..."
    Enable-PnpDevice -InstanceId $btRecheck.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
}

# ══════════════════════════════════════════════════════
# Step 5: Verify
# ══════════════════════════════════════════════════════
Log ""
Log "── Step 5: Verification ──" "Yellow"

$hub = Get-PnpDevice | Where-Object { $_.InstanceId -like '*VID_05E3&PID_0608*' -and $_.InstanceId -like '*6&11814C72*' } | Select-Object -First 1
$bt = Get-PnpDevice | Where-Object { $_.InstanceId -like 'USB\VID_13D3&PID_3585*' } | Select-Object -First 1
$adapter = Get-PnpDevice | Where-Object { $_.FriendlyName -like 'MediaTek Bluetooth*' -and $_.Status -eq 'OK' } | Select-Object -First 1
$bthsvc = Get-Service bthserv -ErrorAction SilentlyContinue

Log "  USB Hub:       $(if ($hub -and $hub.Status -eq 'OK') { 'OK' } elseif ($hub) { $hub.Status } else { 'NOT FOUND' })"
Log "  BT Composite:  $(if ($bt -and $bt.Status -eq 'OK') { 'OK' } elseif ($bt) { $bt.Status } else { 'NOT FOUND' })"
Log "  BT Adapter:    $(if ($adapter) { 'OK — ' + $adapter.FriendlyName } else { 'NOT FOUND' })"
Log "  BT Service:    $(if ($bthsvc) { $bthsvc.Status } else { 'NOT FOUND' })"

$success = $adapter -ne $null

Log ""
if ($success) {
    Log "======================================" "Green"
    Log "  BLUETOOTH RECOVERED SUCCESSFULLY!" "Green"
    Log "======================================" "Green"
    Log ""
    Log "If paired devices don't reconnect, go to" "White"
    Log "Settings > Bluetooth and toggle off then on." "White"
} else {
    Log "======================================" "Red"
    Log "  BLUETOOTH STILL NOT WORKING" "Red"
    Log "======================================" "Red"
    Log ""
    Log "Try these steps:" "White"
    Log "  1. Restart your computer and run this script again" "White"
    Log "  2. Full power drain:" "White"
    Log "     - Shut down (not restart)" "White"
    Log "     - Unplug the AC power adapter" "White"
    Log "     - Hold the power button for 30 seconds" "White"
    Log "     - Plug back in and boot up" "White"
    Log "     - Run this script again" "White"
    Log "  3. Check if Fn+F10 or Control Center disabled BT" "White"
    Log "  4. Check Device Manager for any disabled USB devices" "White"
}

Log ""
Log "Log saved to: $logFile" "DarkGray"
Log "=== Done ==="

if (-not $Silent) {
    Write-Host ""
    Write-Host "Press any key to close..." -ForegroundColor Cyan
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
