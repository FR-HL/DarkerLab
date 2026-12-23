# Shared core Druid hooks regression for solo mode.

Register-DLTest -Id 'solo-shared-druid-hooks-loaded' -Category 'solo' -Name 'Solo loads shared Druid hooks from core' -Fixture 'solo' -Tags @('solo','restored','druid') -Body {
    $logPath = (Get-DLSoloPaths).UE4Log
    $startup = if (Test-Path -LiteralPath $logPath) { Get-Content -LiteralPath $logPath -Raw } else { '' }
    Assert-DLMatch $startup 'GA_PlayerShapeShiftCastBase:OnStartSync' 'shared Druid lifecycle hook not registered'
    Assert-DLMatch $startup '\[SOLO\] spatial audio guard installed' 'solo spatial audio guard not installed'
    return 'shared Druid hook and solo spatial guard loaded'
}
