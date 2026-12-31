#requires -Version 5.1
param([string]$GamePath, [string]$SteamPath, [switch]$Detect)

$ErrorActionPreference = 'Stop'
$names = @('VHOLUMEPhotoCamera')
$exeName = 'VHOLUME-Win64-Shipping.exe'
$modZip = Join-Path $PSScriptRoot 'VHOLUME-Photo-Camera.zip'
$loaderZip = Join-Path $PSScriptRoot 'UE4SS_v4.0.0-83-gbe802251-PhotoCamera.zip'
$modHash = 'EB6864DD3E4D8AFDB3303096EFB838E808F32C338E85F712C172D957AAC3F5ED'
$loaderHash = '4A4D69F6F9E3C1C2329AA631C7DA0DF01A26EEA7039ABA54E1ACB7A3AB0C927E'
$loaderDllHash = '153FEF0C67B27CAE93B82C89A5B70429F7BCDAB6F30D49E5E0E6D1B763140543'

function Move-ModDirectory([string]$source, [string]$destination) {
    # A scanner can briefly hold a freshly copied directory open.
    for ($attempt = 0; ; $attempt++) {
        try {
            [IO.Directory]::Move($source, $destination)
            return
        } catch {
            $cause = $_.Exception.GetBaseException()
            if ($attempt -ge 5 -or ($cause.HResult -band 65535) -notin 5, 32, 33) { throw }
            Start-Sleep -Milliseconds 150
        }
    }
}

function Find-GameBin([string]$path) {
    if ([string]::IsNullOrWhiteSpace($path)) { return }
    $path = $path.Trim().Trim('"')
    if (!(Test-Path -LiteralPath $path -PathType Container)) { return }
    foreach ($bin in $path, (Join-Path $path 'VHOLUME\Binaries\Win64')) {
        $exe = Get-Item -LiteralPath (Join-Path $bin $exeName) -ErrorAction SilentlyContinue
        if ($exe -and !$exe.PSIsContainer) { return $exe.DirectoryName }
    }
}

function Find-SteamGames {
    if ($SteamPath) { $steamRoots = @($SteamPath) }
    else {
        $userSteam = Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue
        $machineSteam = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction SilentlyContinue
        $steamRoots = @($userSteam.SteamPath, $machineSteam.InstallPath)
        if (${env:ProgramFiles(x86)}) { $steamRoots += Join-Path ${env:ProgramFiles(x86)} 'Steam' }
    }
    $libraries = @($steamRoots | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) })
    foreach ($root in $steamRoots) {
        if (!$root -or !(Test-Path -LiteralPath $root -PathType Container)) { continue }
        $vdf = Join-Path $root 'steamapps\libraryfolders.vdf'
        if (Test-Path -LiteralPath $vdf -PathType Leaf) {
            foreach ($match in [regex]::Matches((Get-Content -LiteralPath $vdf -Raw), '"path"\s*"([^"]+)"')) {
                $libraries += $match.Groups[1].Value.Replace('\\','\')
            }
        }
    }
    foreach ($library in ($libraries | Sort-Object -Unique)) {
        if (!(Test-Path -LiteralPath $library -PathType Container)) { continue }
        $manifest = Join-Path $library 'steamapps\appmanifest_4131730.acf'
        if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        if ((Get-Content -LiteralPath $manifest -Raw) -match '"installdir"\s*"([^"]+)"') {
            $folder = $Matches[1]
            if ($folder -notmatch '[\\/:]' -and $folder -notin '.', '..') {
                Find-GameBin (Join-Path $library "steamapps\common\$folder")
            }
        }
    }
}

function Assert-GameClosed {
    if (Get-Process -Name 'VHOLUME', 'VHOLUME-Win64-Shipping' -ErrorAction SilentlyContinue) {
        throw 'Close VHOLUME, then run the installer again.'
    }
}

function Assert-Archive([string]$path, [string]$expected) {
    if (!(Test-Path -LiteralPath $path -PathType Leaf) -or (Get-FileHash -LiteralPath $path).Hash -ne $expected) {
        throw "Missing or damaged package: $([IO.Path]::GetFileName($path)). Download a fresh copy of the installer."
    }
}

