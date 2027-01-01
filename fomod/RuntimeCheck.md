# Choose the bundled UI components

A box starts checked only where your mod manager reports the component as missing, and unchecked wherever it cannot tell. Leave each component your modlist already supplies unchecked, even if you plan to update it. Update standalone mods separately. If Magelight UI is missing, select it for the dashboard and choices. If Phantasm is missing, select it only if you want 3D previews. When replacing IntelEngine, select any needed component that only the outgoing installation provided.

To see which version you have, right-click `Magelight.dll` or `Phantasm.dll` in `SKSE/Plugins` and open **Properties → Details**.

## Optional Windows version check

A script can compare all versions for you. It isn't part of the download, because virus scanners are wary of archives with a script in them. Get [Prepare-IntelEngine.ps1](https://github.com/galanx/IntelEngine-GamePlugin/blob/main/tools/Prepare-IntelEngine.ps1) from the project page and put it beside the downloaded ZIP. Disable the previous IntelEngine first so the check sees which components will remain after replacement. Keep your other mods enabled. In Vortex, deploy after disabling the old IntelEngine so the check sees the remaining files. Use a trusted, unmodified IntelEngine download.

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

Install the new `.profile.zip` in the profile you checked. The labels show which components were found and whether a standalone update is available. In the checked copy a missing component starts checked and an installed one unchecked. Verify unreadable versions manually. Preserve custom Phantasm.ini settings.

The script reads version metadata without loading DLLs. It adds version advice to the component labels in a separate installer copy. It never edits the original, deployed mods, settings or saves. Use `-CheckOnly` to print recommendations without writing a ZIP, or `-OutputZip` with an unused filename. Prepare a new copy after changing profiles or updating either standalone component. If scripts are unavailable, use the regular installer and choose manually.
