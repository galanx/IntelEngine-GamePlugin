#Requires -Version 5.1
<#
.SYNOPSIS
Make a copy of the IntelEngine installer with component advice for one profile. What is missing starts checked, what is there starts unchecked.
.DESCRIPTION
Reads file version resources without loading the plugins. Input files are never
edited. Supply -Profile for a standard Mod Organizer 2 profile, or point -Data
at the effective game Data directory (including deployed Vortex mods).
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Archive,
    [Parameter(Mandatory)][string]$Data,
    [string]$Profile, [string]$Mods, [string]$Overwrite,
    [string]$OutputZip,
    [switch]$CheckOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3
Add-Type -AssemblyName System.IO.Compression.FileSystem
Add-Type -AssemblyName System.IO.Compression

function Get-CheckedDirectory([string]$Path) {
    $dir = Get-Item -LiteralPath $Path
    if (!$dir.PSIsContainer -or $dir.PSProvider.Name -ne 'FileSystem') { throw "Expected a folder at $Path" }
    return $dir.FullName
}
function Read-InstallerText($Zip, [string]$Name) {
    $entry = $Zip.GetEntry($Name)
    if (!$entry -or $entry.Length -gt 1048576) { throw "Missing or invalid $Name in installer" }
    $reader = [IO.StreamReader]::new($entry.Open())
    try { return $reader.ReadToEnd() } finally { $reader.Dispose() }
}

$inputFile = (Get-Item -LiteralPath $Archive).FullName
$game = Get-CheckedDirectory $Data
if (![IO.File]::Exists([IO.Path]::Combine($game,'Skyrim.esm'))) { throw 'Select the Skyrim Data folder containing Skyrim.esm.' }
if (!$Profile -and ($Mods -or $Overwrite)) { throw 'Specify -Profile to check active Mod Organizer mods.' }

