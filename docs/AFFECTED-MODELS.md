# Affected Laptop Models — Bluetooth Disappearing Issue

This fix targets **Tongfang/Clevo-based laptops** using **OEM Control Center 3** with a **MediaTek MT7922** (or similar) WiFi/Bluetooth combo card. Because Tongfang and Clevo manufacture the base chassis and firmware, the same bug affects dozens of brands worldwide.

---

## How to Tell If You're Affected

1. Check if you have **Control Center** or **GCUService.exe** installed:
   ```
   C:\Program Files\OEM\Control Center\AiStoneService\MyControlCenter\GCUService.exe
   ```
2. Check your WiFi/BT card — look for `MediaTek` in Device Manager → Network Adapters
3. Check USB devices — the Bluetooth adapter should be `USB\VID_13D3&PID_3585`

If all three match, this fix should work for you.

---

## Confirmed Affected

| Brand | Model | BT Chip | Confirmed By |
|-------|-------|---------|--------------|
| **Infinity** | Y16 (FRR9R8BW-999-X3D) | MT7922 (VID_13D3&PID_3585) | Original reporter |

---

## Likely Affected (Same Chassis/Firmware)

These brands are known Tongfang/Clevo OEM partners that ship with Control Center 3. If your specific model uses a MediaTek combo WiFi/BT card, this fix very likely applies.

### Infinity (Australia)
- **Infinity Y16** — 16" gaming laptop ✅ Confirmed
- **Infinity W17** — 17.3" gaming laptop
- **Infinity X17** — 17.3" premium gaming laptop
- Website: [infinitygaming.com.au](https://www.infinitygaming.com.au)

### Eluktronics (USA)
- Various gaming laptop models using Tongfang chassis
- Known to use Control Center 3 / GCUService
- Website: [eluktronics.com](https://www.eluktronics.com)

### XMG (Europe)
- **XMG NEO** series
- **XMG PRO** series
- **XMG FOCUS** series
- Uses Tongfang and Clevo chassis
- Website: [bestware.com](https://bestware.com)

### Schenker (Germany)
- **Schenker XMG** series (same as XMG above)
- **Schenker KEY** series
- Website: [bestware.com](https://bestware.com)

### PCSPECIALIST (UK)
- Various custom-configured laptops using Tongfang/Clevo chassis
- May ship with Control Center under "PCSPECIALIST" branding
- Website: [pcspecialist.co.uk](https://www.pcspecialist.co.uk)

### Metabox (Australia)
- **Metabox Alpha** series
- **Metabox Prime** series
- Uses Clevo chassis
- Website: [metabox.com.au](https://www.metabox.com.au)

### Maingear (USA)
- **Maingear Vector** series
- **Maingear Vector Pro** series
- Website: [maingear.com](https://www.maingear.com)

### Aftershock (Singapore)
- **Aftershock Terra** series
- Various gaming laptops
- Website: [aftershockpc.com](https://www.aftershockpc.com)

### Illegear (Malaysia)
- Various gaming laptop models
- Website: [illegear.com](https://www.illegear.com)

### Tuxedo Computers (Germany)
- Primarily Linux laptops, but same Tongfang/Clevo hardware
- EC firmware is identical regardless of OS
- Website: [tuxedocomputers.com](https://www.tuxedocomputers.com)

### Mechrevo (China)
- Various gaming laptops for Chinese market
- Uses Tongfang chassis
- Website: [mechrevo.com](https://www.mechrevo.com)

### Hasee / 神舟 (China)
- Large OEM using Tongfang/Clevo chassis
- Sold primarily in China
- Website: [hasee.com](https://www.hasee.com)

---

## Not Affected

This fix is **not** for:
- **Dell, HP, Lenovo, ASUS, Acer, MSI** — these use their own chassis, firmware, and software. They don't use Tongfang's EC or Control Center 3.
- Laptops using **Intel AX200/AX210/AX211** WiFi/BT — different USB VID/PID
- Laptops using **Realtek** Bluetooth — different issue, different fix
- Laptops that **never had Control Center / GCUService** installed

---

## How to Check Your Chassis Manufacturer

Even if your laptop says "Infinity" or "Eluktronics" on the outside, you can check the actual chassis:

```powershell
Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer, Product
Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model
```

Common Tongfang identifiers: `TONG FANG`, `Tongfang`, or a model code like `FRR*`, `GK*`, `PF*`
Common Clevo identifiers: `Notebook`, `CLEVO`, or model codes like `NH*`, `NP*`, `P9*`

---

## Report Your Model

If this fix worked on your laptop, please [open an issue](https://github.com/dan99git/infinity-y16-bluetooth-fix/issues) or submit a PR to add your model to the confirmed list above. Include:
- Brand and model name
- Output of the chassis check commands above
- MediaTek chip model (from Device Manager → Network Adapters)
- Bluetooth USB VID/PID

---

## Keywords

Infinity Y16 Bluetooth fix, Eluktronics Bluetooth disappeared, XMG NEO Bluetooth not working, XMG PRO Bluetooth missing, Schenker laptop Bluetooth fix, PCSPECIALIST Bluetooth gone, Metabox Bluetooth disappeared, Maingear Vector Bluetooth fix, Aftershock laptop Bluetooth missing, Illegear Bluetooth not working, Tuxedo laptop Bluetooth disappeared, Mechrevo Bluetooth fix, Hasee Bluetooth gone, Tongfang laptop Bluetooth, Clevo laptop Bluetooth fix, MediaTek MT7922 Bluetooth disappeared, Control Center 3 Bluetooth bug, GCUService Bluetooth toggle broken
