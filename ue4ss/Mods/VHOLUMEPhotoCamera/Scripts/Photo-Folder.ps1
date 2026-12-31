#requires -Version 5.1
param(
    [ValidateSet('Choose','Prepare','Open','List')][string]$Action,
    [Parameter(Mandatory=$true)][string]$InitialPathBase64,
    [string]$ResultPathBase64
)
$ErrorActionPreference = 'Stop'
$encoding = New-Object Text.UTF8Encoding($false)
$initial = [IO.Path]::GetFullPath($encoding.GetString([Convert]::FromBase64String($InitialPathBase64)).Replace('/','\'))
$result = if ($ResultPathBase64) { $encoding.GetString([Convert]::FromBase64String($ResultPathBase64)) }
function Read-DngThumbnail([IO.FileInfo]$file, [string]$temporary) {
    $reader = [IO.BinaryReader]::new([IO.File]::OpenRead($file.FullName))
    try {
        if ($reader.ReadUInt32() -ne 0x002A4949) { throw 'Unsupported DNG header' }
        $reader.BaseStream.Position = $reader.ReadUInt32()
        $count = $reader.ReadUInt16()
        if ($count -gt 256) { throw 'Invalid thumbnail directory' }
        $tags = @{}
        for ($i = 0; $i -lt $count; $i++) {
            $tag = [int]$reader.ReadUInt16()
            $kind = $reader.ReadUInt16()
            $number = $reader.ReadUInt32()
            $value = $reader.ReadUInt32()
            if ($number -eq 1 -and $kind -in 3,4) { $tags[$tag] = $value }
        }
        $width = $tags[256]; $height = $tags[257]; $length = $tags[279]
        if ($tags[254] -ne 1 -or $width -lt 1 -or $height -lt 1 -or $width -gt 768 -or $height -gt 768 -or
            $length -lt 4 -or $length -gt 4MB -or !$tags[273] -or
            ([long]$tags[273] + $length) -gt $reader.BaseStream.Length) { throw 'Invalid DNG preview' }
        $reader.BaseStream.Position = $tags[273]
        $bytes = $reader.ReadBytes($length)
        if ($bytes.Length -ne $length) { throw 'Truncated preview' }
        if ($tags[259] -eq 7 -and $bytes[0] -eq 255 -and $bytes[1] -eq 216 -and
                $bytes[-2] -eq 255 -and $bytes[-1] -eq 217) {
            [IO.File]::WriteAllBytes($temporary,$bytes)
            return
        }
        if ($tags[259] -ne 1 -or $tags[262] -ne 2 -or $length -ne $width * $height * 3) {
            throw 'Unsupported DNG preview'
        }
        # Older captures contain an uncompressed RGB thumbnail.
        $image = [Drawing.Bitmap]::new($width,$height,[Drawing.Imaging.PixelFormat]::Format24bppRgb)
        try {
            $rect = [Drawing.Rectangle]::new(0,0,$width,$height)
            $buffer = $image.LockBits($rect,[Drawing.Imaging.ImageLockMode]::WriteOnly,$image.PixelFormat)
            try {
                $row = [byte[]]::new($width*3)
                for ($y = 0; $y -lt $height; $y++) {
                    for ($x = 0; $x -lt $row.Length; $x += 3) {
                        $i = $y*$row.Length+$x
                        $row[$x] = $bytes[$i+2]; $row[$x+1] = $bytes[$i+1]; $row[$x+2] = $bytes[$i]
                    }
                    [Runtime.InteropServices.Marshal]::Copy($row,0,[IntPtr]::Add($buffer.Scan0,$y*$buffer.Stride),$row.Length)
                }
            } finally { $image.UnlockBits($buffer) }
            $image.Save($temporary,[Drawing.Imaging.ImageFormat]::Jpeg)
        } finally { $image.Dispose() }
    } finally { $reader.Dispose() }
}
function Write-Preview([IO.FileInfo]$file,[string]$path) {
    if ([IO.File]::Exists($path)) { return }
    $temporary = $path + '.' + $PID + '.tmp'
    try {
        if ($file.Extension -eq '.dng') {
            Read-DngThumbnail $file $temporary
            if (![IO.File]::Exists($path)) { [IO.File]::Move($temporary,$path) }
            return
        }
        $source = [Drawing.Image]::FromFile($file.FullName)
        try {
            $scale = [Math]::Min(1.0,768.0 / [Math]::Max($source.Width,$source.Height))
            $width = [Math]::Max(1,[int]($source.Width*$scale))
            $height = [Math]::Max(1,[int]($source.Height*$scale))
            $image = [Drawing.Bitmap]::new($width,$height)
            try {
                $graphics = [Drawing.Graphics]::FromImage($image)
                try {
                    $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                    $graphics.DrawImage($source,0,0,$width,$height)
                } finally { $graphics.Dispose() }
                $image.Save($temporary,[Drawing.Imaging.ImageFormat]::Jpeg)
            } finally { $image.Dispose() }
        } finally { $source.Dispose() }
        if (![IO.File]::Exists($path)) { [IO.File]::Move($temporary,$path) }
    } finally { [IO.File]::Delete($temporary) }
}
function Test-OutputFolder([string]$path) {
    [IO.Directory]::CreateDirectory($path) | Out-Null
    $probe = Join-Path $path ('.photo-camera-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    $stream = [IO.File]::Open($probe,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $stream.WriteByte(0) } finally { $stream.Dispose(); [IO.File]::Delete($probe) }
}
try {
    switch ($Action) {
        'List' {
            $files = @()
            if ([IO.Directory]::Exists($initial)) {
                $files = [IO.DirectoryInfo]::new($initial).EnumerateFiles() |
                    Where-Object { $_.Extension -in '.png','.jpg','.jpeg','.exr','.dng' -and
                        $_.Name -notmatch '\.part\.' -and $_.Length -gt 0 -and
                        !($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
                    Sort-Object -Property @{Expression='LastWriteTimeUtc';Descending=$true},
                        @{Expression='Name';Descending=$true}
            }
            $lines = New-Object 'System.Collections.Generic.List[string]'
            $lines.Add('OK')
            $cache = Join-Path ([IO.Path]::GetDirectoryName($result)) 'VHOLUMEPhotoCamera.previews'
            $cursor = $result+'.cursor'
            $worker = [IO.File]::Exists($cursor)
            $jobs = New-Object 'System.Collections.Generic.List[object]'
            $sha = [Security.Cryptography.SHA256]::Create()
            foreach ($file in $files) {
                if ($file.Extension -in '.exr','.dng' -and [IO.File]::Exists([IO.Path]::ChangeExtension($file.FullName,'.png'))) { continue }
                if ($file.Extension -eq '.exr' -and [IO.File]::Exists([IO.Path]::ChangeExtension($file.FullName,'.dng'))) { continue }
                if ($worker -and $file.Extension -ne '.exr') {
                    $id = '768|'+$file.FullName+'|'+$file.Length+'|'+$file.LastWriteTimeUtc.Ticks
                    $key = [BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($id))).Replace('-','')
                    $jobs.Add(@{File=$file;Path=(Join-Path $cache ($key+'.jpg'))})
                    $lines.Add($key+"`t"+$file.Name)
                } else {
                    $jobs.Add($null)
                    $lines.Add($file.Name)
                }
            }
            $sha.Dispose()
            [IO.File]::WriteAllLines($result+'.tmp',$lines,$encoding)
            [IO.File]::Move($result+'.tmp',$result)
            if (!$worker -or !$jobs.Count) { return }
            Add-Type -AssemblyName System.Drawing
            [IO.Directory]::CreateDirectory($cache) | Out-Null
            $failed = @{}
            $last = -1
            $deadline = [DateTime]::UtcNow.AddMinutes(5)
            while ([IO.File]::Exists($cursor) -and [DateTime]::UtcNow -lt $deadline) {
                try { $index = [int][IO.File]::ReadAllText($cursor)-1 } catch { Start-Sleep -Milliseconds 35; continue }
                if ($index -lt 0 -or $index -ge $jobs.Count) { Start-Sleep -Milliseconds 35; continue }
                if ($index -ne $last) { $deadline = [DateTime]::UtcNow.AddMinutes(5); $last = $index }
                $next = $null
                foreach ($offset in @(0,1,-1,2,3,4,5,6,7,8)) {
                    $i = $index+$offset
                    if ($i -lt 0 -or $i -ge $jobs.Count -or $failed[$i]) { continue }
                    $job = $jobs[$i]
                    if ($job -and ![IO.File]::Exists($job.Path)) { $next=$job; break }
                }
                if (!$next) { Start-Sleep -Milliseconds 45; continue }
                try { Write-Preview $next.File $next.Path }
                catch { $failed[$i]=$true; [IO.File]::WriteAllText($cursor+'.bad'+$i,'ERROR') }
            }
            [IO.File]::Delete($cursor)
            foreach ($i in $failed.Keys) { [IO.File]::Delete($cursor+'.bad'+$i) }
            Get-ChildItem -LiteralPath $cache -Filter '*.jpg' -File |
                Where-Object { $_.Name -match '^[A-F0-9]{64}\.jpg$' } |
                Sort-Object LastWriteTimeUtc -Descending | Select-Object -Skip 512 |
                ForEach-Object { [IO.File]::Delete($_.FullName) }
        }
        'Choose' {
            Add-Type -AssemblyName System.Windows.Forms
            [Windows.Forms.Application]::EnableVisualStyles()
            $dialog = New-Object Windows.Forms.FolderBrowserDialog
            $owner = New-Object Windows.Forms.Form
            try {
                $owner.TopMost = $true
                $owner.ShowInTaskbar = $false
                $owner.Opacity = 0
                $owner.Show()
                $dialog.Description = 'Choose where VHOLUME Photo Camera saves photos'
                $dialog.SelectedPath = $initial
                $dialog.ShowNewFolderButton = $true
                if ($dialog.ShowDialog($owner) -eq [Windows.Forms.DialogResult]::OK) {
                    $selected = [IO.Path]::GetFullPath($dialog.SelectedPath)
                    Test-OutputFolder $selected
                    $answer = "OK`n$selected"
                } else { $answer = 'CANCELLED' }
            } finally { $dialog.Dispose(); $owner.Dispose() }
            [IO.File]::WriteAllText($result + '.tmp',$answer,$encoding)
            [IO.File]::Move($result + '.tmp',$result)
        }
        'Prepare' { Test-OutputFolder $initial }
        'Open' {
            Test-OutputFolder $initial
            # Shell.Application.Open can silently ignore slash-normalized paths.
            # Launch Explorer directly, then acknowledge the actual folder window.
            $launch = New-Object Diagnostics.ProcessStartInfo
            $launch.FileName = Join-Path $env:WINDIR 'explorer.exe'
            $launch.Arguments = '"' + $initial.TrimEnd('\') + '"'
            $launch.UseShellExecute = $true
            $launch.WindowStyle = [Diagnostics.ProcessWindowStyle]::Normal
            [Diagnostics.Process]::Start($launch) | Out-Null
            $shell = New-Object -ComObject Shell.Application
            try {
                $opened = $false
                for ($attempt=0; $attempt -lt 40 -and !$opened; $attempt++) {
                    foreach ($window in @($shell.Windows())) {
                        try {
                            $location = [IO.Path]::GetFullPath($window.Document.Folder.Self.Path).TrimEnd('\')
                            if ($location -eq $initial.TrimEnd('\')) { $opened=$true; break }
                        } catch { }
                    }
                    if (!$opened) { Start-Sleep -Milliseconds 100 }
                }
                if (!$opened) { throw 'Explorer did not open the requested photo folder.' }
            } finally { [Runtime.InteropServices.Marshal]::ReleaseComObject($shell) | Out-Null }
            if ($result) {
                [IO.File]::WriteAllText($result + '.tmp','OPENED',$encoding)
                [IO.File]::Move($result + '.tmp',$result)
            }
        }
    }
} catch {
    Write-Error -ErrorAction Continue $_
    if ($result) {
        [IO.File]::WriteAllText($result + '.tmp','ERROR',$encoding)
        [IO.File]::Move($result + '.tmp',$result)
    }
    exit 1
}
