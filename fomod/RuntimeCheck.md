# Choose the bundled UI components

The normal installer works without a script. Select Magelight UI for the dashboard and choices if you do not have it. Choose Phantasm if you want 3D previews. Keep any equal or newer standalone copy. The checkboxes may both be empty in a manager that cannot inspect installed DLLs.

## Optional Windows version check

For a version check, extract only `fomod/Prepare-IntelEngine.ps1` beside the downloaded ZIP. Disable the previous IntelEngine first so the check sees which components will remain after replacement. Keep your other mods enabled. In Vortex, deploy after disabling the old IntelEngine so the check sees the remaining files. Use a trusted, unmodified IntelEngine download.

Run the following in PowerShell from that folder, replacing the example paths and ZIP name.

**Mod Organizer 2** with a standard profile layout

```powershell
.\Prepare-IntelEngine.ps1 -Archive .\IntelEngine.zip -Data 'D:\Skyrim\Data' -Profile 'D:\MO2\profiles\Adventurer'
```

For custom locations also specify `-Mods 'D:\Mods'` and `-Overwrite 'D:\Overwrite'`. The check reads active folders in profile order, including Overwrite. If a profile uses custom mappings, use the effective Data view instead.

**Vortex** after deploying the other mods, or an effective Data folder visible in a virtual file system

```powershell
.\Prepare-IntelEngine.ps1 -Archive .\IntelEngine.zip -Data 'D:\Skyrim\Data'
```

Install the new `.profile.zip` in the profile you checked. Both choices stay editable. The check selects each missing or older runtime and leaves an equal, newer or unreadable one off. If an installed version cannot be read, verify it before you continue. Keep your Phantasm.ini settings and resolve any mod conflicts so the intended DLL and matching files win together.

The script reads version metadata without loading DLLs. It changes the component defaults and labels in a separate installer copy. It never edits the original, deployed mods, settings or saves. Use `-CheckOnly` to print recommendations without writing a ZIP, or `-OutputZip` with an unused filename. Prepare a new copy after changing profiles or updating either standalone component. If scripts are unavailable, use the regular installer and choose manually.
