# Shared reader for the build configuration documents and the launcher
# config.json. Every script must resolve paths through this file instead of
# building config paths on its own.
function Get-DarkerLabConfigPath {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][ValidateSet('software', 'game')][string]$Name
    )
    $relative = if ($Name -eq 'software') { 'src\build\config\software.json' } else { 'src\mod\adapt\game.json' }
    return Join-Path $Root $relative
}

# Game copy path: DARKERLAB_GAME_PATH wins, then config.json TargetPath.
# Points to the -NoAC copy created from the original game directory.
# There is no built-in default target.
function Resolve-DarkerLabGameRoot {
    param([Parameter(Mandatory)][string]$Root)
    $target = $env:DARKERLAB_GAME_PATH
    if ([string]::IsNullOrWhiteSpace($target)) {
        $configPath = Join-Path $Root 'config.json'
        if (Test-Path -LiteralPath $configPath -PathType Leaf) {
            $config = [IO.File]::ReadAllText($configPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
            if (-not [string]::IsNullOrWhiteSpace([string]$config.TargetPath)) { $target = [string]$config.TargetPath }
        }
    }
    if ([string]::IsNullOrWhiteSpace($target)) {
        throw 'Game copy path not configured: set DARKERLAB_GAME_PATH to the -NoAC copy or config.json TargetPath.'
    }
    return [IO.Path]::GetFullPath($target)
}

function Read-DarkerLabConfig {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][ValidateSet('software', 'game')][string]$Name
    )
    $path = Get-DarkerLabConfigPath -Root $Root -Name $Name
    return ([IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) | ConvertFrom-Json)
}

# Merged view for callers that need one document: software fields win, game
# fields fill in what the software document does not define.
function Read-DarkerLabRelease {
    param([Parameter(Mandatory)][string]$Root)
    $software = Read-DarkerLabConfig -Root $Root -Name software
    $game = Read-DarkerLabConfig -Root $Root -Name game
    $merged = [ordered]@{}
    foreach ($property in $software.PSObject.Properties) { $merged[$property.Name] = $property.Value }
    foreach ($property in $game.PSObject.Properties) {
        if (-not $merged.Contains($property.Name)) { $merged[$property.Name] = $property.Value }
    }
    return [pscustomobject]$merged
}