function Remove-StagingDirectory([string]$parent, [string]$name) {
    $expected = [IO.Path]::GetFullPath((Join-Path $parent $name))
    $directory = Get-Item -LiteralPath $expected -Force -ErrorAction SilentlyContinue
    if (!$directory) { return }
    if ($directory.FullName -ne $expected -or !$directory.PSIsContainer -or
            ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            (Get-ChildItem -LiteralPath $expected -Recurse -Force -Attributes ReparsePoint)) {
        Write-Warning "Left staging directory in place: $expected"
        return
    }
    Remove-Item -LiteralPath $expected -Recurse -Force
}

if ($Detect) {
    $found = @(Find-SteamGames | Sort-Object -Unique)
    if ($found.Count -eq 1) { [IO.Path]::GetFullPath((Join-Path $found[0] '..\..\..')) }
    return
}
if (!$GamePath) {
    $gameBins = @(Find-SteamGames | Sort-Object -Unique)
    if ($gameBins.Count -eq 1) { $GamePath = $gameBins[0] }
    else {
        if ($gameBins) { Write-Host ($gameBins -join [Environment]::NewLine) }
        $GamePath = Read-Host 'Enter the VHOLUME installation folder from Steam'
    }
}
$bin = Find-GameBin $GamePath
if (!$bin) { throw "Could not find $exeName. In Steam, open VHOLUME > Manage > Browse local files to find the folder." }
Assert-GameClosed
$pak = Join-Path $bin '..\..\Content\Paks\VHOLUME-Windows.pak'
if (!(Test-Path -LiteralPath $pak -PathType Leaf)) { throw 'Select the Steam VHOLUME game folder.' }
$stream = [IO.File]::OpenRead($pak)
try {
    $stream.Seek(-180, [IO.SeekOrigin]::End) | Out-Null
    $digest = [byte[]]::new(20)
    if ($stream.Read($digest,0,20) -ne 20 -or [BitConverter]::ToString($digest).Replace('-','') -ne '6A62B444398EF99CD53AACD7661E78921E4268CB') {
        throw 'This installer requires VHOLUME Steam build 27627128.'
    }
} finally { $stream.Dispose() }

