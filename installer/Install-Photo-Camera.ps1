#requires -Version 5.1
param([string]$GamePath, [string]$SteamPath)

$ErrorActionPreference = 'Stop'
$modName = 'VHOLUMEPhotoCamera'
$exeName = 'VHOLUME-Win64-Shipping.exe'
$modZip = Join-Path $PSScriptRoot 'VHOLUME-Photo-Camera.zip'
$loaderZip = Join-Path $PSScriptRoot 'UE4SS_v4.0.0-83-gbe802251-PhotoCamera.zip'
$modHash = '7D6E26AF2F87BF5538AB28E97F52C4D817DD9BDC026356143A16F711CBC4B736'
$loaderHash = '4A4D69F6F9E3C1C2329AA631C7DA0DF01A26EEA7039ABA54E1ACB7A3AB0C927E'
$loaderDllHash = '153FEF0C67B27CAE93B82C89A5B70429F7BCDAB6F30D49E5E0E6D1B763140543'

function Move-CameraDirectory([string]$source, [string]$destination) {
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
        throw "Missing or damaged package: $([IO.Path]::GetFileName($path)). Extract a fresh copy of the installer ZIP."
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

function Install-PhotoCamera([string]$bin) {
    $loader = Join-Path $bin 'ue4ss'
    $mods = Join-Path $loader 'Mods'
    $destination = Join-Path $mods $modName
    $proxy = Join-Path $bin 'dwmapi.dll'
    $core = Join-Path $loader 'UE4SS.dll'
    foreach ($path in $loader, $mods, $destination) {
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
    Write-Host "Installing Photo Camera 1.1.4 in $bin"
    $ini = Join-Path $loader 'UE4SS-settings.ini'
    $legacy = $false
    foreach ($path in $proxy,$core,$ini) {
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
            (Test-Path -LiteralPath (Join-Path $destination 'Scripts\main.lua') -PathType Leaf) -and
            (Test-Path -LiteralPath $ini -PathType Leaf) -and
            (Get-FileHash -LiteralPath $ini).Hash -eq '4e9bbdb5f50a6dcaffe4046edb2d78669255c7adc079af98e8d3e364c3593e74')
        if (!$legacy -and ($dllId -ne $loaderDllHash -or $proxyId -ne 'f4477a8f19bb6e9ab1f571a1c430344ac7b81d2f9ad9a975b3135cbcd3dba083')) {
            throw 'Unrecognized UE4SS pair or customized previous loader. See the manual upgrade in GUIDE.md.'
        }
        if ($legacy -and (Get-ChildItem -LiteralPath $mods -Directory -Force | Where-Object Name -ne $modName)) {
            throw 'Shared loader. Review the manual upgrade in GUIDE.md first.'
        }
    }
    $installLoader = !$existingLoader -or $legacy
    Assert-Archive $modZip $modHash
    if ($installLoader) { Assert-Archive $loaderZip $loaderHash }

    $id = [Guid]::NewGuid().ToString('N')
    $tempParent = [IO.Path]::GetTempPath()
    $tempName = "VHOLUMEPhotoCamera-$id"
    $temp = Join-Path $tempParent $tempName
    $pendingName = ".PhotoCamera-install-$id"
    $pending = Join-Path $loader $pendingName
    $backup = Join-Path $loader "PhotoCamera-backup-$(Get-Date -Format yyyyMMdd-HHmmss)-$($id.Substring(0,8))"
    $created = @()
    $saved = @()
    $previous = Join-Path $loader "PhotoCamera-loader-backup-$id"
    $movedOld = $false
    try {
        Expand-Archive -LiteralPath $modZip -DestinationPath (Join-Path $temp 'mod')
        $source = Join-Path $temp "mod\ue4ss\Mods\$modName"
        if (!(Test-Path -LiteralPath (Join-Path $source 'enabled.txt') -PathType Leaf) -or
                !(Test-Path -LiteralPath (Join-Path $source 'Scripts\main.lua') -PathType Leaf)) {
            throw 'The Photo Camera archive is missing its entry point.'
        }
        if ($installLoader) { Expand-Archive -LiteralPath $loaderZip -DestinationPath (Join-Path $temp 'loader') }
        Assert-GameClosed
        [IO.Directory]::CreateDirectory($mods) | Out-Null
        Copy-Item -LiteralPath $source -Destination $pending -Recurse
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
        if (Test-Path -LiteralPath $destination) {
            Move-CameraDirectory $destination $backup
            $movedOld = $true
        }
        Move-CameraDirectory $pending $destination
    } catch {
        if ($movedOld) { Move-CameraDirectory $backup $destination }
        foreach ($file in $created) { [IO.File]::Delete($file) }
        foreach ($entry in $saved) { [IO.File]::Move($entry.from,$entry.to) }
        throw
    } finally {
        Remove-StagingDirectory $loader $pendingName
        Remove-StagingDirectory $tempParent $tempName
    }

    if ($legacy) { Write-Host "Previous loader backed up to $previous" }
    if ($movedOld) { Write-Host "Previous Photo Camera backed up to $backup" }
    Write-Host 'Installed. Start VHOLUME and enter a level. Press 5 for camera mode or 6 for Camera Settings.'
}
$mutex = [Threading.Mutex]::new($false, 'Local\VHOLUMEPhotoCameraInstaller')
$ownsMutex = $false
try {
    try { $ownsMutex = $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
    if (!$ownsMutex) { throw 'Photo Camera installer is already running.' }
    Install-PhotoCamera $bin
} finally {
    if ($ownsMutex) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
