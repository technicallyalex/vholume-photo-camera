$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$scripts = Join-Path $root 'ue4ss/Mods/VHOLUMEPhotoCamera/Scripts'
[IO.Directory]::CreateDirectory($scripts) | Out-Null
$build = Join-Path $root '.work/folder-build'
[IO.Directory]::CreateDirectory($build) | Out-Null
Push-Location $build
try {
    & cl.exe /nologo /std:c++17 /O2 /EHsc /MT /LD /Brepro (Join-Path $PSScriptRoot 'PhotoFolder.cpp') /link /OUT:PhotoFolder.dll
    if ($LASTEXITCODE -ne 0) { throw 'Photo folder launcher compilation failed.' }
    Copy-Item -LiteralPath 'PhotoFolder.dll' -Destination $scripts
} finally { Pop-Location }
