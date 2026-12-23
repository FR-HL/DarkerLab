# Process cleanup, atomic file writes and log capture helpers.

function Read-DLKeyValues {
    param([Parameter(Mandatory = $true)][string]$Path)
    $map = @{}
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $map }
    try { $lines = [IO.File]::ReadAllLines($Path, [Text.Encoding]::UTF8) } catch { return $map }
    foreach ($line in $lines) {
        if ($line -match '^([A-Za-z0-9_]+)=(.*)$') { $map[$matches[1]] = $matches[2] }
    }
    return $map
}

function Write-DLAtomicText {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Text
    )
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $tmp = "$Path.tests.tmp"
    [IO.File]::WriteAllText($tmp, $Text, [Text.UTF8Encoding]::new($false))
    $lastError = $null
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        try {
            if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) }
            else { [IO.File]::Move($tmp, $Path) }
            return
        } catch {
            $lastError = $_
            if (-not (Test-Path -LiteralPath $tmp)) {
                [IO.File]::WriteAllText($tmp, $Text, [Text.UTF8Encoding]::new($false))
            }
            Start-Sleep -Milliseconds 50
        }
    }
    throw $lastError
}

function New-DLLogCapture {
    param([Parameter(Mandatory = $true)][hashtable]$Paths)
    return @{
        Paths = $Paths
        Offsets = @{}
        Texts = @{}
    }
}

function Initialize-DLLogCapture {
    param([Parameter(Mandatory = $true)][hashtable]$Capture)
    $Capture.Offsets = @{}
    $Capture.Texts = @{}
    foreach ($key in $Capture.Paths.Keys) {
        $path = [string]$Capture.Paths[$key]
        $Capture.Offsets[$key] = if (Test-Path -LiteralPath $path -PathType Leaf) { (Get-Item -LiteralPath $path).Length } else { 0 }
        $Capture.Texts[$key] = ''
    }
}

function Update-DLLogCapture {
    param([Parameter(Mandatory = $true)][hashtable]$Capture)
    foreach ($key in $Capture.Paths.Keys) {
        $path = [string]$Capture.Paths[$key]
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        $length = (Get-Item -LiteralPath $path).Length
        $offset = [long]$Capture.Offsets[$key]
        if ($length -lt $offset) { $offset = 0 }
        if ($length -le $offset) { continue }
        $fs = [IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
        try {
            $fs.Position = $offset
            $reader = [IO.StreamReader]::new($fs, [Text.Encoding]::UTF8)
            try { $chunk = $reader.ReadToEnd() } finally { $reader.Dispose() }
            $Capture.Offsets[$key] = $fs.Position
        } finally {
            $fs.Close()
        }
        if ($chunk) {
            $Capture.Texts[$key] = [string]$Capture.Texts[$key] + $chunk
        }
    }
}

function Clear-DLLogCapture {
    param([Parameter(Mandatory = $true)][hashtable]$Capture)
    Update-DLLogCapture $Capture
    foreach ($key in @($Capture.Texts.Keys)) { $Capture.Texts[$key] = '' }
}

function Get-DLCaptureText {
    param(
        [Parameter(Mandatory = $true)][hashtable]$Capture,
        [Parameter(Mandatory = $true)][string]$Key
    )
    Update-DLLogCapture $Capture
    return [string]$Capture.Texts[$Key]
}
