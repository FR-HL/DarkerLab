# Static repository and adaptation gates. No game process or data root is touched.

Register-DLTest -Id 'static-verify-skip-runtime' -Category 'static' -Name 'Static verification (package, profiles, signatures, Lua contracts)' -Description 'Runs the existing temp/verify.ps1 -SkipRuntime baseline.' -Tags @('static') -Body {
    $verify = Join-Path $script:DLTestEnv.RepoRoot 'temp\verify.ps1'
    Assert-DLTrue (Test-Path -LiteralPath $verify -PathType Leaf) "verify.ps1 missing: $verify"
    $previousGamePath = $env:DARKERLAB_GAME_PATH
    $env:DARKERLAB_GAME_PATH = $script:DLTestEnv.TargetGame
    try {
        $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $verify -Root $script:DLTestEnv.RepoRoot -SkipRuntime 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        if ($null -eq $previousGamePath) { Remove-Item Env:DARKERLAB_GAME_PATH -ErrorAction SilentlyContinue }
        else { $env:DARKERLAB_GAME_PATH = $previousGamePath }
    }
    $text = ($output | Out-String)
    if ($exitCode -ne 0) {
        $tail = if ($text.Length -gt 2500) { $text.Substring($text.Length - 2500) } else { $text }
        throw ("verify.ps1 -SkipRuntime failed (exit=$exitCode): " + $tail)
    }
    $lines = @($output | ForEach-Object { [string]$_ } | Where-Object { $_ -match '\S' })
    $last = if ($lines.Count -gt 0) { $lines[-1] } else { 'ok' }
    return "verify.ps1 -SkipRuntime exit=0; last=$last"
}
