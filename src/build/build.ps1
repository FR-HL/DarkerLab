param(
    [switch]$NativeOnly,
    [switch]$TestOnly,
    [switch]$LauncherTestsOnly,
    [switch]$ScannerOnly,
    [switch]$WebViewOnly,
    [switch]$Doctor,
    [switch]$NoProvision,
    [switch]$KeepReleases,
    [string]$RepackFrom = '',
    [string]$Version = '',
    [string]$Root = '',
    [string]$QtRoot = '',
    [string]$OutputDirectory = ''
)
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Root)) {
    $Root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
}
$Root = [IO.Path]::GetFullPath($Root)
. (Join-Path $Root 'src\build\config.ps1')

if (-not [string]::IsNullOrWhiteSpace($Version)) {
    if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Invalid version: $Version" }
    $softwareVersionPath = Join-Path $Root 'src\build\config\software.json'
    $softwareVersionText = [IO.File]::ReadAllText($softwareVersionPath)
    $softwareVersionText = ([regex]'"version"\s*:\s*"[^"]*"').Replace($softwareVersionText, '"version": "' + $Version + '"', 1)
    [IO.File]::WriteAllText($softwareVersionPath, $softwareVersionText, [Text.UTF8Encoding]::new($false))
    Write-Output "version: $Version"
}

$script:Provision = -not $NoProvision
$script:Downloads = Join-Path $Root 'src\build\cache\toolchain\downloads'
$script:ToolchainPins = [ordered]@{
    sevenZipUrl = 'https://www.7-zip.org/a/7zr.exe'
    sevenZipSha256 = '256feca8e274e5da655e2a284fabafd9f554365eb164862089dacd4e8276d282'
    qtArchiveUrl = 'https://mirrors.aliyun.com/qt/online/qtsdkrepository/windows_x86/desktop/qt6_683/qt6_683/qt.qt6.683.win64_msvc2022_64/6.8.3-0-202503201308qtbase-Windows-Windows_11_23H2-MSVC2022-Windows-Windows_11_23H2-X86_64.7z'
    qtArchiveFallback = 'https://download.qt.io/online/qtsdkrepository/windows_x86/desktop/qt6_683/qt6_683/qt.qt6.683.win64_msvc2022_64/6.8.3-0-202503201308qtbase-Windows-Windows_11_23H2-MSVC2022-Windows-Windows_11_23H2-X86_64.7z'
    qtArchiveSha256 = '41688269fac0565db956c66d9eecae777d16197e0c02cd81b88640c1f5d73d3f'
    webView2Url = 'https://api.nuget.org/v3-flatcontainer/microsoft.web.webview2/1.0.4314.35/microsoft.web.webview2.1.0.4314.35.nupkg'
    webView2Sha256 = '90778deb1b77e36292828b4b5833c9255c27533f40e0ddd55891ae718944edc4'
    dotnetUrl = 'https://builds.dotnet.microsoft.com/dotnet/Sdk/10.0.400/dotnet-sdk-10.0.400-win-x64.zip'
    dotnetHash = '9b8b88590e4da131bfd0da7aa089d0fc04d5418d5f8607ec13d55dc5a17b4399afd54d496c12657fa05c6c6546dc5eab930f26ac6c50f2d3a7712c0fb378c366'
}

function Get-PinnedDownload {
    param([string]$Url, [string]$Destination, [string]$Sha256, [string]$Algorithm = 'SHA256')
    if (Test-Path -LiteralPath $Destination -PathType Leaf) {
        if ((Get-FileHash -LiteralPath $Destination -Algorithm $Algorithm).Hash.ToLowerInvariant() -eq $Sha256) { return $Destination }
        Remove-Item -LiteralPath $Destination -Force
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
    Write-Host "provision: downloading $Url"
    $previous = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try { Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing }
    finally { $ProgressPreference = $previous }
    $actual = (Get-FileHash -LiteralPath $Destination -Algorithm $Algorithm).Hash.ToLowerInvariant()
    if ($actual -ne $Sha256) { Remove-Item -LiteralPath $Destination -Force; throw "download hash mismatch: $Url ($actual)" }
    return $Destination
}

function Install-QtSdk {
    param([string]$Root)
    if (-not $script:Provision) { throw "Qt SDK not found and provisioning is disabled; set QT_ROOT or place the pinned SDK in src\build\cache\qt\6.8.3\msvc2022_64." }
    $pins = $script:ToolchainPins
    $seven = Get-PinnedDownload -Url $pins.sevenZipUrl -Destination (Join-Path $script:Downloads '7zr.exe') -Sha256 $pins.sevenZipSha256
    $archive = $null
    foreach ($url in @($pins.qtArchiveUrl, $pins.qtArchiveFallback)) {
        try { $archive = Get-PinnedDownload -Url $url -Destination (Join-Path $script:Downloads 'qtbase-6.8.3.7z') -Sha256 $pins.qtArchiveSha256; break }
        catch { Write-Host "provision: Qt download failed from $url : $($_.Exception.Message)" }
    }
    if (-not $archive) { throw 'Qt SDK download failed from every mirror.' }
    $destination = Join-Path $Root 'src\build\cache\qt\6.8.3\msvc2022_64'
    if (Test-Path -LiteralPath $destination) { Remove-Item -LiteralPath $destination -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $destination | Out-Null
    & $seven x $archive "-o$destination" -y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Qt archive extraction failed: $LASTEXITCODE" }
    Write-Host "provision: Qt extracted to $destination"
    return $destination
}

function Resolve-WebView2Sdk {
    param([string]$Root)
    $nuget = if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $env:USERPROFILE '.nuget/packages' }
    $sdk = Join-Path $nuget 'microsoft.web.webview2/1.0.4314.35'
    $inputs = [ordered]@{
        'build/native/include/WebView2.h' = '4E47763725F507235E8A12F35B9F41D7E348586153414C39FC1E9108875C181F'
        'build/native/x64/WebView2LoaderStatic.lib' = '6D03A1FCC7CD3D34F221D77E7630F436C64FDBDC6CE77EC714DCE7BCDB37731F'
    }
    $valid = $true
    foreach ($relative in $inputs.Keys) {
        $file = Join-Path $sdk $relative
        if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-FileHash -LiteralPath $file).Hash -ne $inputs[$relative]) { $valid = $false }
    }
    if (-not $valid) {
        if (-not $script:Provision) { throw "WebView2 SDK 1.0.4314.35 is missing or invalid: $sdk" }
        $pins = $script:ToolchainPins
        $package = Get-PinnedDownload -Url $pins.webView2Url -Destination (Join-Path $script:Downloads 'microsoft.web.webview2.1.0.4314.35.nupkg') -Sha256 $pins.webView2Sha256
        if (Test-Path -LiteralPath $sdk) { Remove-Item -LiteralPath $sdk -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $sdk | Out-Null
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($package, $sdk)
        foreach ($relative in $inputs.Keys) {
            $file = Join-Path $sdk $relative
            if (!(Test-Path -LiteralPath $file -PathType Leaf) -or (Get-FileHash -LiteralPath $file).Hash -ne $inputs[$relative]) { throw "WebView2 SDK restore failed: $file" }
        }
        Write-Host "provision: WebView2 SDK restored to $sdk"
    }
    return $sdk
}

function Resolve-Dotnet {
    param([string]$Root)
    $command = Get-Command dotnet.exe -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    $candidates = @($env:DOTNET_ROOT, (Join-Path $env:ProgramFiles 'dotnet'), (Join-Path $Root 'src\build\cache\toolchain\dotnet-sdk'))
    foreach ($directory in $candidates) {
        if ([string]::IsNullOrWhiteSpace($directory)) { continue }
        $executable = Join-Path $directory 'dotnet.exe'
        if (Test-Path -LiteralPath $executable -PathType Leaf) { return $executable }
    }
    if (-not $script:Provision) { throw 'dotnet SDK 10 not found; install it or place it in src\build\cache\toolchain\dotnet-sdk.' }
    $pins = $script:ToolchainPins
    $archive = Get-PinnedDownload -Url $pins.dotnetUrl -Destination (Join-Path $script:Downloads 'dotnet-sdk-10.0.400-win-x64.zip') -Sha256 $pins.dotnetHash -Algorithm SHA512
    $destination = Join-Path $Root 'src\build\cache\toolchain\dotnet-sdk'
    if (Test-Path -LiteralPath $destination) { Remove-Item -LiteralPath $destination -Recurse -Force }
    Expand-Archive -LiteralPath $archive -DestinationPath $destination -Force
    $executable = Join-Path $destination 'dotnet.exe'
    if (!(Test-Path -LiteralPath $executable -PathType Leaf)) { throw "dotnet SDK restore failed: $executable" }
    Write-Host "provision: dotnet SDK restored to $destination"
    return $executable
}

