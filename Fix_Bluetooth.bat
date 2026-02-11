@echo off
:: ============================================================
:: Fix_Bluetooth.bat
:: Double-click this file to recover Bluetooth
:: It will request Administrator privileges automatically
:: ============================================================
:: 
:: For: Infinity Y16 / Tongfang / Clevo laptops with MediaTek MT7922
:: GitHub: https://github.com/YOUR_USERNAME/infinity-y16-bluetooth-fix
::

powershell -ExecutionPolicy Bypass -File "%~dp0BT_Recovery.ps1"
