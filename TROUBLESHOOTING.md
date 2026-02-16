# Troubleshooting: Bluetooth Disappeared on Infinity Y16 / Tongfang / Clevo Laptop

> This guide covers every common scenario for fixing Bluetooth that has disappeared, stopped working, or won't turn on for Tongfang/Clevo-based laptops with MediaTek MT7922 WiFi/Bluetooth.

---

## Quick Checklist

Before diving into detailed steps, try these in order:

1. **Run the fix script** → [Fix_Bluetooth.bat](Fix_Bluetooth.bat) (double-click, accept admin prompt)
2. **If that didn't work** → Shut down → Unplug AC → Hold power button 30 seconds → Boot → Run script again
3. **If still broken** → Continue reading below

---

## Symptom: Bluetooth Adapter Completely Gone from Device Manager

**What you see:** No Bluetooth section at all in Device Manager. No MediaTek Bluetooth Adapter. Settings → Bluetooth & Devices says "Bluetooth is turned off" with no toggle.

**Cause:** The Embedded Controller (EC) has powered off the internal USB port that hosts the Bluetooth chip. The device is physically disconnected at the hardware level.

**Fix:**
1. Run `Fix_Bluetooth.bat` — this writes EC registers to restore power
2. If the script says "GCUService not available", do a full power drain:
   - Shut down completely (not restart)
   - Unplug the AC adapter
   - Hold the power button for 30 seconds
   - Plug back in and boot
3. Run the script again after booting

---

## Symptom: Bluetooth Shows "Error" or "Disabled" in Device Manager

**What you see:** Device Manager shows `USB\VID_13D3&PID_3585` with a yellow triangle or down arrow. Status says "This device is disabled" (Code 22).

**Cause:** Windows PnP has the device in a `CM_PROB_DISABLED` state. The hardware is powered on but the software has disabled it.

**Fix:**
1. Run `Fix_Bluetooth.bat` — it re-enables the device automatically
2. Or manually: Device Manager → Right-click the disabled device → Enable device

---

## Symptom: Bluetooth Disappeared After Pressing Fn+F10

**What you see:** You pressed the wireless toggle hotkey (Fn+F10) and Bluetooth vanished. WiFi may or may not be affected.

**Cause:** Fn+F10 triggers OEM Control Center to toggle both WiFi and Bluetooth. The Bluetooth "off" path writes EC registers to cut USB power, but the "on" path sometimes fails to restore it.

**Fix:**
1. Don't press Fn+F10 again — it may make things worse (the EC register increments instead of toggling)
2. Run `Fix_Bluetooth.bat`
3. If needed, do the full power drain procedure

**Prevention:** Avoid using Fn+F10. If you need to toggle WiFi, use Windows Settings → Network & Internet → Airplane mode instead.

---

## Symptom: Bluetooth Disappeared After Sleep/Hibernate

**What you see:** Laptop went to sleep or hibernated, and after waking up Bluetooth is gone.

**Cause:** During sleep, the EC may power-gate the USB port and fail to restore it on wake. Combined with Windows PnP not re-enumerating the device properly.

**Fix:**
1. Run `Fix_Bluetooth.bat`
2. If that doesn't work, restart the laptop and run the script again

**Prevention:**
- Disable Fast Startup: `powercfg /h off` in an admin command prompt
- Consider disabling hibernate: `powercfg -hibernate off`
- Check BIOS for USB power management settings

---

## Symptom: Bluetooth Disappeared After Windows Update

**What you see:** Windows Update installed and after reboot Bluetooth is gone.

**Cause:** Windows Update may have reset device states or triggered a PnP re-enumeration that conflicted with Control Center's EC state.

**Fix:**
1. Run `Fix_Bluetooth.bat`
2. If needed, do the full power drain procedure
3. After recovery, check that Control Center is updated too

---

## Symptom: Fix Script Says "BLUETOOTH STILL NOT WORKING"

**What you see:** You ran the script but it reports failure.

**Steps to try in order:**

### Step 1: Full Power Drain
1. Shut down completely
2. Unplug the AC power adapter
3. Hold the power button for 30 seconds
4. Plug back in
5. Boot and run the script again