function Get-BuildDoctor {
    param([string]$Root, [switch]$FromScratch)
    $rows = New-Object System.Collections.Generic.List[object]
    function Add-Row {
        param([string]$Name, [string]$State, [string]$Detail, [bool]$Blocker = $false)
        $rows.Add([pscustomobject]@{ Name = $Name; State = $State; Detail = $Detail; Blocker = $Blocker })
    }
    Add-Row 'Windows x64' $(if ([Environment]::Is64BitOperatingSystem) { 'ok' } else { 'missing' }) ([Environment]::OSVersion.VersionString) (-not [Environment]::Is64BitOperatingSystem)
    try {
        $vs = Resolve-VsInstance
        $cmake = Join-Path $vs.Path 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe'
        Add-Row 'Visual Studio' 'ok' $vs.Path
        Add-Row 'CMake' $(if (Test-Path -LiteralPath $cmake -PathType Leaf) { 'ok' } else { 'missing' }) $cmake (-not (Test-Path -LiteralPath $cmake -PathType Leaf))
    } catch {
        Add-Row 'Visual Studio' 'missing' $_.Exception.Message $true
        Add-Row 'CMake' 'missing' 'Visual Studio C++ CMake component required' $true
    }
    $qt = $null
    foreach ($candidate in @($QtRoot, $env:QT_ROOT, $env:QT6_ROOT, (Join-Path $Root 'src\build\cache\qt'), (Join-Path $Root 'src\build\cache\qt\6.8.3\msvc2022_64'))) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if (Test-Path -LiteralPath (Join-Path $candidate 'bin\Qt6Core.dll') -PathType Leaf) { $qt = $candidate; break }
    }
    if ($qt) { Add-Row 'Qt 6.8.3' 'ok' $qt } elseif ($script:Provision) { Add-Row 'Qt 6.8.3' 'auto' 'will download and verify the pinned SDK' } else { Add-Row 'Qt 6.8.3' 'missing' 'Set QT_ROOT or allow provisioning' $true }
    $nuget = if ($env:NUGET_PACKAGES) { $env:NUGET_PACKAGES } else { Join-Path $env:USERPROFILE '.nuget/packages' }
    $webSdk = Join-Path $nuget 'microsoft.web.webview2/1.0.4314.35'
    $webOk = (Test-Path -LiteralPath (Join-Path $webSdk 'build/native/include/WebView2.h') -PathType Leaf)
    if ($webOk) { Add-Row 'WebView2 SDK' 'ok' $webSdk } elseif ($script:Provision) { Add-Row 'WebView2 SDK' 'auto' 'will restore the pinned NuGet package' } else { Add-Row 'WebView2 SDK' 'missing' $webSdk $true }
    $dotnet = $null
    $dotnetCommand = Get-Command dotnet.exe -ErrorAction SilentlyContinue
    if ($dotnetCommand) { $dotnet = $dotnetCommand.Source }
    else { foreach ($directory in @($env:DOTNET_ROOT, (Join-Path $env:ProgramFiles 'dotnet'), (Join-Path $Root 'src\build\cache\toolchain\dotnet-sdk'))) { if ($directory -and (Test-Path -LiteralPath (Join-Path $directory 'dotnet.exe') -PathType Leaf)) { $dotnet = Join-Path $directory 'dotnet.exe'; break } } }
    if ($dotnet) { Add-Row '.NET SDK' 'ok' $dotnet } elseif ($script:Provision) { Add-Row '.NET SDK' 'auto' 'will download the pinned SDK' } else { Add-Row '.NET SDK' 'missing' 'Install .NET SDK 10 or allow provisioning' $true }
    if ($FromScratch) {
        $software = Read-DarkerLabConfig -Root $Root -Name software
        $scanner = $software.scanner
        $dependencies = [IO.File]::ReadAllText((Join-Path $Root $scanner.dependencyManifest)) | ConvertFrom-Json
        $missing = @()
        foreach ($file in $dependencies.parserFiles) { if (-not (Test-Path -LiteralPath (Join-Path $Root ('src\build\cache\scanner\parser\' + $file.name)) -PathType Leaf)) { $missing += $file.name } }
        $mapping = Join-Path $Root ('src\build\cache\scanner\mappings\' + $dependencies.mapping.name)
        if (-not (Test-Path -LiteralPath $mapping -PathType Leaf)) { $missing += $dependencies.mapping.name }
        $cacheRoot = Join-Path $Root 'src\build\cache\catalog\profiles'
        $catalogs = @(Get-ChildItem -LiteralPath $cacheRoot -Recurse -Filter 'catalog-*.json' -File -ErrorAction SilentlyContinue)
        if ($catalogs.Count -eq 0) { $missing += 'catalog-zh/en.json' }
        Add-Row 'Scanner inputs' $(if ($missing.Count -eq 0) { 'ok' } else { 'missing' }) ($(if ($missing.Count) { ($missing -join ', ') } else { 'parser, mapping and catalog present' })) ($missing.Count -gt 0)
        $gameRoot = $null
        $vendoredGameRoot = Join-Path $Root 'src\build\cache\package-inputs\game-copy'
        try { $gameRoot = Resolve-DarkerLabGameRoot -Root $Root } catch { }
        $gameOk = $false
        if ($gameRoot) { $gameOk = Test-Path -LiteralPath (Join-Path $gameRoot 'Tavern.exe') -PathType Leaf }
        if (-not $gameOk -and (Test-Path -LiteralPath (Join-Path $vendoredGameRoot 'DungeonCrawler\Binaries\Win64\ue4ss\UE4SS.dll') -PathType Leaf)) { $gameRoot = $vendoredGameRoot; $gameOk = $true }
        Add-Row 'Game copy tree' $(if ($gameOk) { 'ok' } else { 'missing' }) ($(if ($gameRoot) { $gameRoot } else { 'set DARKERLAB_GAME_PATH to the -NoAC copy created from the original game' })) (-not $gameOk)
    }
    try {
        $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($Root))
        $freeGb = [math]::Round($drive.AvailableFreeSpace / 1GB, 1)
        Add-Row 'Free space' $(if ($freeGb -ge 5) { 'ok' } else { 'low' }) "$freeGb GB" ($freeGb -lt 5)
    } catch { Add-Row 'Free space' 'unknown' $_.Exception.Message }
    return $rows
}

function Assert-BuildEnvironment {
    param([string]$Root, [switch]$FromScratch)
    $rows = Get-BuildDoctor -Root $Root -FromScratch:$FromScratch
    $blockers = @($rows | Where-Object { $_.Blocker })
    if ($blockers.Count -gt 0) {
        $table = ($rows | Format-Table -AutoSize | Out-String).Trim()
        throw "Build preflight failed.`n$table"
    }
}

function Write-PayloadManifest {
    param([string]$Payload, [string]$Version, [string]$GameExe, [string]$GameExeSha256)
    Remove-Item -LiteralPath (Join-Path $Payload 'manifest.json') -Force -ErrorAction SilentlyContinue
    $files = @(Get-ChildItem -LiteralPath $Payload -File -Recurse | ForEach-Object {
        [ordered]@{ path = $_.FullName.Substring($Payload.Length).TrimStart('\'); bytes = $_.Length; sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
    })
    $gameFiles = @($files | Where-Object { $_.path -match '^(DungeonCrawler[\\/]|steam_appid\.txt$)' })
    $launcherFiles = @($files | Where-Object { $_.path -notmatch '^(DungeonCrawler[\\/]|steam_appid\.txt$)' })
    $manifest = [ordered]@{ payloadVersion = $Version; gameExe = $GameExe; gameExeSha256 = $GameExeSha256; generated = (Get-Date).ToString('o'); gameFiles = $gameFiles; launcherFiles = $launcherFiles; files = $files }
    [IO.File]::WriteAllText((Join-Path $Payload 'manifest.json'), ($manifest | ConvertTo-Json -Depth 10), [Text.UTF8Encoding]::new($false))
    return $manifest
}

function New-SingleFileExe {
    param([string]$Bootstrap, [string]$AppZip, [string]$AppIndex, [string]$Destination)
    $appHash = (Get-FileHash -LiteralPath $AppZip -Algorithm SHA256).Hash.ToLowerInvariant()
    $indexHash = (Get-FileHash -LiteralPath $AppIndex -Algorithm SHA256).Hash.ToLowerInvariant()
    $bootstrapInfo = Get-Item -LiteralPath $Bootstrap
    $appZipInfo = Get-Item -LiteralPath $AppZip
    Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
    $output = [IO.File]::Open($Destination, [IO.FileMode]::CreateNew)
    try {
        foreach ($inputFile in @($Bootstrap, $AppZip)) {
            $inputStream = [IO.File]::OpenRead($inputFile)
            try { $inputStream.CopyTo($output) } finally { $inputStream.Dispose() }
        }
        $writer = [IO.BinaryWriter]::new($output, [Text.Encoding]::ASCII, $true)
        try {
            $writer.Write([Text.Encoding]::ASCII.GetBytes('DARKERLABSFX0001'))
            $writer.Write([UInt64]$bootstrapInfo.Length)
            $writer.Write([UInt64]$appZipInfo.Length)
            $writer.Write([byte[]]@(for ($i = 0; $i -lt 64; $i += 2) { [Convert]::ToByte($appHash.Substring($i, 2), 16) }))
            $writer.Write([byte[]]@(for ($i = 0; $i -lt 64; $i += 2) { [Convert]::ToByte($indexHash.Substring($i, 2), 16) }))
        } finally { $writer.Dispose() }
    } finally { $output.Dispose() }
}

function Sign-Distribution {
    param([string]$Path)
    if ($env:DARKERLAB_SIGN_CERT) {
        $signtool = @(Get-ChildItem -LiteralPath (Join-Path $env:ProgramFiles 'Windows Kits\10\bin') -Recurse -Filter 'signtool.exe' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\x64\\signtool\.exe$' } | Select-Object -First 1)
        if ($signtool.Count -ne 1) { throw 'DARKERLAB_SIGN_CERT is set but x64 signtool.exe was not found.' }
        $signArgs = @('sign', '/fd', 'SHA256', '/f', $env:DARKERLAB_SIGN_CERT)
        if ($env:DARKERLAB_SIGN_PASSWORD) { $signArgs += @('/p', $env:DARKERLAB_SIGN_PASSWORD) }
        $signArgs += @('/tr', 'http://timestamp.digicert.com', '/td', 'SHA256', $Path)
        & $signtool[0].FullName @signArgs
        if ($LASTEXITCODE -ne 0) { throw "Code signing failed: $LASTEXITCODE" }
        & $signtool[0].FullName verify /pa $Path
        if ($LASTEXITCODE -ne 0) { throw 'Code signature verification failed.' }
    } elseif ($env:DARKERLAB_SIGN_REQUIRED -eq '1') {
        throw 'DARKERLAB_SIGN_REQUIRED=1 but DARKERLAB_SIGN_CERT is not set.'
    }
}

function Update-ReleaseDocumentation {
    param([string]$Root, [string]$Version, [string]$File, [long]$Bytes, [string]$Sha256, [string]$Mode)
    $release = Join-Path $Root 'release'
    New-Item -ItemType Directory -Force -Path $release | Out-Null
    $metadata = [ordered]@{ schema = 1; version = $Version; file = $File; bytes = $Bytes; sha256 = $Sha256; generated = (Get-Date).ToString('o'); mode = $Mode }
    [IO.File]::WriteAllText((Join-Path $release 'manifest.json'), ($metadata | ConvertTo-Json -Depth 4), [Text.UTF8Encoding]::new($false))
    $readme = Join-Path $Root '项目说明.md'
    if (Test-Path -LiteralPath $readme -PathType Leaf) {
        $text = [IO.File]::ReadAllText($readme)
        $text = [regex]::Replace($text, '\| 应用版本 \|[^\r\n]*\|', "| 应用版本 | ``$Version``（``src/build/config/software.json``） |")
        $text = [regex]::Replace($text, '\| 正式包 \|[^\r\n]*\|', "| 正式包 | ``release/$File``，$Bytes bytes，SHA256 ``$Sha256`` |")
        $text = [regex]::Replace($text, '发布包不携带游戏本体，用户自备原版。\d+\.\d+\.\d+ 是', "发布包不携带游戏本体，用户自备原版。$Version 是")
        $text = [regex]::Replace($text, '双击 `release/[^`]+`', "双击 ``release/$File``")
        [IO.File]::WriteAllText($readme, $text, [Text.UTF8Encoding]::new($false))
    }
}

Add-Type -AssemblyName System.IO.Compression

function New-CanonicalZip {
    param([string]$Root, [string]$Destination, [IO.FileInfo[]]$Files)
    $rootPrefix = [IO.Path]::GetFullPath($Root).TrimEnd([char[]]@('\','/')) + [IO.Path]::DirectorySeparatorChar
    $stream = [IO.File]::Open($Destination, [IO.FileMode]::CreateNew, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    $archive = $null
    try {
        $archive = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Create, $false, [Text.Encoding]::UTF8)
        foreach ($file in $Files) {
            if (-not $file.FullName.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) { throw "ZIP input is outside its root: $($file.FullName)" }
            $entryName = $file.FullName.Substring($rootPrefix.Length).Replace('\','/')
            $entry = $archive.CreateEntry($entryName, [IO.Compression.CompressionLevel]::Optimal)
            $source = [IO.File]::OpenRead($file.FullName)
            $target = $entry.Open()
            try { $source.CopyTo($target) } finally { $target.Dispose(); $source.Dispose() }
        }
    } finally {
        if ($archive) { $archive.Dispose() }
        $stream.Dispose()
    }
}

function Fetch-BuildDependencies {
    param([string]$Root)
    $vendor = Join-Path $Root 'src\build\cache\vendor'
    $tmp = Join-Path $Root 'src\build\tmp\deps'
    $glue = Join-Path $Root 'src\build\vendor'
    New-Item -ItemType Directory -Force -Path $vendor, $tmp | Out-Null
    function Get-Pinned([string]$Url, [string]$Dest, [string]$Sha256) {
        if (Test-Path -LiteralPath $Dest -PathType Leaf) {
            $existing = (Get-FileHash -LiteralPath $Dest -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($existing -eq $Sha256) { return }
            Remove-Item -LiteralPath $Dest -Force
        }
        Write-Output "vendor: downloading $Url"
        Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing
        $actual = (Get-FileHash -LiteralPath $Dest -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $Sha256) { throw "vendor hash mismatch: $Dest ($actual)" }
    }
    $luaDir = Join-Path $vendor 'lua54'
    if (-not (Test-Path -LiteralPath (Join-Path $luaDir 'lua.h') -PathType Leaf)) {
        $archive = Join-Path $tmp 'lua-5.4.7.tar.gz'
        Get-Pinned 'https://www.lua.org/ftp/lua-5.4.7.tar.gz' $archive '9fbf5e28ef86c69858f6d3d34eccc32e911c1a28b4120ff3e84aaa70cfbf1e30'
        $stage = Join-Path $tmp 'lua-5.4.7'
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        & tar -xzf $archive -C $stage --strip-components=1
        if ($LASTEXITCODE -ne 0) { throw 'vendor: failed to extract Lua archive' }
        New-Item -ItemType Directory -Force -Path $luaDir | Out-Null
        Copy-Item -Path (Join-Path $stage 'src\*') -Destination $luaDir -Recurse -Force
    }
    $minizDir = Join-Path $vendor 'miniz'
    if (-not (Test-Path -LiteralPath (Join-Path $minizDir 'miniz.c') -PathType Leaf)) {
        $archive = Join-Path $tmp 'miniz-3.0.2.zip'
        Get-Pinned 'https://codeload.github.com/richgel999/miniz/zip/refs/tags/3.0.2' $archive '1b4fac7144a64d8d26c4642c25bd5b237599071eaf7c12fc6eaff294af31e931'
        $stage = Join-Path $tmp 'miniz-3.0.2'
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
        Expand-Archive -LiteralPath $archive -DestinationPath $stage -Force
        $src = Get-ChildItem -LiteralPath $stage -Directory | Select-Object -First 1
        New-Item -ItemType Directory -Force -Path $minizDir | Out-Null
        Copy-Item -Path (Join-Path $src.FullName 'miniz*.c') -Destination $minizDir -Force
        Copy-Item -Path (Join-Path $src.FullName 'miniz*.h') -Destination $minizDir -Force
    }
    Copy-Item -LiteralPath (Join-Path $glue 'miniz_export.h') -Destination (Join-Path $minizDir 'miniz_export.h') -Force
    Write-Output "vendor: lua54 and miniz ready under $vendor"
}

function Trim-Catalog {
    param([string]$Source, [string]$Destination)
    $catalog = [IO.File]::ReadAllText($Source, [Text.Encoding]::UTF8).TrimStart([char]0xFEFF) | ConvertFrom-Json
    foreach ($key in @('imageErrors', 'counts', 'propertyTypes')) { $catalog.PSObject.Properties.Remove($key) }
    $items = [ordered]@{}
    if ($null -ne $catalog.items) {
        foreach ($property in $catalog.items.PSObject.Properties) {
            $trimmed = [ordered]@{}
            foreach ($key in @('SlotType', 'Requirement', 'SecondaryProperties')) {
                $value = $property.Value.$key
                if ($null -ne $value) { $trimmed[$key] = $value }
            }
            $items[$property.Name] = $trimmed
        }
    }
    $catalog.items = $items
    [IO.File]::WriteAllText($Destination, ($catalog | ConvertTo-Json -Depth 100 -Compress), [Text.UTF8Encoding]::new($false))
}

function Sync-BuildProfile {
    param([string]$Root)
$registryPath = Get-DarkerLabConfigPath -Root $Root -Name game
$registry = [IO.File]::ReadAllText($registryPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
$components = (Read-DarkerLabConfig -Root $Root -Name software).components
if (-not $components.gui.dll -or -not $components.core.dll) {
    throw 'software.json components.gui/core missing'
}

$header = @(
    '#pragma once',
    '#include <cstdint>',
    '#include <cstring>',
    '',
    '// GENERATED from src/mod/adapt/game.json by build.ps1.',
    '// Edit the registry, then run the generator; do not hand-edit this table.',
    'struct DarkerLabNativeBuildProfile {',
    '    const char* gameVersion;',
    '    const char* exeSha256;',
    '    std::uintptr_t gameInfoGetterRva;',
    '    std::uintptr_t gameInfoOffset;',
    '    std::uintptr_t monsterInitializeRva;',
    '    std::uintptr_t monsterAiStartRva;',
    '    std::uintptr_t playerClassGetterRva;',
    '    std::uintptr_t spatialAudioGroupRva;',
    '    std::uintptr_t spatialAudioMatchRva;',
    '    std::uintptr_t spatialAudioResolveRva;',
    '};',
    '',
    'static constexpr DarkerLabNativeBuildProfile kDarkerLabNativeBuilds[] = {'
)
foreach ($profile in @($registry.profiles)) {
    $native = $profile.native
    if ($null -eq $native) { continue }
    $spatialGroup = if ($null -ne $native.spatialAudioGroupRva) { $native.spatialAudioGroupRva } else { '0' }
    $spatialMatch = if ($null -ne $native.spatialAudioMatchRva) { $native.spatialAudioMatchRva } else { '0' }
    $spatialResolve = if ($null -ne $native.spatialAudioResolveRva) { $native.spatialAudioResolveRva } else { '0' }
    $header += ('    {{"{0}", "{1}", {2}, {3}, {4}, {5}, {6}, {7}, {8}, {9}}},' -f $profile.gameVersion, $profile.gameExeSha256,
        $native.gameInfoGetterRva, $native.gameInfoFieldOffset, $native.monsterInitializeRva,
        $native.monsterAiStartRva, $native.playerClassGetterRva, $spatialGroup, $spatialMatch, $spatialResolve)
}
$header += @(
    '};',
    '',
    'inline const DarkerLabNativeBuildProfile* DarkerLabFindBuild(const char* sha256) {',
    '    if (!sha256) return nullptr;',
    '    for (const auto& profile : kDarkerLabNativeBuilds)',
    '        if (std::strcmp(sha256, profile.exeSha256) == 0) return &profile;',
    '    return nullptr;',
    '}',
    ''
)
New-Item -ItemType Directory -Path (Join-Path $Root 'src\build\output\native') -Force|Out-Null
[IO.File]::WriteAllText((Join-Path $Root 'src\build\output\native\build_profiles.h'), ($header -join "`n"), [Text.UTF8Encoding]::new($false))
Write-Output 'synced build\output\native\build_profiles.h'

}

function Resolve-VsInstance {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $query = @('-latest','-products','*','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64')
    $path = ''
    $version = ''
    if (Test-Path -LiteralPath $vswhere -PathType Leaf) {
        $path = @(& $vswhere @query -property installationPath | Select-Object -First 1)
        $version = @(& $vswhere @query -property installationVersion | Select-Object -First 1)
    }
    $source = 'vswhere'
    if ([string]::IsNullOrWhiteSpace($path) -and -not [string]::IsNullOrWhiteSpace($env:DARKERLAB_VS_PATH)) {
        $path = $env:DARKERLAB_VS_PATH
        $version = $env:DARKERLAB_VS_VERSION
        $source = 'env'
    }
    return [pscustomobject]@{ Path = $path; Version = $version; Source = $source }
}

function Build-NativeTargets {
    param(
        [Parameter(Mandatory=$true)][string]$Root,
        [Parameter(Mandatory=$true)][object]$Components
    )
    $nativeDir = Join-Path $Root 'src\build\output\native'
    $policyDir = Join-Path $Root 'src\build\output\network-policy'
    New-Item -ItemType Directory -Path $nativeDir,$policyDir -Force|Out-Null

    $vsInstance = Resolve-VsInstance
    $vsRoot = $vsInstance.Path
    if ([string]::IsNullOrWhiteSpace($vsRoot)) { throw 'Visual Studio installation not found' }
    $vcvars = Join-Path $vsRoot 'VC\Auxiliary\Build\vcvars64.bat'
    if (-not (Test-Path -LiteralPath $vcvars -PathType Leaf)) { throw "vcvars64.bat not found: $vcvars" }

    $targets = @(
        [pscustomobject]@{
            Name='gui';
            Sources=@('src\mod\native\gui.cpp','src\build\vendor\onelua.c');
            Includes=@('src\build\cache\vendor','src\build\cache\vendor\lua54');
            Output=(Join-Path $nativeDir 'gui.dll');
            Dll=$true; Extra=@('/D', ('DARKERLAB_GUI_VERSION={0}' -f [string]$Components.gui.version), '/DMAKE_LIB');
            Libs=@('user32.lib','advapi32.lib')
        },
        [pscustomobject]@{
            Name='training_core'; Sources=@('src\mod\native\training_core.cpp','src\build\vendor\onelua.c'); Includes=@('src\build\cache\vendor','src\build\cache\vendor\lua54'); Output=(Join-Path $nativeDir 'training_core.dll');
            Dll=$true; Extra=@('/D', 'DARKERLAB_MONSTER_V3', '/DMAKE_LIB'); Libs=@()
        },
        [pscustomobject]@{
            Name='network_policy'; Source='src\mod\native\network_policy.cpp'; Output=(Join-Path $policyDir 'network_policy.exe');
            Dll=$false; Extra=@(); Libs=@('Fwpuclnt.lib','Ws2_32.lib','Rpcrt4.lib','Advapi32.lib')
        }

    )

    $includeGenerated = Join-Path $Root 'src\build\output\native'
    foreach ($target in $targets) {
        $sources = if ($target.Sources) { @($target.Sources) } else { @($target.Source) }
        $sourceList = @($sources | ForEach-Object { Join-Path $Root $_ })
        if (@($sourceList | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }).Count -gt 0) {
            throw "Native source missing: $($sourceList -join ', ')"
        }
        $import = [IO.Path]::ChangeExtension($target.Output, '.lib')
        $objectDir = Join-Path $nativeDir ($target.Name + '-obj')
        New-Item -ItemType Directory -Path $objectDir -Force | Out-Null
        $common = @('/nologo','/c','/std:c++17','/O2','/EHa','/utf-8','/W3','/D_CRT_SECURE_NO_WARNINGS',
            ('/I"' + $includeGenerated + '"'),('/I"' + $nativeDir + '"'))
        foreach ($include in @($target.Includes)) {
            if ([string]::IsNullOrWhiteSpace($include)) { continue }
            $common += ('/I"' + (Join-Path $Root $include) + '"')
        }
        $common += @($target.Extra | Where-Object { $_ -ne $null })
        $objects = @()
        foreach ($source in $sourceList) {
            $object = Join-Path $objectDir ([IO.Path]::GetFileNameWithoutExtension($source) + '.obj')
            $compileArgs = $common + @(('"' + $source + '"'), ('/Fo:"' + $object + '"'))
            $cmd = ('call "{0}" >nul && cl {1}' -f $vcvars, ($compileArgs -join ' '))
            Write-Output ('native: ' + $target.Name + ' <- ' + [IO.Path]::GetFileName($source))
            & cmd.exe /d /s /c $cmd
            if ($LASTEXITCODE -ne 0) { throw "Native compile failed ($LASTEXITCODE): $source" }
            if (-not (Test-Path -LiteralPath $object -PathType Leaf)) { throw "Object missing: $object" }
            $objects += ('"' + $object + '"')
        }
        $linkArgs = @('/nologo') + $objects
        if ($target.Dll) {
            $linkArgs += @('/LD', '/link', ('/OUT:"' + $target.Output + '"'), ('/IMPLIB:"' + $import + '"'))
        } else {
            $linkArgs += @(('/Fe:"' + $target.Output + '"'), '/link')
        }
        $linkArgs += @($target.Libs | Where-Object { $_ -ne $null })
        $cmd = ('call "{0}" >nul && cl {1}' -f $vcvars, ($linkArgs -join ' '))
        Write-Output ('native: link ' + $target.Name)
        & cmd.exe /d /s /c $cmd
        if ($LASTEXITCODE -ne 0) { throw "Native link failed ($LASTEXITCODE): $($target.Output)" }
        if (-not (Test-Path -LiteralPath $target.Output -PathType Leaf)) { throw "Native output missing: $($target.Output)" }
    }

    # The game imports dwmapi.dll before UE4SS can see engine CDOs. Build a
    # forwarding proxy that loads UE4SS after a short, configurable delay.
    $proxyDir = Join-Path $Root 'src\mod\native\dwmapi_proxy'
    $proxySource = Join-Path $proxyDir 'dwmapi_proxy.cpp'
    $proxyDef = Join-Path $proxyDir 'dwmapi_proxy.def'
    $origDef = Join-Path $proxyDir 'dwmapi_orig.def'
    $proxyOutput = Join-Path $nativeDir 'dwmapi.dll'
    $origImport = Join-Path $nativeDir 'dwmapi_orig.lib'
    foreach ($path in @($proxySource, $proxyDef, $origDef)) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "UE4SS proxy input missing: $path" }
    }
    $libCmd = ('call "{0}" >nul && lib /nologo /MACHINE:X64 /def:"{1}" /out:"{2}"' -f $vcvars, $origDef, $origImport)
    & cmd.exe /d /s /c $libCmd
    if ($LASTEXITCODE -ne 0) { throw "UE4SS proxy import library failed ($LASTEXITCODE)" }
    $proxyCmd = ('call "{0}" >nul && cl /nologo /LD /O2 /EHsc /utf-8 "{1}" /Fo:"{6}" /link /Brepro /DEF:"{2}" /OUT:"{3}" /IMPLIB:"{4}" "{5}" user32.lib' -f $vcvars, $proxySource, $proxyDef, $proxyOutput, (Join-Path $nativeDir 'dwmapi.lib'), $origImport, (Join-Path $nativeDir 'dwmapi_proxy.obj'))
    & cmd.exe /d /s /c $proxyCmd
    if ($LASTEXITCODE -ne 0) { throw "UE4SS delay proxy link failed ($LASTEXITCODE)" }
    if (-not (Test-Path -LiteralPath $proxyOutput -PathType Leaf)) { throw "UE4SS delay proxy output missing: $proxyOutput" }
}


function Resolve-QtSdk {
    param([string]$Root, [string]$Requested)
    $spec = (Read-DarkerLabConfig -Root $Root -Name software).toolchain
    $cacheRoot = Join-Path $Root 'src\build\cache\qt'
    $pinnedQt = Join-Path (Join-Path $cacheRoot $spec.qt.version) ([string]$spec.qt.architecture)
    $candidates = @($Requested, $env:QT_ROOT, $env:QT6_ROOT, (Join-Path $Root 'src\build\cache\qt'), $pinnedQt)
    $sdk = $null
    foreach ($candidate in $candidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        if (Test-Path -LiteralPath (Join-Path $candidate 'bin\Qt6Core.dll') -PathType Leaf) { $sdk = [IO.Path]::GetFullPath($candidate); break }
    }
    if (-not $sdk) { $sdk = Install-QtSdk -Root $Root }
    $hash = (Get-FileHash -LiteralPath (Join-Path $sdk 'bin\Qt6Core.dll') -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($hash -ne [string]$spec.qt.coreSha256) { throw "Qt6Core.dll does not match pinned Qt $($spec.qt.version): $hash" }
    return $sdk
}

function Build-ScannerTargets {
    param([string]$Root)
    $spec = (Read-DarkerLabConfig -Root $Root -Name software).scanner
    $dependencies = [IO.File]::ReadAllText((Join-Path $Root $spec.dependencyManifest)) | ConvertFrom-Json
    if ([string]$dependencies.mapping.sha256 -ne [string]$spec.mappingSha256) { throw 'Scanner mapping hash disagrees between software.json and scanner-dependencies.json.' }
    $cache = Join-Path $Root 'src/build/cache/scanner'
    foreach ($file in $dependencies.parserFiles) {
        $input = Join-Path $cache ('parser/' + $file.name)
        if (-not (Test-Path -LiteralPath $input -PathType Leaf)) { throw "Pinned scanner dependency missing: $input" }
        if ((Get-FileHash -LiteralPath $input).Hash.ToLowerInvariant() -ne $file.sha256) { throw "Scanner dependency hash mismatch: $input" }
    }
    $mapping = Join-Path $cache ('mappings/' + $dependencies.mapping.name)
    if ((Get-FileHash -LiteralPath $mapping).Hash.ToLowerInvariant() -ne $spec.mappingSha256) { throw 'Scanner mapping hash mismatch' }
    $out = Join-Path $Root 'src/build/output/scanner'
    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force }
    $dotnet = Resolve-Dotnet -Root $Root
    & $dotnet publish (Join-Path $Root 'src/app/scanner/DarkerLabScanner.csproj') -c Release --self-contained false -o $out -p:NuGetAudit=false "-p:BaseIntermediateOutputPath=$(Join-Path $Root 'src/build/output/scanner-obj/')" "-p:MSBuildProjectExtensionsPath=$(Join-Path $Root 'src/build/output/scanner-obj/')" "-p:BaseOutputPath=$(Join-Path $Root 'src/build/output/scanner-bin/')"
    if ($LASTEXITCODE -ne 0) { throw 'Local scanner compilation failed' }
    Get-ChildItem -LiteralPath $out -Filter '*.pdb' -File -ErrorAction SilentlyContinue | Remove-Item -Force
    $runtime = Join-Path $cache 'dotnet'
    $runtimeVersion = [string]$spec.runtimeVersion
    $runtimeOut = Join-Path $out 'dotnet'
    if (-not (Test-Path -LiteralPath (Join-Path $runtime ('shared/Microsoft.NETCore.App/' + $runtimeVersion + '/System.Private.CoreLib.dll')))) { throw 'Pinned private scanner runtime is missing' }
    New-Item -ItemType Directory -Force -Path $runtimeOut,(Join-Path $out 'mappings') | Out-Null
    foreach ($name in @('dotnet.exe', 'LICENSE.txt', 'ThirdPartyNotices.txt')) {
        $source = Join-Path $runtime $name
        if (Test-Path -LiteralPath $source -PathType Leaf) { Copy-Item -LiteralPath $source -Destination (Join-Path $runtimeOut $name) -Force }
    }
    foreach ($relative in @(('host/fxr/' + $runtimeVersion), ('shared/Microsoft.NETCore.App/' + $runtimeVersion))) {
        $source = Join-Path $runtime $relative
        $target = Join-Path $runtimeOut $relative
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $target) | Out-Null
        Copy-Item -LiteralPath $source -Destination $target -Recurse -Force
    }
    Copy-Item -LiteralPath $mapping -Destination (Join-Path $Root $spec.mappings) -Force
    Copy-Item -LiteralPath (Join-Path $cache 'parser/LICENSE'),(Join-Path $cache 'parser/NOTICE') -Destination $out -Force
    & (Join-Path $out 'dotnet/dotnet.exe') (Join-Path $out 'DarkerLabScanner.dll') --prepare-monsters $Root
    if ($LASTEXITCODE -ne 0) { throw 'Monster portrait thumbnail generation failed' }
    & (Join-Path $out 'dotnet/dotnet.exe') (Join-Path $out 'DarkerLabScanner.dll') --prepare-web $Root
    if ($LASTEXITCODE -ne 0) { throw 'Web art preparation failed' }
}

function Build-LauncherTargets {
    param([string]$Root, [string]$QtRoot, [switch]$Tests)
    $sdk = Resolve-QtSdk $Root $QtRoot
    $vsInstance = Resolve-VsInstance
    $vs = $vsInstance.Path
    $vsVersion = $vsInstance.Version
    if ([string]::IsNullOrWhiteSpace($vs)) { throw 'Visual Studio C++ x64 tools not found.' }
    $vsMajor = 0
    if (-not [int]::TryParse(([string]$vsVersion).Split('.')[0], [ref]$vsMajor)) { throw "Could not parse Visual Studio version: $vsVersion" }
    $generator = switch ($vsMajor) {
        17 { 'Visual Studio 17 2022' }
        18 { 'Visual Studio 18 2026' }
        default { throw "Unsupported Visual Studio major version: $vsVersion" }
    }
    $cmakeCommand = Get-Command cmake.exe -ErrorAction SilentlyContinue
    $cmake = if ($cmakeCommand) { $cmakeCommand.Source } else { Join-Path $vs 'Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe' }
    if (-not (Test-Path -LiteralPath $cmake -PathType Leaf)) { throw 'CMake 3.24+ is required (Visual Studio CMake component or PATH).' }
    if ($vsMajor -ge 18) {
        $cmakeVersion = (& $cmake --version | Select-Object -First 1)
        if ($cmakeVersion -notmatch 'version (\d+)\.(\d+)') { throw "Could not parse CMake version: $cmakeVersion" }
        $cmakeMajor = [int]$Matches[1]
        $cmakeMinor = [int]$Matches[2]
        if ($cmakeMajor -lt 4 -or ($cmakeMajor -eq 4 -and $cmakeMinor -lt 2)) { throw "CMake 4.2+ is required for Visual Studio 2026: $cmakeVersion" }
    }
    $directory = if ($Tests) { 'core' } else { 'webview' }
    $out = Join-Path $Root "src\build\output\$directory"
    $source = if ($Tests) { Join-Path $Root 'src\app\launcher\core' } else { Join-Path $Root 'src\app\launcher\webview\native' }
    $extra = @()
    if ($vsInstance.Source -eq 'env' -and -not [string]::IsNullOrWhiteSpace($vsVersion)) { $extra += "-DCMAKE_GENERATOR_INSTANCE=$vs,version=$vsVersion" }
    if (-not $Tests) {
        $webSdk = Resolve-WebView2Sdk -Root $Root
        $extra += "-DWEBVIEW2_SDK=$webSdk"
    }
    $testFlag = if ($Tests) { 'ON' } else { 'OFF' }
    & $cmake -S $source -B $out -G $generator -A x64 "-DCMAKE_PREFIX_PATH=$sdk" "-DBUILD_TESTING=$testFlag" @extra | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Launcher CMake configure failed: $LASTEXITCODE" }
    & $cmake --build $out --config Release --parallel | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "Launcher build failed: $LASTEXITCODE" }
    if ($Tests) {
        $ctest = Join-Path (Split-Path -Parent $cmake) 'ctest.exe'
        $oldPath = $env:PATH
        try {
            $env:PATH = (Join-Path $sdk 'bin') + ';' + $oldPath
            & $ctest --test-dir $out -C Release --output-on-failure | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "Launcher core tests failed: $LASTEXITCODE" }
        } finally { $env:PATH = $oldPath }
    }
    return [pscustomobject]@{ Sdk = $sdk; Bin = (Join-Path $out 'Release') }
}

function Copy-WebViewResources {
    param([string]$Root, [string]$Destination, [switch]$AllowMissingArt)
    $web = Join-Path $Destination 'webview'
    New-Item -ItemType Directory -Force -Path $web | Out-Null
    foreach ($file in @('index.html','app.js','styles.css')) {
        Copy-Item -LiteralPath (Join-Path $Root "src/app/launcher/webview/$file") -Destination (Join-Path $web $file) -Force
    }
    $configTarget = Join-Path $Destination 'src/build/config'
    New-Item -ItemType Directory -Force -Path $configTarget | Out-Null
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Root 'src/build/config') -File -Filter '*.json') {
        Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $configTarget $file.Name) -Force
    }
    $adaptTarget = Join-Path $Destination 'src/mod/adapt'
    New-Item -ItemType Directory -Force -Path $adaptTarget | Out-Null
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $Root 'src/mod/adapt') -File) {
        Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $adaptTarget $file.Name) -Force
    }
    $imageRoot = Join-Path $Root 'src/build/output/web-art'
    if (-not (Test-Path -LiteralPath $imageRoot -PathType Container)) {
        if ($AllowMissingArt) {
            Write-Output "web-art output missing; the development host starts without embedded art: $imageRoot"
            return
        }
        throw "web-art output missing: $imageRoot"
    }
    $art = [ordered]@{}
    foreach ($file in Get-ChildItem -LiteralPath $imageRoot -File) {
        $mime = switch ($file.Extension.ToLowerInvariant()) { '.png' { 'image/png' } '.webp' { 'image/webp' } '.svg' { 'image/svg+xml' } default { 'application/octet-stream' } }
        $art[$file.Name] = 'data:' + $mime + ';base64,' + [Convert]::ToBase64String([IO.File]::ReadAllBytes($file.FullName))
    }
    $artJson = $art | ConvertTo-Json -Compress
    $appPath = Join-Path $web 'app.js'
    $appText = [IO.File]::ReadAllText($appPath)
    [IO.File]::WriteAllText($appPath, 'window.DARKERLAB_ART = ' + $artJson + ';' + [Environment]::NewLine + $appText, [Text.UTF8Encoding]::new($false))
    $artCss = ':root{--art-weapon-group-frame:url("' + $art['weapon-group-frame.webp'] + '");--art-pattern:url("' + $art['pattern.webp'] + '");--art-slot-frame:url("' + $art['slot-frame.svg'] + '");}'
    $stylePath = Join-Path $web 'styles.css'
    $styleText = [IO.File]::ReadAllText($stylePath)
    [IO.File]::WriteAllText($stylePath, $styleText + [Environment]::NewLine + $artCss, [Text.UTF8Encoding]::new($false))
}

