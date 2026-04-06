# DriverBuddy

DriverBuddy is a local Windows utility that inventories installed drivers on your PC and checks Windows Update for driver updates that match your hardware.

It is designed to:

- run entirely on your PC with no custom backend or web server
- open with a `This PC` view that shows the detected machine type and key specs
- show available driver updates before installing anything
- offer `Official Sources` buttons that prefer exact-model OEM/vendor updaters already installed on the PC
- try official vendor-tool downloads from the vendor site when DriverBuddy knows a safe direct path
- offer an `Auto Fix Problems` button that restarts affected devices, rescans hardware, and tries Windows-matched driver repairs first
- ask for confirmation before installation
- never restart the PC unless you explicitly approve it
- keep the interface simple and easy to review

## Files

- `DriverBuddy.bat` launches the app
- `DriverBuddy.ps1` contains the GUI and driver logic

## How it chooses drivers

DriverBuddy relies on the built-in Windows Update driver matching system. That means it only offers signed drivers that Windows considers compatible with the hardware currently installed in the PC.

For OEM/vendor repair, DriverBuddy also tries to use the vendor's own official path for the detected hardware:

- HP systems use HP's official support/update path and can use HP Image Assistant on supported business PCs
- Dell systems prefer Dell Command | Update / SupportAssist
- Lenovo systems prefer Lenovo System Update / Vantage
- Intel, AMD, NVIDIA, and Meta devices prefer their official vendor apps when detected

## Notes

- The main window now opens even without admin rights.
- Administrator rights are only required when you want to install drivers.
- `Official Sources` now prefers local OEM/vendor updater apps, then tries official vendor downloads when supported, and only falls back to the official support page if needed.
- Some vendor-only drivers will not appear if they are not published through Windows Update.
- Some OEM/vendor tools still open their own installer or updater UI because not every vendor documents a safe unattended install path for every consumer PC line.
- If a reboot is needed, the app will ask first.
