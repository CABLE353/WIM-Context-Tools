# WIM Context Tools

Lightweight Windows File Explorer context menu extensions for splitting `.wim` images into FAT32-compatible `.swm` files and re-combining multi-part `.swm` sets back into a single `.wim`.

Built entirely with native Windows Batch (`.bat`) scripts and `dism.exe`—no `.ps1` script files required, making it compatible with managed environments where PowerShell script execution policies are restricted.

## Features
- **Zero-Config Deployment:** Self-elevating `Install.bat` and `Uninstall.bat` deploy scripts to `%ProgramFiles%\WIMContextTools` and register `HKCR\SystemFileAssociations` entries without overriding third-party archive tools.
- **Multi-Index Preservation:** Automatically inspects the `.swm` set via `dism /Get-WimInfo` and exports every image index (all Windows editions), not just Index 1.
- **Multi-Select Safe:** Combines `MultiSelectModel=Single` with an atomic directory lock so highlighting multiple `.swm` parts in Explorer never triggers duplicate UAC prompts.

## Installation
1. Clone or download this repository.
2. Double-click **`Install.bat`** and accept the UAC prompt.
3. Right-click any `.wim` file and choose **Split WIM (Admin)**, or right-click any `.swm` part and choose **Combine SWM to WIM (Admin)**.

## Uninstallation
Double-click **`Uninstall.bat`** to cleanly remove all registry entries and program files.