function Deploy-WebViewRuntime {
    param([string]$Sdk,[string]$Destination)
    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & (Join-Path $Sdk 'bin\windeployqt.exe') --release --compiler-runtime --no-translations --no-opengl-sw (Join-Path $Destination 'DarkerLabLauncher.exe') 2>&1 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "WebView2 backend runtime deployment failed: $LASTEXITCODE" }
    } finally { $ErrorActionPreference = $previousErrorAction }
}

function Publish-ReleaseOutputs {
    param(
        [string]$Release,
        [string]$LauncherName,
        [string]$LauncherPrefix,
        [string]$Distribution,
        [string]$TestPayload = '',
        [switch]$KeepOld
    )

    $releaseItem = Get-Item -LiteralPath $Release -Force
    if (-not $releaseItem.PSIsContainer -or ($releaseItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Output must be a regular directory: $Release"
    }
    $lockName = '.launcher-publish.lock'
    $publishLock = [IO.FileStream]::new((Join-Path $Release $lockName), [IO.FileMode]::CreateNew,
        [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::DeleteOnClose)
    $pending = $null
    $keepPending = $false
    try {
        $workspaceEntries = @('backup','runtime','src','user','game','config.json','manifest.json','payload-feed.json')
        $testPayloadName = 'launcher-payload-test.zip'
        $oldReleases = @(foreach ($entry in Get-ChildItem -LiteralPath $Release -Force) {
            if ($entry.Name -ieq $lockName) { continue }
            if (-not $TestPayload -and $entry.Name -in $workspaceEntries) { continue }
            if ($entry.PSIsContainer -or ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "Unexpected output entry: $($entry.Name)"
            }
            if ($entry.Name -ieq $LauncherName -or ($TestPayload -and $entry.Name -ieq $testPayloadName)) { continue }
            if ($TestPayload -or -not $entry.Name.StartsWith($LauncherPrefix, [StringComparison]::OrdinalIgnoreCase) -or $entry.Extension -ine '.exe') {
                throw "Unexpected output file: $($entry.Name)"
            }
            $entry
        })

        # All final moves and replacements stay on the destination volume.
        $pending = Join-Path $Release ('.launcher-publish-' + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $pending | Out-Null
        $artifacts = @([pscustomobject]@{ Name = $LauncherName; Source = $Distribution; InstalledNew = $false })
        if ($TestPayload) {
            $artifacts += [pscustomobject]@{ Name = $testPayloadName; Source = $TestPayload; InstalledNew = $false }
        }
        foreach ($artifact in $artifacts) {
            [IO.File]::Move($artifact.Source, (Join-Path $pending $artifact.Name))
        }

        try {
            foreach ($artifact in $artifacts) {
                $target = Join-Path $Release $artifact.Name
                $staged = Join-Path $pending $artifact.Name
                if ([IO.File]::Exists($target)) {
                    [IO.File]::Replace($staged, $target, ($staged + '.previous'))
                } else {
                    [IO.File]::Move($staged, $target)
                    $artifact.InstalledNew = $true
                }
            }
        } catch {
            $publishError = $_
            $failedTarget = $target
            $rollbackErrors = @(for ($i = $artifacts.Count - 1; $i -ge 0; $i--) {
                $artifact = $artifacts[$i]
                $target = Join-Path $Release $artifact.Name
                $backup = Join-Path $pending ($artifact.Name + '.previous')
                try {
                    # A failed Replace can also leave a backup; inspect it before undoing the earlier write.
                    if ([IO.File]::Exists($backup)) {
                        if ([IO.File]::Exists($target)) { [IO.File]::Replace($backup, $target, [NullString]::Value) }
                        else { [IO.File]::Move($backup, $target) }
                    } elseif ($artifact.InstalledNew) {
                        [IO.File]::Delete($target)
                    }
                } catch {
                    "${target}: $($_.Exception.Message)"
                }
            })
            if ($rollbackErrors.Count) {
                $keepPending = $true
                throw "Could not publish '$failedTarget': $($publishError.Exception.Message). Rollback incomplete: $($rollbackErrors -join '; '). Recovery files: $pending"
            }
            throw "Could not publish '$failedTarget': $($publishError.Exception.Message)"
        }

        if (-not $KeepOld) {
            foreach ($entry in $oldReleases) {
                try { Remove-Item -LiteralPath $entry.FullName -Force }
                catch { throw "Release committed, but could not remove old release '$($entry.FullName)': $($_.Exception.Message)" }
            }
        }
    } finally {
        try {
            if ($pending -and -not $keepPending) { Remove-Item -LiteralPath $pending -Recurse -Force }
        } finally { $publishLock.Dispose() }
    }
}

function Build-Release {
    param([string]$Root, [string]$OutputDirectory='')
$Root=[IO.Path]::GetFullPath($Root)
$manifestPath=Get-DarkerLabConfigPath -Root $Root -Name software
$profilePath=Get-DarkerLabConfigPath -Root $Root -Name game
$defaultRelease=Join-Path $Root 'release'
$release=if([string]::IsNullOrWhiteSpace($OutputDirectory)){[IO.Path]::GetFullPath($defaultRelease)}else{[IO.Path]::GetFullPath($OutputDirectory)}
$outputRoot=[IO.Path]::GetFullPath((Join-Path $Root 'src\build\tmp')).TrimEnd('\')+'\'
if($release -ne [IO.Path]::GetFullPath($defaultRelease) -and -not $release.StartsWith($outputRoot,[StringComparison]::OrdinalIgnoreCase)){throw "Custom launcher output must be under src/build/tmp: $release"}
$stage=Join-Path $Root ('src\build\tmp\launcher-build-' + [Guid]::NewGuid().ToString('N'))
$packageInputRoot=Join-Path $Root 'src\build\cache\package-inputs'
$exportTestPayload=-not [string]::IsNullOrWhiteSpace($OutputDirectory)

function Read-Utf8Text([string]$Path) {
    return [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
}
function Read-Utf8Json([string]$Path) {
    return (Read-Utf8Text $Path | ConvertFrom-Json)
}

function Remove-TaskPath([string]$Path,[string]$Parent){
    $full=[IO.Path]::GetFullPath($Path);$parent=[IO.Path]::GetFullPath($Parent).TrimEnd('\')+'\'
    if(-not $full.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase)){throw "Refusing cleanup outside task directory: $full"}
    if(Test-Path -LiteralPath $full){Remove-Item -LiteralPath $full -Recurse -Force}
}
function Add-PayloadFile([string]$Source,[string]$Relative,[string]$PayloadRoot){
    if([IO.Path]::IsPathRooted($Relative) -or @($Relative -split '[/\\]' | Where-Object {$_ -eq '..'}).Count -gt 0){throw "Unsafe package path: $Relative"}
    $scannerSpec = (Read-DarkerLabConfig -Root $Root -Name software).scanner
    $parserMapping = $Relative -eq [string]$scannerSpec.mappings
    if ($Relative -match '(?i)(?:^|/)DungeonCrawler\.exe$|\.(?:pak|ucas|utoc|uasset|umap|usmap)$' -and -not $parserMapping) { throw "Original game assets cannot be distributed: $Relative" }
    if ($parserMapping -and (Get-FileHash -LiteralPath $Source).Hash.ToLowerInvariant() -ne [string]$scannerSpec.mappingSha256) { throw 'Scanner reflection metadata hash mismatch' }
    if ((Get-Item -LiteralPath $Source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse package input rejected: $Source" }
    if(-not(Test-Path -LiteralPath $Source -PathType Leaf)){throw "Required package input missing: $Source"}
    $target=Join-Path $PayloadRoot ($Relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
    New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force|Out-Null
    Copy-Item -LiteralPath $Source -Destination $target -Force
}
function Resolve-VcRedist([string]$Root){
    $candidates=@(
        (Join-Path $Root 'runtime\VC_redist.x64.exe'),
        (Join-Path $Root 'src\build\cache\package-inputs\runtime\VC_redist.x64.exe')
    )
    $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if(Test-Path -LiteralPath $vswhere -PathType Leaf){
        $vsRoot=@(& $vswhere -latest -products * -property installationPath|Select-Object -First 1)
        if(-not [string]::IsNullOrWhiteSpace($vsRoot)){
            $redist=Join-Path $vsRoot 'VC\Redist\MSVC'
            if(Test-Path -LiteralPath $redist -PathType Container){
                $found=Get-ChildItem -LiteralPath $redist -Recurse -Filter 'vc_redist.x64.exe' -File -ErrorAction SilentlyContinue|
                    Sort-Object LastWriteTimeUtc -Descending|Select-Object -First 1
                if($found){$candidates+=$found.FullName}
            }
        }
    }
    foreach($candidate in $candidates){
        if(Test-Path -LiteralPath $candidate -PathType Leaf){return (Resolve-Path -LiteralPath $candidate).Path}
    }
    $download=Join-Path $Root 'src\build\cache\package-inputs\runtime\VC_redist.x64.exe'
    New-Item -ItemType Directory -Path (Split-Path -Parent $download) -Force|Out-Null
    Write-Output 'VC_redist.x64.exe not found locally; downloading from Microsoft...'
    Invoke-WebRequest -Uri 'https://aka.ms/vs/17/release/vc_redist.x64.exe' -OutFile $download -UseBasicParsing
    if(-not(Test-Path -LiteralPath $download -PathType Leaf)){throw 'VC_redist.x64.exe download failed'}
    return (Resolve-Path -LiteralPath $download).Path
}

if(-not(Test-Path -LiteralPath $manifestPath)){throw "Release manifest missing: $manifestPath"}
if(-not(Test-Path -LiteralPath $profilePath)){throw "Game build profile registry missing: $profilePath"}
Sync-BuildProfile -Root $Root
Assert-BuildEnvironment -Root $Root -FromScratch
$manifest=Read-DarkerLabRelease -Root $Root
$productName=[string]$manifest.productName
if([string]::IsNullOrWhiteSpace($productName)){throw 'software.json productName is missing'}
$launcherPrefix=$productName+'v'
$finalExe=Join-Path $release ($launcherPrefix+$manifest.version+'.exe')
$registry=Read-Utf8Json $profilePath
$components=(Read-DarkerLabConfig -Root $Root -Name software).components
if(-not $components.gui.dll -or -not $components.core.dll){throw 'software.json components.gui/core missing'}
$luaSource=Join-Path $Root 'src\mod\lua'
function Lua-Source([string]$name){
    foreach($folder in @('core','training')){
        $candidate=Join-Path (Join-Path $luaSource $folder) $name
        if(Test-Path -LiteralPath $candidate -PathType Leaf){return $candidate}
    }
    return (Join-Path $luaSource $name)
}
$sourceProfileId=[string]$registry.active.sourceProfileId
if([string]::IsNullOrWhiteSpace($sourceProfileId)){throw 'game.json missing active.sourceProfileId'}
$profile=@($registry.profiles|Where-Object{$_.status -eq 'supported' -and $_.id -eq $sourceProfileId}|Select-Object -First 1)
if($profile.Count -ne 1){throw "Active source profile missing or ambiguous: $sourceProfileId"}
$profile=$profile[0]
$mainMod=Join-Path $luaSource 'training\main.lua'
if(-not(Test-Path -LiteralPath $mainMod)){throw "TrainingCamp entrypoint missing: $mainMod"}
$modText=Read-Utf8Text $mainMod
$mainIncludes=[regex]::Matches($modText,'dofile\(MOD_DIR\s*\.\.\s*["'']scripts/([\w.-]+\.lua)["'']\)')|ForEach-Object{$_.Groups[1].Value}|Sort-Object -Unique
$gameScriptPrefix='DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/scripts/'
$gameScripts=@($manifest.files|Where-Object{$_.StartsWith($gameScriptPrefix,[StringComparison]::OrdinalIgnoreCase)}|ForEach-Object{[IO.Path]::GetFileName($_)})
foreach($name in $mainIncludes){if(-not($gameScripts -contains $name)){throw "Release manifest omits a main.lua dependency: $name"}}
$manifestPatch=@($profile.trainingPatch)
if($manifestPatch.Count -ne 1){throw "Selected build profile must contain exactly one independent-NoAC trainingPatch: $($profile.id)"}
$patch=$profile.trainingPatch
if($patch.beforeSha256 -ne $profile.gameExeSha256 -or $patch.beforeSha256 -eq $patch.afterSha256){throw "Selected trainingPatch does not transform the selected source EXE into a distinct exact NoAC build: $($profile.id)"}
$ironPatch=@($profile.ironShieldPatch)
if($ironPatch.Count -ne 1){throw "Selected build profile must contain exactly one IronShield patch: $($profile.id)"}
$ironPatch=$ironPatch[0]
if($ironPatch.beforeSha256 -ne $patch.afterSha256 -or $ironPatch.beforeSha256 -eq $ironPatch.afterSha256){throw "IronShield patch does not chain from the training patch: $($profile.id)"}
$finalProfiles=@($registry.profiles|Where-Object{$_.status -eq 'supported' -and $_.gameExeSha256 -eq $ironPatch.afterSha256})
if($finalProfiles.Count -ne 1){throw "Final patched EXE profile is missing or ambiguous: $($ironPatch.afterSha256)"}
$finalProfile=$finalProfiles[0]
if($finalProfile.gameVersion -ne $profile.gameVersion){throw "NoAC patch chain crosses game builds: $($profile.gameVersion) -> $($finalProfile.gameVersion)"}
$packagePaths=@($manifest.files)+@($manifest.generatedFiles|ForEach-Object{$_.path})
foreach($name in $gameScripts){if(-not($packagePaths -contains ($gameScriptPrefix+$name))){throw "Game mod script is not in the explicit release file list: $name"}}
foreach($name in $gameScripts){if(-not(Test-Path -LiteralPath (Lua-Source $name) -PathType Leaf)){throw "Official Lua module is missing from source: $name"}}
$dllRefs=[regex]::Matches((($gameScripts|ForEach-Object{Read-Utf8Text (Lua-Source $_)}) -join "`n"),'package\.loadlib\([^\n]*?["'']([\w.-]+\.dll)["'']')|ForEach-Object{$_.Groups[1].Value}|Sort-Object -Unique
foreach($dll in $dllRefs){if(-not(@($manifest.files|Where-Object{$_ -like "*/$dll"}).Count)){throw "Release manifest omits a Lua native dependency: $dll"}}
$nativeOutput=Join-Path $Root 'src\build\output\native'
$policyOutput=Join-Path $Root 'src\build\output\network-policy'
New-Item -ItemType Directory -Path $nativeOutput,$policyOutput -Force|Out-Null
Build-NativeTargets -Root $Root -Components $components
New-Item -ItemType Directory -Path $release -Force|Out-Null
try {
New-Item -ItemType Directory -Path $stage | Out-Null
Build-ScannerTargets -Root $Root
New-Item -ItemType Directory -Path (Join-Path $stage 'payload') -Force|Out-Null
$payload=Join-Path $stage 'payload'
$catalogDir=Join-Path $Root ('src\build\cache\catalog\profiles\' + $finalProfile.gameVersion + '\scanner')
$dataStage=Join-Path $stage 'data-pack'
New-Item -ItemType Directory -Path $dataStage | Out-Null
foreach($lang in @('zh','en')){
    $catalogFile=Join-Path $catalogDir ("catalog-$lang.json")
    if(-not (Test-Path -LiteralPath $catalogFile -PathType Leaf)) { throw "Prebuilt catalog missing: $catalogFile" }
    $catalogTarget=Join-Path $dataStage ("catalog-$lang.json")
    Copy-Item -LiteralPath $catalogFile -Destination $catalogTarget -Force
    $catalogText=[IO.File]::ReadAllText($catalogTarget)
    $catalogText=[regex]::Replace($catalogText,'(runtime/offline/item-icons/[0-9a-fA-F]+/[0-9a-fA-F]+)\.png','$1.webp')
    [IO.File]::WriteAllText($catalogTarget,$catalogText)
    Trim-Catalog -Source $catalogTarget -Destination $catalogTarget
}
$iconsStage=Join-Path $Root 'src\build\output\icon-pack'
$scannerHost=Join-Path $Root 'src\build\output\scanner\dotnet\dotnet.exe'
$scannerAssembly=Join-Path $Root 'src\build\output\scanner\DarkerLabScanner.dll'
& $scannerHost $scannerAssembly --prepare-icons $Root
if($LASTEXITCODE -ne 0){throw 'Icon pack generation failed'}
foreach($folder in @('item-icons','monster-thumbnails')){
    $source=Join-Path $iconsStage $folder
    if(-not (Test-Path -LiteralPath $source -PathType Container)){throw "Icon folder missing: $source"}
    Copy-Item -LiteralPath $source -Destination (Join-Path $dataStage $folder) -Recurse -Force
}
$dataZip=Join-Path $stage 'data.zip'
New-CanonicalZip -Root $dataStage -Destination $dataZip -Files @(Get-ChildItem -LiteralPath $dataStage -Recurse -File | Sort-Object FullName)


$vendoredGameRoot=Join-Path $Root 'src\build\cache\package-inputs\game-copy'
try{$gameSourceRootFull=[IO.Path]::GetFullPath((Resolve-DarkerLabGameRoot -Root $Root)).TrimEnd('\')}
catch{$gameSourceRootFull=[IO.Path]::GetFullPath($vendoredGameRoot).TrimEnd('\')}
if(-not (Test-Path -LiteralPath (Join-Path $gameSourceRootFull 'Tavern.exe') -PathType Leaf) -and -not (Test-Path -LiteralPath (Join-Path $gameSourceRootFull 'DungeonCrawler\Binaries\Win64\ue4ss\UE4SS.dll') -PathType Leaf)){throw "Game copy tree is missing Tavern.exe: $gameSourceRootFull"}
$cachedGameRoot=Join-Path $packageInputRoot 'game-copy'
function Game-Source([string]$relative){
    $rootManaged=$relative.StartsWith('src/',[StringComparison]::OrdinalIgnoreCase) -or $relative.StartsWith('runtime/',[StringComparison]::OrdinalIgnoreCase)
    $candidate=if($rootManaged){Join-Path $Root $relative}else{Join-Path $gameSourceRootFull $relative}
    $full=[IO.Path]::GetFullPath($candidate)
    $allowed=if($rootManaged){$Root.TrimEnd('\')+'\'}else{$gameSourceRootFull+'\'}
    if(-not ($full+'\').StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw "Resolved source escapes its root: $relative -> $full"}
    return $full
}
function Game-Cache([string]$relative){
    $rootManaged=$relative.StartsWith('src/',[StringComparison]::OrdinalIgnoreCase) -or $relative.StartsWith('runtime/',[StringComparison]::OrdinalIgnoreCase)
    $candidate=if($rootManaged){Join-Path $packageInputRoot $relative}else{Join-Path $cachedGameRoot $relative}
    $full=[IO.Path]::GetFullPath($candidate)
    $allowed=[IO.Path]::GetFullPath($packageInputRoot).TrimEnd('\')+'\'
    if(-not ($full+'\').StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw "Resolved cache input escapes its root: $relative -> $full"}
    return $full
}
$vcRedist=$null
if($manifest.files -contains 'runtime/VC_redist.x64.exe'){$vcRedist=Resolve-VcRedist $Root}

    $payloadFiles=@($manifest.files)
    foreach($directory in @($manifest.directories | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })){
        $directory=[string]$directory
        $directorySource=Game-Source $directory
        if(-not(Test-Path -LiteralPath $directorySource -PathType Container)){throw "Release package directory missing: $directory"}
        $prefix=$directory.TrimEnd('/')
        foreach($file in @(Get-ChildItem -LiteralPath $directorySource -File -Recurse | Sort-Object FullName)){
            $relative=$prefix+'/'+$file.FullName.Substring($directorySource.Length).TrimStart('\','/').Replace('\','/')
            $payloadFiles+=$relative
        }
    }
    foreach($relative in $payloadFiles){
        $source=Game-Source $relative
        $cached=Game-Cache $relative
        if($relative -eq 'runtime/VC_redist.x64.exe'){$source=$vcRedist}
        if($relative -eq 'runtime/offline/data.zip'){$source=$dataZip}
        if(-not $relative.StartsWith('src/',[StringComparison]::OrdinalIgnoreCase) -and -not $relative.StartsWith('runtime/',[StringComparison]::OrdinalIgnoreCase) -and (Test-Path -LiteralPath $cached -PathType Leaf)){
            $source=$cached
        }
        if($relative.StartsWith($gameScriptPrefix,[StringComparison]::OrdinalIgnoreCase)){
            $source=Lua-Source ([IO.Path]::GetFileName($relative))
        }
        if($relative -eq 'DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.dll'){
            if(Test-Path -LiteralPath $cached -PathType Leaf){$source=$cached}
            elseif($profile.ue4ss.source){$source=Game-Source $profile.ue4ss.source}
        }
        if($relative -eq 'DungeonCrawler/Binaries/Win64/dwmapi.dll'){
            $source=Join-Path $nativeOutput 'dwmapi.dll'
        }
        Add-PayloadFile $source $relative $payload
    }


    foreach($generated in $manifest.generatedFiles){
        $relative=$generated.path
        $target=Join-Path $payload ($relative.Replace('/',[IO.Path]::DirectorySeparatorChar))
        New-Item -ItemType Directory -Path (Split-Path -Parent $target) -Force|Out-Null
        switch($generated.generator){
            'profile-static-construct-object-signature' {
                $signature=[string]$profile.ue4ss.staticConstructObjectSignature
                $content="function Register()`n    return `"$signature`"`nend`n`nfunction OnMatchFound(matchAddress)`n    return matchAddress`nend`n"
                $bytes=[Text.UTF8Encoding]::new($false).GetBytes($content)
                $sha=[Security.Cryptography.SHA256]::Create();$actual=([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-','').ToLowerInvariant();$sha.Dispose()
                $signatureDependency=@($finalProfile.integrityFiles|Where-Object{$_.path -eq $relative})|Select-Object -First 1
                if(-not $signatureDependency){throw "Profile has no integrity hash for generated UE4SS signature: $relative"}
                if($actual -ne $signatureDependency.sha256){throw "Generated UE4SS signature hash does not match profile: $actual"}
                [IO.File]::WriteAllBytes($target,$bytes)
            }
            'build-profile' {
                $lua = @(
                    '-- GENERATED from src/build/config/software.json by build.ps1.',
                    '-- Do not hand-edit this file.',
                    'return {',
                    ('  gui = "{0}",' -f $components.gui.dll),
                    ('  core = "{0}",' -f $components.core.dll),
                    '}',
                    ''
                )
                [IO.File]::WriteAllText($target, ($lua -join "`n"), [Text.UTF8Encoding]::new($false))
            }
            'profile-steam-app-id' {
                $bytes=[Text.Encoding]::ASCII.GetBytes([string]$profile.steamAppId)
                [IO.File]::WriteAllBytes($target,$bytes)
            }
            default {throw "Unknown generated package file type: $($generated.generator)"}
        }
    }

    foreach($dependency in $profile.integrityFiles){
        if($dependency.path -eq $manifest.gameExe){continue}
        $payloadPath=Join-Path $payload ($dependency.path.Replace('/',[IO.Path]::DirectorySeparatorChar))
        $sourcePath=Game-Source $dependency.path
        $checkPath=if(Test-Path -LiteralPath $payloadPath -PathType Leaf){$payloadPath}else{$sourcePath}
        if(-not(Test-Path -LiteralPath $checkPath -PathType Leaf)){throw "Build profile dependency missing from package inputs: $($dependency.path)"}
        $checkHash=(Get-FileHash -LiteralPath $checkPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if($checkHash -ne $dependency.sha256){throw "Build profile dependency hash mismatch: $($dependency.path) ($checkHash)"}
    }
    foreach($dependency in $finalProfile.integrityFiles){
        if($dependency.path -eq $manifest.gameExe){continue}
        $payloadPath=Join-Path $payload ($dependency.path.Replace('/',[IO.Path]::DirectorySeparatorChar))
        $sourcePath=Game-Source $dependency.path
        $checkPath=if(Test-Path -LiteralPath $payloadPath -PathType Leaf){$payloadPath}else{$sourcePath}
        if(-not(Test-Path -LiteralPath $checkPath -PathType Leaf)){throw "Final NoAC profile dependency missing from package inputs: $($dependency.path)"}
        $checkHash=(Get-FileHash -LiteralPath $checkPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if($checkHash -ne $dependency.sha256){throw "Final NoAC profile dependency hash mismatch: $($dependency.path) ($checkHash)"}
    }

    $payloadManifest=Write-PayloadManifest -Payload $payload -Version ([string]$manifest.version) -GameExe ([string]$manifest.gameExe) -GameExeSha256 ([string]$profile.gameExeSha256)
    $payloadFiles=$payloadManifest.files
    $gameFiles=$payloadManifest.gameFiles
    $launcherFiles=$payloadManifest.launcherFiles
    & (Join-Path $Root 'temp\tools\check-package.ps1') -Root $Root -Payload $payload
    if (-not $?) { throw 'Package check failed.' }
    $zip=Join-Path $stage 'payload.zip'
    New-CanonicalZip -Root $payload -Destination $zip -Files @(Get-ChildItem -LiteralPath $payload -File -Recurse | Sort-Object FullName)

    $launcher = Build-LauncherTargets -Root $Root -QtRoot $QtRoot | Where-Object { $_ -is [pscustomobject] -and $_.Sdk } | Select-Object -Last 1
    if (-not $launcher) { throw 'Launcher build did not return a deployment location.' }
    $app = Join-Path $stage 'app'
    New-Item -ItemType Directory -Path $app -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $launcher.Bin 'DarkerLabLauncher.exe') -Destination $app
    Deploy-WebViewRuntime -Sdk $launcher.Sdk -Destination $app
    Copy-WebViewResources -Root $Root -Destination $app
    Copy-Item -LiteralPath $zip -Destination (Join-Path $app 'payload.zip')
    foreach ($directory in @('assets')) {
        $source = Join-Path $Root "src/app/launcher/$directory"
        $destination = Join-Path $app $directory
        if ($directory -eq 'assets') { New-Item -ItemType Directory -Force -Path $destination | Out-Null; Get-ChildItem -LiteralPath $source -File | Where-Object { $_.Name -ne 'monsters.zip' } | Copy-Item -Destination $destination }
        else { Copy-Item -LiteralPath $source -Destination $destination -Recurse }
    }
    $packageFiles = @(Get-ChildItem -LiteralPath $app -File -Recurse | Sort-Object FullName | ForEach-Object {
        [ordered]@{path=$_.FullName.Substring($app.Length + 1).Replace('\','/');bytes=$_.Length;sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant()}
    })
    [IO.File]::WriteAllText((Join-Path $app 'package-index.json'), (@{schema=1;files=$packageFiles} | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
    $appZip = Join-Path $stage 'app.zip'
    New-CanonicalZip -Root $app -Destination $appZip -Files @(Get-ChildItem -LiteralPath $app -File -Recurse | Sort-Object FullName)
    $distribution = Join-Path $stage ([IO.Path]::GetFileName($finalExe))
    New-SingleFileExe -Bootstrap (Join-Path $launcher.Bin 'DarkerLabBootstrap.exe') -AppZip $appZip -AppIndex (Join-Path $app 'package-index.json') -Destination $distribution
    Sign-Distribution -Path $distribution
    $publishArgs = @{
        Release = $release
        LauncherName = [IO.Path]::GetFileName($finalExe)
        LauncherPrefix = $launcherPrefix
        Distribution = $distribution
    }
    if ($exportTestPayload) { $publishArgs.TestPayload = $zip }
    if ($KeepReleases) { $publishArgs.KeepOld = $true }
    Publish-ReleaseOutputs @publishArgs
    $published = Join-Path $release ([IO.Path]::GetFileName($finalExe))
    $publishedHash = (Get-FileHash -LiteralPath $published -Algorithm SHA256).Hash.ToLowerInvariant()
    Update-ReleaseDocumentation -Root $Root -Version ([string]$manifest.version) -File ([IO.Path]::GetFileName($finalExe)) -Bytes ([long](Get-Item -LiteralPath $published).Length) -Sha256 $publishedHash -Mode 'from-scratch'
    Write-Output "Single-file launcher built: $finalExe"
    Write-Output "Bytes: $((Get-Item -LiteralPath $finalExe).Length)"
    Write-Output "SHA256: $publishedHash"
    Write-Output "Game overlay files: $($gameFiles.Count)"
    Write-Output "Launcher resource files: $($launcherFiles.Count)"
    Write-Output "Total package files: $($payloadFiles.Count)"
}
finally{
    Remove-TaskPath $stage (Join-Path $Root 'src\build\tmp')
}

}

function Build-Repack {
    param([string]$Root, [string]$Source, [string]$QtRoot, [string]$OutputDirectory = '')
    $Root = [IO.Path]::GetFullPath($Root)
    $Source = [IO.Path]::GetFullPath($Source)
    if (-not (Test-Path -LiteralPath $Source)) { throw "Repack source not found: $Source" }
    Assert-BuildEnvironment -Root $Root
    $software = Read-DarkerLabRelease -Root $Root
    $version = [string]$software.version
    if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "Invalid version: $version" }
    $registry = Read-DarkerLabConfig -Root $Root -Name game
    $sourceProfile = @($registry.profiles | Where-Object { $_.id -eq $registry.active.sourceProfileId })[0]
    if (-not $sourceProfile) { throw 'Active source profile missing.' }
    $release = if ([string]::IsNullOrWhiteSpace($OutputDirectory)) { Join-Path $Root 'release' } else { [IO.Path]::GetFullPath($OutputDirectory) }
    New-Item -ItemType Directory -Force -Path $release | Out-Null
    $stage = Join-Path $Root ('src\build\tmp\repack-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    try {
        $app = Join-Path $stage 'app'
        $item = Get-Item -LiteralPath $Source -Force
        if ($item.PSIsContainer) {
            Copy-Item -LiteralPath $Source -Destination $app -Recurse -Force
        } else {
            $bytes = [IO.File]::ReadAllBytes($Source)
            if ($bytes.Length -lt 96) { throw 'Repack source EXE is too small.' }
            $magic = [Text.Encoding]::ASCII.GetString($bytes, $bytes.Length - 96, 16)
            if ($magic -ne 'DARKERLABSFX0001') { throw 'Not a DarkerLab single-file executable.' }
            $bootstrapLength = [BitConverter]::ToUInt64($bytes, $bytes.Length - 80)
            $appLength = [BitConverter]::ToUInt64($bytes, $bytes.Length - 72)
            $appHash = [BitConverter]::ToString($bytes, $bytes.Length - 64, 32).Replace('-', '').ToLowerInvariant()
            $indexHash = [BitConverter]::ToString($bytes, $bytes.Length - 32, 32).Replace('-', '').ToLowerInvariant()
            if ($bootstrapLength + $appLength -ne $bytes.Length - 96) { throw 'Single-file trailer lengths do not match.' }
            $appZipSource = Join-Path $stage 'source-app.zip'
            $appBytes = [byte[]]::new([int]$appLength)
            [Array]::Copy($bytes, [int]$bootstrapLength, $appBytes, 0, [int]$appLength)
            [IO.File]::WriteAllBytes($appZipSource, $appBytes)
            if ((Get-FileHash -LiteralPath $appZipSource -Algorithm SHA256).Hash.ToLowerInvariant() -ne $appHash) { throw 'Source app.zip hash mismatch.' }
            Expand-Archive -LiteralPath $appZipSource -DestinationPath $app -Force
            $index = Join-Path $app 'package-index.json'
            if (-not (Test-Path -LiteralPath $index -PathType Leaf)) { throw 'Source app has no package-index.json.' }
            if ((Get-FileHash -LiteralPath $index -Algorithm SHA256).Hash.ToLowerInvariant() -ne $indexHash) { throw 'Source package-index hash mismatch.' }
        }
        $payloadZipSource = Join-Path $app 'payload.zip'
        if (-not (Test-Path -LiteralPath $payloadZipSource -PathType Leaf)) { throw 'Repack source has no payload.zip.' }
        $payload = Join-Path $stage 'payload'
        Expand-Archive -LiteralPath $payloadZipSource -DestinationPath $payload -Force
        $luaTarget = Join-Path $payload 'DungeonCrawler\Binaries\Win64\ue4ss\Mods\TrainingCamp\scripts'
        if (-not (Test-Path -LiteralPath $luaTarget -PathType Container)) { throw "Repack payload has no TrainingCamp scripts: $luaTarget" }
        Get-ChildItem -LiteralPath (Join-Path $Root 'src\mod\lua\core') -Filter '*.lua' -File | Copy-Item -Destination $luaTarget -Force
        Get-ChildItem -LiteralPath (Join-Path $Root 'src\mod\lua\training') -Filter '*.lua' -File | Copy-Item -Destination $luaTarget -Force
        $payloadLua = Join-Path $payload 'src\mod\lua'
        if (Test-Path -LiteralPath $payloadLua) { Remove-Item -LiteralPath $payloadLua -Recurse -Force }
        New-Item -ItemType Directory -Force -Path (Join-Path $payloadLua 'core'),(Join-Path $payloadLua 'solo') | Out-Null
        Copy-Item -Path (Join-Path $Root 'src\mod\lua\core\*.lua') -Destination (Join-Path $payloadLua 'core') -Force
        Copy-Item -Path (Join-Path $Root 'src\mod\lua\solo\*.lua') -Destination (Join-Path $payloadLua 'solo') -Force
        $payloadAdapt = Join-Path $payload 'src\mod\adapt'
        if (Test-Path -LiteralPath $payloadAdapt) { Remove-Item -LiteralPath $payloadAdapt -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $payloadAdapt | Out-Null
        Copy-Item -Path (Join-Path $Root 'src\mod\adapt\*') -Destination $payloadAdapt -Recurse -Force
        $configTarget = Join-Path $payload 'src\build\config'
        New-Item -ItemType Directory -Force -Path $configTarget | Out-Null
        Copy-Item -LiteralPath (Join-Path $Root 'src\build\config\software.json') -Destination (Join-Path $configTarget 'software.json') -Force
        Copy-Item -LiteralPath (Join-Path $Root 'src\build\config\scanner-dependencies.json') -Destination (Join-Path $configTarget 'scanner-dependencies.json') -Force
        $scannerSource = Join-Path $Root 'src\build\output\scanner'
        if (-not (Test-Path -LiteralPath (Join-Path $scannerSource 'DarkerLabScanner.dll') -PathType Leaf)) { Build-ScannerTargets -Root $Root }
        $scannerPayload = Join-Path $payload 'src\build\output\scanner'
        if (Test-Path -LiteralPath $scannerPayload) { Remove-Item -LiteralPath $scannerPayload -Recurse -Force }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $scannerPayload) | Out-Null
        Copy-Item -LiteralPath $scannerSource -Destination $scannerPayload -Recurse -Force
        $payloadManifest = Write-PayloadManifest -Payload $payload -Version $version -GameExe ([string]$registry.gameExe) -GameExeSha256 ([string]$sourceProfile.gameExeSha256)
        & (Join-Path $Root 'temp\tools\check-package.ps1') -Root $Root -Payload $payload
        if (-not $?) { throw 'Package check failed.' }
        $payloadZip = Join-Path $stage 'payload.zip'
        New-CanonicalZip -Root $payload -Destination $payloadZip -Files @(Get-ChildItem -LiteralPath $payload -File -Recurse | Sort-Object FullName)
        $launcher = Build-LauncherTargets -Root $Root -QtRoot $QtRoot | Where-Object { $_ -is [pscustomobject] -and $_.Sdk } | Select-Object -Last 1
        if (-not $launcher) { throw 'Launcher build did not return a deployment location.' }
        Copy-Item -LiteralPath (Join-Path $launcher.Bin 'DarkerLabLauncher.exe') -Destination (Join-Path $app 'DarkerLabLauncher.exe') -Force
        Copy-Item -LiteralPath $payloadZip -Destination (Join-Path $app 'payload.zip') -Force
        $appConfig = Join-Path $app 'src\build\config'
        New-Item -ItemType Directory -Force -Path $appConfig | Out-Null
        foreach ($name in @('software.json', 'scanner-dependencies.json')) {
            $configFile = Join-Path $Root "src\build\config\$name"
            if (Test-Path -LiteralPath $configFile -PathType Leaf) { Copy-Item -LiteralPath $configFile -Destination (Join-Path $appConfig $name) -Force }
        }
        $appAdapt = Join-Path $app 'src\mod\adapt'
        New-Item -ItemType Directory -Force -Path $appAdapt | Out-Null
        Copy-Item -Path (Join-Path $Root 'src\mod\adapt\*') -Destination $appAdapt -Force
        $webview = Join-Path $app 'webview'
        New-Item -ItemType Directory -Force -Path $webview | Out-Null
        $artLine = ''
        $artCss = ''
        $oldAppJs = Join-Path $webview 'app.js'
        if (Test-Path -LiteralPath $oldAppJs -PathType Leaf) {
            $lines = [IO.File]::ReadAllLines($oldAppJs)
            if ($lines.Count -gt 0 -and $lines[0] -like 'window.DARKERLAB_ART = *;') { $artLine = $lines[0] }
        }
        $oldCss = Join-Path $webview 'styles.css'
        if (Test-Path -LiteralPath $oldCss -PathType Leaf) {
            $css = [IO.File]::ReadAllText($oldCss)
            $match = [regex]::Match($css, '(?s):root\{--art-weapon-group-frame:url\(".*$')
            if ($match.Success) { $artCss = $match.Value }
        }
        foreach ($name in @('index.html', 'app.js', 'styles.css')) { Copy-Item -LiteralPath (Join-Path $Root "src\app\launcher\webview\$name") -Destination (Join-Path $webview $name) -Force }
        if ($artLine) { $appJs = [IO.File]::ReadAllText((Join-Path $webview 'app.js')); [IO.File]::WriteAllText((Join-Path $webview 'app.js'), $artLine + "`n" + $appJs, [Text.UTF8Encoding]::new($false)) }
        if ($artCss) { $styleCss = [IO.File]::ReadAllText((Join-Path $webview 'styles.css')); [IO.File]::WriteAllText((Join-Path $webview 'styles.css'), $styleCss + "`n" + $artCss, [Text.UTF8Encoding]::new($false)) }
        $assets = Join-Path $app 'assets'
        New-Item -ItemType Directory -Force -Path $assets | Out-Null
        Get-ChildItem -LiteralPath (Join-Path $Root 'src\app\launcher\assets') -File | Where-Object { $_.Name -ne 'monsters.zip' } | Copy-Item -Destination $assets -Force
        Deploy-WebViewRuntime -Sdk $launcher.Sdk -Destination $app
        Remove-Item -LiteralPath (Join-Path $app '.darkerlab-app-cache-v1'), (Join-Path $app 'package-index.json') -Force -ErrorAction SilentlyContinue
        $packageFiles = @(Get-ChildItem -LiteralPath $app -File -Recurse | Sort-Object FullName | ForEach-Object {
            [ordered]@{ path = $_.FullName.Substring($app.Length + 1).Replace('\', '/'); bytes = $_.Length; sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
        })
        [IO.File]::WriteAllText((Join-Path $app 'package-index.json'), (@{ schema = 1; files = $packageFiles } | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
        $appZip = Join-Path $stage 'app.zip'
        New-CanonicalZip -Root $app -Destination $appZip -Files @(Get-ChildItem -LiteralPath $app -File -Recurse | Sort-Object FullName)
        $productName = [string]$software.productName
        $finalName = $productName + 'v' + $version + '.exe'
        $distribution = Join-Path $stage $finalName
        New-SingleFileExe -Bootstrap (Join-Path $launcher.Bin 'DarkerLabBootstrap.exe') -AppZip $appZip -AppIndex (Join-Path $app 'package-index.json') -Destination $distribution
        Sign-Distribution -Path $distribution
        $publishArgs = @{ Release = $release; LauncherName = $finalName; LauncherPrefix = ($productName + 'v'); Distribution = $distribution }
        if ($KeepReleases) { $publishArgs.KeepOld = $true }
        Publish-ReleaseOutputs @publishArgs
        $published = Join-Path $release $finalName
        $publishedHash = (Get-FileHash -LiteralPath $published -Algorithm SHA256).Hash.ToLowerInvariant()
        Update-ReleaseDocumentation -Root $Root -Version $version -File $finalName -Bytes ([long](Get-Item -LiteralPath $published).Length) -Sha256 $publishedHash -Mode 'repack'
        Write-Output "Repacked: $published"
        Write-Output "Bytes: $((Get-Item -LiteralPath $published).Length)"
        Write-Output "SHA256: $publishedHash"
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    }
}

if ($Doctor) {
    $fromScratch = [string]::IsNullOrWhiteSpace($RepackFrom)
    $rows = Get-BuildDoctor -Root $Root -FromScratch:$fromScratch
    ($rows | Format-Table -AutoSize | Out-String).Trim() | Write-Output
    if (@($rows | Where-Object { $_.Blocker }).Count -gt 0) { exit 1 }
    exit 0
}

Fetch-BuildDependencies -Root $Root

if ($NativeOnly) {
    Sync-BuildProfile -Root $Root
    $components = (Read-DarkerLabConfig -Root $Root -Name software).components
    Build-NativeTargets -Root $Root -Components $components
    exit 0
}


if ($ScannerOnly) {
    Build-ScannerTargets -Root $Root
    exit 0
}

if ($WebViewOnly) {
    $web = Build-LauncherTargets -Root $Root -QtRoot $QtRoot | Select-Object -Last 1
    Deploy-WebViewRuntime -Sdk $web.Sdk -Destination $web.Bin
    Copy-WebViewResources -Root $Root -Destination $web.Bin -AllowMissingArt
    Write-Output "WebView2 development executable: $(Join-Path $web.Bin 'DarkerLabLauncher.exe')"
    exit 0
}

if ($LauncherTestsOnly) {
    Build-LauncherTargets -Root $Root -QtRoot $QtRoot -Tests | Out-Host
    exit 0
}

if ($TestOnly) {
    Build-ScannerTargets -Root $Root
    Build-LauncherTargets -Root $Root -QtRoot $QtRoot -Tests | Out-Host
    exit 0
}

if (-not [string]::IsNullOrWhiteSpace($RepackFrom)) {
    Build-Repack -Root $Root -Source $RepackFrom -QtRoot $QtRoot -OutputDirectory $OutputDirectory
    exit 0
}

Build-Release -Root $Root -OutputDirectory $OutputDirectory
if ($LASTEXITCODE -ne 0) { throw "Release build failed ($LASTEXITCODE)" }