function Install-VHOLUMEMods([string]$bin) {
    $loader = Join-Path $bin 'ue4ss'
    $mods = Join-Path $loader 'Mods'
    $patch = [IO.Path]::GetFullPath((Join-Path $bin '..\..\Content\Paks\VHOLUME_Viewmodel_P.pak'))
    $proxy = Join-Path $bin 'dwmapi.dll'
    $core = Join-Path $loader 'UE4SS.dll'
    foreach ($path in @($loader, $mods) + @($names | ForEach-Object { Join-Path $mods $_ })) {
        $item = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if ($item -and (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw "Use the manual installation steps for this custom mod path: $path"
        }
    }
    $existingLoader = (Test-Path -LiteralPath $proxy -PathType Leaf) -and (Test-Path -LiteralPath $core -PathType Leaf)
    if (!$existingLoader -and ((Test-Path -LiteralPath $proxy) -or (Test-Path -LiteralPath $core) -or
            (Test-Path -LiteralPath (Join-Path $bin 'UE4SS.dll')) -or (Test-Path -LiteralPath (Join-Path $bin 'xinput1_3.dll')))) {
        throw "Found a partial or custom UE4SS installation in $bin. Use the manual install steps for this setup."
    }
    Write-Host "Installing Photo Camera 1.1.4-local.1 in $bin"
    $ini = Join-Path $loader 'UE4SS-settings.ini'
    $legacy = $false
    $files = @($proxy,$core,$ini)
    $files += $patch
    foreach ($path in $files) {
        $file = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if ($file -and ($file.PSIsContainer -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw "Custom loader path. See GUIDE.md before upgrading."
        }
    }
    if ($existingLoader) {
        $dllId = (Get-FileHash -LiteralPath $core).Hash
        $proxyId = (Get-FileHash -LiteralPath $proxy).Hash
        $legacy = ($dllId -eq '2ad348bf2025bd26b2aa63b478d9813afbd4e656c9bcfb3fdf6752c4d285f298' -and
            $proxyId -eq '8afd615b5c33c34bb2822af01dfe862097a8a82e1a1bd7888268e6467f4e1627' -and
            ((Test-Path -LiteralPath (Join-Path $mods 'VHOLUMEPhotoCamera\Scripts\main.lua') -PathType Leaf) -or
             (Test-Path -LiteralPath (Join-Path $mods 'VHOLUMEViewmodel\Scripts\main.lua') -PathType Leaf)) -and
            (Test-Path -LiteralPath $ini -PathType Leaf) -and
            (Get-FileHash -LiteralPath $ini).Hash -eq '4e9bbdb5f50a6dcaffe4046edb2d78669255c7adc079af98e8d3e364c3593e74')
        if (!$legacy -and ($dllId -ne $loaderDllHash -or $proxyId -ne 'f4477a8f19bb6e9ab1f571a1c430344ac7b81d2f9ad9a975b3135cbcd3dba083')) {
            throw 'Unrecognized UE4SS pair or customized previous loader. See the manual upgrade in GUIDE.md.'
        }
        if ($legacy -and (Get-ChildItem -LiteralPath $mods -Directory -Force | Where-Object { $_.Name -notin 'VHOLUMEPhotoCamera','VHOLUMEViewmodel' })) {
            throw 'Shared loader. Review the manual upgrade in GUIDE.md first.'
        }
    }
    if (Test-Path -LiteralPath (Join-Path $mods 'mods.txt')) {
        $list = Get-Content -LiteralPath (Join-Path $mods 'mods.txt')
        foreach ($name in $names) {
            if ($list -match "^\s*$name\s*:\s*0") { throw "$name is disabled in mods.txt. Enable it before installing." }
        }
    }
    $installLoader = !$existingLoader -or $legacy
    Assert-Archive $modZip $modHash

    if ($installLoader) { Assert-Archive $loaderZip $loaderHash }

    $id = [Guid]::NewGuid().ToString('N')
    $tempParent = [IO.Path]::GetTempPath()
    $tempName = "VHOLUMEPhotoCamera-$id"
    $temp = Join-Path $tempParent $tempName
    $pendingName = ".VHOLUME-install-$id"
    $pending = Join-Path $loader $pendingName
    $prefix = "VHOLUME"
    $backup = Join-Path $loader "$prefix-backup-$(Get-Date -Format yyyyMMdd-HHmmss)-$($id.Substring(0,8))"
    $created = @()
    $saved = @()
    $previous = Join-Path $backup 'Loader'
    $moved = @()
    $published = @()

    # Only retire the exact pair shipped in the combined preview.
    $selector = Join-Path $mods 'VHOLUMEViewmodel'
    $selectorScript = Join-Path $selector 'Scripts\main.lua'
    $retirePreview = (Test-Path -LiteralPath $patch -PathType Leaf) -and
        (Test-Path -LiteralPath $selectorScript -PathType Leaf) -and
        (Get-FileHash -LiteralPath $patch).Hash -eq '21A3A4D86C32CA4B86D61B74F0C442E219CC82AE3680B45C89E9B101548D2CA8' -and
        (Get-FileHash -LiteralPath $selectorScript).Hash -eq '210D0BC27F28D3FD365513516E0E9A222F86EA02059E91B46703048BDF6995C6'
    if ($retirePreview -and (Get-Item -LiteralPath $selector -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw 'Custom mod path. Review the existing installation first.'
    }
    $hadLoader = Test-Path -LiteralPath $loader
    $hadMods = Test-Path -LiteralPath $mods
    try {
        Expand-Archive -LiteralPath $modZip -DestinationPath (Join-Path $temp 'mod')
        if ($installLoader) { Expand-Archive -LiteralPath $loaderZip -DestinationPath (Join-Path $temp 'loader') }
        Assert-GameClosed
        [IO.Directory]::CreateDirectory($mods) | Out-Null
        [IO.Directory]::CreateDirectory($pending) | Out-Null
        foreach ($name in $names) {
            $source = Join-Path $temp "mod\ue4ss\Mods\$name"
            $stage = Join-Path $pending $name
            $destination = Join-Path $mods $name
            if (!(Test-Path -LiteralPath (Join-Path $source 'enabled.txt') -PathType Leaf) -or
                    !(Test-Path -LiteralPath (Join-Path $source 'Scripts\main.lua') -PathType Leaf)) {
                throw "$name is missing its entry point."
            }
            Copy-Item -LiteralPath $source -Destination $stage -Recurse
            foreach ($fileName in 'enabled.txt') {
                $old = Join-Path $destination $fileName
                if (Test-Path -LiteralPath $old -PathType Leaf) {
                    if ((Get-Item -LiteralPath $old -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                        throw "Custom settings path: $old"
                    }
                    [IO.File]::Copy($old, (Join-Path $stage $fileName), $true)
                }
            }
        }
        Assert-GameClosed
        if ($installLoader) {
            if ($legacy) {
                [IO.Directory]::CreateDirectory($previous) | Out-Null
                foreach ($path in $proxy,$core,$ini) {
                    $to = Join-Path $previous ([IO.Path]::GetFileName($path))
                    [IO.File]::Move($path,$to)
                    $saved += @{from=$to; to=$path}
                }
            }
            foreach ($name in 'ue4ss\UE4SS.dll','ue4ss\LICENSE','ue4ss\UE4SS-settings.ini','dwmapi.dll') {
                $target = Join-Path $bin $name
                if ($name -in 'ue4ss\LICENSE','ue4ss\UE4SS-settings.ini' -and (Test-Path -LiteralPath $target -PathType Leaf)) { continue }
                $temporary = "$target.photo-$id"
                try {
                    [IO.File]::Copy((Join-Path $temp "loader\$name"), $temporary)
                    [IO.File]::Move($temporary, $target)
                    $created += $target
                } finally { [IO.File]::Delete($temporary) }
            }
        }
        foreach ($name in $names) {
            $destination = Join-Path $mods $name
            if (Test-Path -LiteralPath $destination) {
                [IO.Directory]::CreateDirectory($backup) | Out-Null
                $old = Join-Path $backup $name
                Move-ModDirectory $destination $old
                $moved += @{from=$old;to=$destination}
            }
            Move-ModDirectory (Join-Path $pending $name) $destination
            $published += $name
        }
        if ($retirePreview) {
            $old = Join-Path $backup 'VHOLUMEViewmodel'
            [IO.Directory]::CreateDirectory($backup) | Out-Null
            Move-ModDirectory $selector $old
            $moved += @{from=$old;to=$selector}
            $oldPatch = Join-Path $backup 'VHOLUME_Viewmodel_P.pak'
            [IO.File]::Move($patch,$oldPatch)
            $saved += @{from=$oldPatch;to=$patch}
        }
    } catch {
        foreach ($name in $published) {
            Move-ModDirectory (Join-Path $mods $name) (Join-Path $pending $name)
        }
        foreach ($entry in $moved) { Move-ModDirectory $entry.from $entry.to }
        foreach ($file in $created) { [IO.File]::Delete($file) }
        foreach ($entry in $saved) { [IO.File]::Move($entry.from,$entry.to) }
        throw
    } finally {

        Remove-StagingDirectory $loader $pendingName
        Remove-StagingDirectory $tempParent $tempName
        foreach ($folder in @($backup, $mods, $loader)) {
            if (($folder -eq $mods -and $hadMods) -or ($folder -eq $loader -and $hadLoader)) { continue }
            if ((Test-Path -LiteralPath $folder) -and !(Get-ChildItem -LiteralPath $folder -Force)) {
                [IO.Directory]::Delete($folder)
            }
        }
    }
    if (Test-Path -LiteralPath $backup) { Write-Host "Backup: $backup" }
    Write-Host 'Installed. Start VHOLUME and enter a level. Press 5 for camera mode or 6 for Camera Settings.'
}
$mutex = [Threading.Mutex]::new($false, 'Local\VHOLUMEModInstaller')
$ownsMutex = $false
try {
    try { $ownsMutex = $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
    if (!$ownsMutex) { throw 'The VHOLUME installer is already running.' }
    Install-VHOLUMEMods $bin
} finally {
    if ($ownsMutex) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