# Standard MO2 priority is Overwrite, then active mods from the top of
# modlist.txt downwards, then unmanaged files in Data. Skip disabled entries.
$roots = [Collections.Generic.List[string]]::new()
if ($Profile) {
    $profileRoot = Get-CheckedDirectory $Profile
    $base = [IO.DirectoryInfo]::new($profileRoot).Parent.Parent.FullName
    if (!$Mods) { $Mods = [IO.Path]::Combine($base,'mods') }
    if (!$Overwrite) { $Overwrite = [IO.Path]::Combine($base,'overwrite') }
    $modsRoot = Get-CheckedDirectory $Mods
    $roots.Add((Get-CheckedDirectory $Overwrite))
    $names = [IO.File]::ReadAllLines([IO.Path]::Combine($profileRoot,'modlist.txt'))
    foreach ($line in $names) {
        if (!$line.StartsWith('+')) { continue }
        $name = $line.Substring(1)
        if ($name.EndsWith('_separator')) { continue }
        if (!$name -or $name -in @('.','..') -or [IO.Path]::GetFileName($name) -ne $name -or $name.Contains(':')) { throw 'Invalid mod folder name in profile.' }
        $folder = [IO.Path]::Combine($modsRoot,$name)
        if (![IO.Directory]::Exists($folder)) { throw "Cannot find enabled mod $name. Check -Mods." }
        $roots.Add($folder)
    }
}
$roots.Add($game)
function Find-ActivePlugin([string]$Name) {
    foreach ($root in $roots) {
        $dll = [IO.Path]::Combine($root, 'SKSE', 'Plugins', "$Name.dll")
        if ([IO.File]::Exists($dll)) { return $dll }
    }
}
$sees = [bool](Find-ActivePlugin 'SkyrimNet')   # Where not even SkyrimNet is found this may be the wrong folder: nothing is called missing for sure.
if (!$sees) {
    Write-Warning 'SkyrimNet.dll was not visible. Confirm this is your active deployment. For MO2 use -Profile, or run against its virtual Data folder.'
}
$zip = [IO.Compression.ZipFile]::OpenRead($inputFile)
try {
    $xml = [Xml.XmlDocument]::new()
    $xml.XmlResolver = $null
    $xml.PreserveWhitespace = $true
    $text = Read-InstallerText $zip 'fomod/ModuleConfig.xml'
    if ($text -match '<!DOCTYPE') { throw 'Unexpected document type in installer' }
    $xml.LoadXml($text)
    if ($xml.config.moduleName -notlike 'IntelEngine v*') { throw 'Expected an IntelEngine installer.' }
    foreach ($component in 'Magelight','Phantasm') {
        $bundle = if ($component -eq 'Magelight') { 'MagelightRuntime' } else { 'fomod/PhantasmRuntime' }
        $sub = "$bundle/SKSE/Plugins"
        if (!$zip.GetEntry("$sub/$component.dll")) { throw "Missing bundled $component.dll" }
        $versionLine = Read-InstallerText $zip "$sub/$component/VERSION.txt"
        if ($versionLine -notmatch "^$component(?: UI)?\s+([0-9]+\.[0-9]+\.[0-9]+)\b") { throw "Cannot identify bundled $component" }
        $version = $Matches[1]
        $hostPath = Find-ActivePlugin $component
        $found = 'missing'
        if ($hostPath) {
            if ($Profile -and [IO.File]::Exists([IO.Path]::Combine([IO.Directory]::GetParent($hostPath).Parent.Parent.FullName, 'IntelEngine.esp'))) {
                throw "The old IntelEngine supplies $component. Disable it before preparing a replacement."
            }
            $found = 'unknown version'
            try {
                $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($hostPath)
                if ($info.FileMajorPart -gt 0 -or $info.FileMinorPart -gt 0 -or $info.FileBuildPart -gt 0) {
                    $installed = [Version]::new($info.FileMajorPart,$info.FileMinorPart,$info.FileBuildPart,$info.FilePrivatePart)
                    $found = $installed.ToString()

                }
            } catch {
                Write-Warning "Cannot read $component version. Leaving the existing copy selected for use."
            }
        }
        $decision = if (!$hostPath -and $sees) { 'Recommended' } else { 'Optional' }
        $caption = if (!$hostPath) { 'Missing - check if needed' }
                   elseif ($found -eq 'unknown version') { 'Installed - verify separately' }
                   elseif ($installed -lt [Version]::Parse("$version.0")) { 'Older - update separately' }
                   else { 'Installed - leave unchecked' }
        $label = if ($component -eq 'Magelight') { 'Magelight UI' } else { 'Phantasm' }
        $nodes = $xml.SelectNodes("//plugin[files/folder/@source='$($bundle.Replace('/','\'))']")
        if ($nodes.Count -ne 1) { throw "Expected one installer choice for $component" }
        $node = $nodes.Item(0)
        $descriptor = $node.SelectSingleNode('typeDescriptor')
        $descriptor.RemoveAll()
        $type = $xml.CreateElement('type')
        $type.SetAttribute('name',$decision)
        [void]$descriptor.AppendChild($type)
        $node.SetAttribute('name',"$label $version ($caption)")
        $desc = $node.SelectSingleNode('description')
        $desc.InnerText = "Profile check found $found. $caption.$(if ($decision -eq 'Recommended') { ' This box starts checked.' } else { ' This box starts unchecked.' })" + [Environment]::NewLine + [Environment]::NewLine + $desc.InnerText
        Write-Output ("{0} | Installed {1} | Bundled {2} | {3}" -f $component,$found,$version,$caption)
    }
} finally { $zip.Dispose() }
if ($CheckOnly) { return }
if (!$OutputZip) { $OutputZip = [IO.Path]::ChangeExtension($inputFile,'profile.zip') }
$dest = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputZip)
if ([IO.Path]::GetExtension($dest) -ne '.zip' -or [IO.File]::Exists($dest)) { throw 'Use a new ZIP filename for -OutputZip.' }
$tmp = [IO.Path]::Combine([IO.Path]::GetDirectoryName($dest),[IO.Path]::GetRandomFileName())
[IO.File]::Copy($inputFile,$tmp,$false)
try {
    $copy = [IO.Compression.ZipFile]::Open($tmp,[IO.Compression.ZipArchiveMode]::Update)
    try {
        $copy.GetEntry('fomod/ModuleConfig.xml').Delete()
        $stream = $copy.CreateEntry('fomod/ModuleConfig.xml').Open()
        try { $xml.Save($stream) } finally { $stream.Dispose() }
    } finally { $copy.Dispose() }
    [IO.File]::Move($tmp,$dest)
} finally {
    if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) }
}
Write-Output "Install the prepared copy in this profile: $dest"