### Step 2: Check Control Center Service
```powershell
# Run in PowerShell as Admin
Get-Service | Where-Object { $_.DisplayName -like '*Control*' -or $_.Name -like '*GCU*' }
Get-Process GCUService, GCUBridge -ErrorAction SilentlyContinue
```
If GCUService isn't running, the EC write path won't work. Try restarting it:
```powershell
$gcuPath = "C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter\GCUService.exe"
if (Test-Path $gcuPath) { Start-Process $gcuPath }
```

### Step 3: Check If USB Controller Needs Restart
```powershell
# Look for USB controllers
Get-PnpDevice | Where-Object { $_.Class -eq 'USB' -and $_.FriendlyName -like '*Host Controller*' } | Format-Table Status, FriendlyName, InstanceId -AutoSize
```
If the XHC2 controller shows a problem, restart the computer.

### Step 4: BIOS Reset
1. Shut down
2. Enter BIOS (press Del or F2 during boot)
3. Load Optimized Defaults
4. Save and exit
5. Run the fix script after booting

---

## Symptom: WiFi Works But Bluetooth Doesn't

This is the **classic symptom** of this bug. The MediaTek MT7922 is a combo card, but WiFi uses PCIe and Bluetooth uses USB. The EC power gate only affects the USB side.

**Fix:** Follow the standard fix — run `Fix_Bluetooth.bat` or do a full power drain.

---

## Symptom: Bluetooth Works But Paired Devices Don't Reconnect

**What you see:** Bluetooth is back in Device Manager and shows as working, but your mouse/keyboard/headphones don't connect.

**Fix:**
1. Go to Settings → Bluetooth & Devices
2. Toggle Bluetooth off, wait 5 seconds, toggle back on
3. Paired devices should reconnect automatically
4. If not, remove the device and re-pair it

---

## Advanced: Check EC Register State

If you have Control Center installed, you can check the EC registers directly:

```powershell
# Read EC Bluetooth power registers
$gcuPath = "C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter\GCUService.exe"
if (Test-Path $gcuPath) {
    $handler = [System.ResolveEventHandler]{
        param($sender, $args)
        $name = $args.Name.Split(',')[0]
        $dll = Join-Path (Split-Path $gcuPath) "$name.dll"
        if (Test-Path $dll) { return [System.Reflection.Assembly]::LoadFrom($dll) }
        return $null
    }
    [System.AppDomain]::CurrentDomain.add_AssemblyResolve($handler)
    $asm = [System.Reflection.Assembly]::LoadFrom($gcuPath)
    $wmiec = $asm.GetType("MyRGBKeyboard.WMIEC")
    $readMethod = $wmiec.GetMethod("WMIReadECRAM")
    
    foreach ($offset in @(0xD8, 0xD9)) {
        $params = @([UInt64]$offset, $null)
        $readMethod.Invoke($null, $params)
        Write-Host "EC[0x$($offset.ToString('X2'))] = 0x$($params[1].ToString('X2'))"
    }
    [System.AppDomain]::CurrentDomain.remove_AssemblyResolve($handler)
}
```

- `EC[0xD8] = 0x00` and `EC[0xD9] = 0x00` → BT power is ON (good)
- Any nonzero value → BT power is OFF (this is the problem)

---

## Still Stuck?

[Open an issue on GitHub](https://github.com/dan99git/infinity-y16-bluetooth-fix/issues) with:
1. Your laptop model and brand
2. Output of the fix script (check `bt_recovery_log.txt` in the script folder)
3. Whether WiFi is working
4. What triggered the issue (Fn+F10, sleep, update, etc.)

---

## Keywords

Infinity Y16 Bluetooth troubleshooting, Tongfang Bluetooth fix not working, Clevo Bluetooth disappeared fix, MediaTek MT7922 Bluetooth recovery, Bluetooth adapter missing Device Manager, Bluetooth turned off no toggle, Fn+F10 Bluetooth broken, laptop Bluetooth vanished after sleep, Control Center 3 Bluetooth bug fix, XMG Bluetooth disappeared, Eluktronics Bluetooth not working, Schenker Bluetooth missing, USB VID_13D3 PID_3585 gone, EC register Bluetooth power gate
