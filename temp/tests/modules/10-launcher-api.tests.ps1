# Launcher control API tests (headless control pipe, no game process).

Register-DLFixture -Name 'launcher-api' -Setup {
    Backup-DLDataRoot | Out-Null
    Start-DLLauncherControl | Out-Null
    return @{}
} -Teardown {
    try { Stop-DLLauncherControl -StopGame } finally { Restore-DLDataRoot }
}

Register-DLTest -Id 'launcher-consent-gate' -Category 'launcher' -Name 'Launcher snapshot and consent gate' -Fixture 'launcher-api' -Tags @('launcher','api') -Body {
    $snapshot = Get-DLLauncherSnapshot
    Assert-DLNotNull $snapshot 'app.snapshot returned no result'
    Assert-DLMatch ([string]$snapshot.version) ("^" + [regex]::Escape($script:DLTestEnv.AppVersion)) "unexpected launcher version $($snapshot.version)"
    $beforeConsent = Invoke-DLLauncherCall 'solo.summary' @{} -AllowError
    Assert-DLTrue ($beforeConsent.ok -eq $false) 'solo.summary must be rejected before app.consent'
    $consent = Invoke-DLLauncherCall 'app.consent' @{ accepted = $true }
    Assert-DLTrue ($consent.ok -eq $true) 'app.consent failed'
    return "version=$($snapshot.version); consent gate enforced"
}

Register-DLTest -Id 'launcher-initialize-config-and-db' -Category 'launcher' -Name 'Launcher initialize, config paths and SQLite status' -Fixture 'launcher-api' -Tags @('launcher','api','sqlite') -Body {
    Assert-DLNotNullOrWhiteSpace $script:DLTestEnv.SourceGame 'source game not discovered; set DARKERLAB_TEST_SOURCE'
    Assert-DLNotNullOrWhiteSpace $script:DLTestEnv.TargetGame 'target copy not discovered; set DARKERLAB_TEST_TARGET'
    $null = Invoke-DLLauncherCall 'launcher.initialize' @{}
    $initial = Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.idle
    $values = @{
        SourcePath = $script:DLTestEnv.SourceGame
        TargetPath = $script:DLTestEnv.TargetGame
        soloMode = $true
    }
    $null = Invoke-DLLauncherCall 'config.save' @{ values = $values }
    $snapshot = Wait-DLLauncherIdle -TimeoutSeconds 120
    $cfg = $snapshot.config
    Assert-DLNotNullOrWhiteSpace ([string]$cfg.SourcePath) 'config.SourcePath missing'
    Assert-DLNotNullOrWhiteSpace ([string]$cfg.TargetPath) 'config.TargetPath missing'
    Assert-DLTrue ($cfg.soloMode -eq $true) 'config.soloMode was not saved'
    $db = (Invoke-DLLauncherCall 'db.status' @{}).result
    Assert-DLTrue ($db.ok -eq $true -and [int]$db.schemaVersion -ge 1) 'db.status failed'
    $tableCount = @($db.catalog.tables.PSObject.Properties).Count
    return "source=$($cfg.SourcePath) target=$($cfg.TargetPath) dbSchema=$($db.schemaVersion) catalogTables=$tableCount"
}

Register-DLTest -Id 'launcher-built-in-loadouts' -Category 'launcher' -Name 'Built-in loadout presets' -Fixture 'launcher-api' -Tags @('launcher','api','loadouts') -Body {
    $response = Invoke-DLLauncherCall 'app.builtInLoadouts' @{}
    $loadouts = @($response.result)
    Assert-DLCount $loadouts 10 'built-in loadouts'
    Assert-DLNotNullOrWhiteSpace ([string]$loadouts[0].name) 'first loadout name missing'
    return "count=$($loadouts.Count); first=$($loadouts[0].name)"
}

Register-DLTest -Id 'launcher-startup-command-templates' -Category 'launcher' -Name 'Training startup command templates' -Fixture 'launcher-api' -Tags @('launcher','api','training') -Body {
    $preset = @{
        schema = 1
        build = $script:DLTestEnv.GameVersion
        classId = 'Id_PlayerCharacter_Fighter'
        classIndex = 4
        monsterId = 'Id_Monster_DireWolf_Common'
        spawnMode = 'current'
        abilityCommands = @()
        equipmentCommands = @()
        bagCommands = @('item Id_Item_FlourBag')
        settings = @{
            guard = $true; auto_heal = $true; auto_recover = $false
            repeat_training = $true; infinite_stackables = $false
            monster_healthbar = $true; player_speed = '1.0'; monster_speed = '1.0'
        }
    }
    $response = Invoke-DLLauncherCall 'training.startupCommands' @{ preset = $preset }
    $commands = @($response.result)
    Assert-DLTrue ($commands.Count -ge 10) "expected >=10 startup commands, got $($commands.Count)"
    Assert-DLMatch ($commands -join "`n") 'spawn Id_Monster_DireWolf_Common' 'startup commands missing monster spawn'
    return "commands=$($commands.Count)"
}

Register-DLTest -Id 'launcher-check-catalog-and-modules' -Category 'launcher' -Name 'Launcher check, catalog and module discovery' -Fixture 'launcher-api' -Tags @('launcher','api','catalog') -Body {
    $null = Invoke-DLLauncherCall 'launcher.check' @{}
    $snapshot = Wait-DLLauncherCondition 'launcher.check ready' 240 {
        param($r)
        return ([string]$r.flow.error -ne '') -or ($r.flow.ready -eq $true)
    }
    Assert-DLTrue ($snapshot.flow.ready -eq $true) ("launcher.check not ready: " + ($snapshot.flow | ConvertTo-Json -Compress))
    $withCatalog = Get-DLLauncherSnapshot -Include @('catalog')
    Assert-DLMatch ([string]$withCatalog.catalog.build) ([regex]::Escape($script:DLTestEnv.GameVersion)) "catalog build=$($withCatalog.catalog.build)"
    $itemIcons = @($withCatalog.catalog.itemIcons.PSObject.Properties.Name)
    Assert-DLTrue ($itemIcons.Count -gt 0) 'catalog.itemIcons empty'
    $modules = @((Invoke-DLLauncherCall 'app.modules' @{}).result.modules)
    Assert-DLTrue ($modules.Count -ge 1) 'app.modules returned no modules'
    return "catalog=$($withCatalog.catalog.build) itemIcons=$($itemIcons.Count) modules=$($modules.Count)"
}

Register-DLTest -Id 'launcher-images-valid-and-unknown' -Category 'launcher' -Name 'Launcher asset images and unknown-id handling' -Fixture 'launcher-api' -Tags @('launcher','api','assets') -Body {
    $monster = (Invoke-DLLauncherCall 'app.image' @{ id = 'Id_Monster_DireWolf_Common' }).result
    Assert-DLMatch ([string]$monster.url) 'monster' "monster image url=$($monster.url)"
    $item = (Invoke-DLLauncherCall 'app.image' @{ id = 'Id_Item_Ale_2001' }).result
    Assert-DLNotNullOrWhiteSpace ([string]$item.url) 'valid item image url missing'
    $unknown = (Invoke-DLLauncherCall 'app.image' @{ id = 'Not_A_Real_Asset_Id' }).result
    Assert-DLTrue ([string]::IsNullOrWhiteSpace([string]$unknown.url)) "unknown image should be empty, got $($unknown.url)"
    return "monster=$([bool]$monster.url) item=$([bool]$item.url) unknownEmpty=$([bool][string]::IsNullOrWhiteSpace([string]$unknown.url))"
}

Register-DLTest -Id 'launcher-logs-and-files-api' -Category 'launcher' -Name 'Unified logs read and file browser API' -Fixture 'launcher-api' -Tags @('launcher','api','diagnostics') -Body {
    $logs = (Invoke-DLLauncherCall 'logs.read' @{}).result
    Assert-DLNotNullOrWhiteSpace ([string]$logs.text) 'logs.read returned empty text'
    $files = (Invoke-DLLauncherCall 'files.listDirectories' @{ path = ''; initial = $true }).result
    Assert-DLTrue (@($files.entries).Count -ge 1) 'files.listDirectories returned no entries'
    $invalid = Invoke-DLLauncherCall 'files.openDirectory' @{ path = 'D:/not-a-real-folder-xyz' } -AllowError
    Assert-DLTrue ($invalid.ok -eq $false) 'files.openDirectory accepted an invalid directory'
    return "logChars=$(([string]$logs.text).Length) files=$(@($files.entries).Count) invalidRejected=$(-not $invalid.ok)"
}

Register-DLTest -Id 'launcher-compact-snapshot-contract' -Category 'launcher' -Name 'Compact snapshot omits heavy catalog/model payloads' -Fixture 'launcher-api' -Tags @('launcher','api','snapshot') -Body {
    $compact = Get-DLLauncherSnapshot
    Assert-DLNotNull $compact 'compact snapshot missing'
    Assert-DLTrue ($null -ne $compact.flow -and $null -ne $compact.state) 'compact snapshot missing flow/state'
    Assert-DLTrue (-not $compact.PSObject.Properties['catalog']) 'compact snapshot must omit catalog'
    Assert-DLTrue (-not $compact.PSObject.Properties['models']) 'compact snapshot must omit models'
    Assert-DLTrue (-not $compact.PSObject.Properties['logText']) 'compact snapshot must omit logText'
    $full = Get-DLLauncherSnapshot -Include @('catalog')
    Assert-DLNotNull $full.catalog 'include catalog did not return catalog'
    Assert-DLTrue ($null -ne $full.catalog.build) 'full catalog missing build'
    return 'compact=' + (@($compact.PSObject.Properties.Name) -join ',')
}

Register-DLTest -Id 'launcher-config-language-theme-persistence' -Category 'launcher' -Name 'Language/theme setting save and restore' -Fixture 'launcher-api' -Tags @('launcher','api','settings') -Body {
    $before = Get-DLLauncherSnapshot
    $languageProperty = $before.config.PSObject.Properties['Language']
    $originalLanguage = if ($languageProperty -and -not [string]::IsNullOrWhiteSpace([string]$languageProperty.Value)) { [string]$languageProperty.Value } else { 'zh' }
    Assert-DLMatch $originalLanguage '^(zh|en)$' "unexpected original language '$originalLanguage'"
    $originalDark = [bool]$before.config.DarkMode
    $originalPaper = [bool]$before.config.PaperSidebar
    $defaultLoadoutName = @((Invoke-DLLauncherCall 'app.builtInLoadouts' @{}).result)[0].name
    $null = Invoke-DLLauncherCall 'config.save' @{ values = @{ Language = 'en'; DarkMode = $false; PaperSidebar = $false } }
    $saved = Wait-DLLauncherIdle -TimeoutSeconds 60
    $enLoadoutName = @((Invoke-DLLauncherCall 'app.builtInLoadouts' @{}).result)[0].name
    Assert-DLTrue ($saved.config.Language -eq 'en') "saved language=$($saved.config.Language)"
    Assert-DLTrue ($saved.config.DarkMode -eq $false -and $saved.config.PaperSidebar -eq $false) 'dark/paper settings not saved'
    if ($originalLanguage -eq 'zh') { Assert-DLNotEqual $enLoadoutName $defaultLoadoutName 'English loadout name did not change' }
    $null = Invoke-DLLauncherCall 'config.save' @{ values = @{ Language = $originalLanguage; DarkMode = $originalDark; PaperSidebar = $originalPaper } }
    $restored = Wait-DLLauncherIdle -TimeoutSeconds 60
    Assert-DLTrue ($restored.config.Language -eq $originalLanguage -and $restored.config.DarkMode -eq $originalDark -and $restored.config.PaperSidebar -eq $originalPaper) 'settings not restored'
    return "language $originalLanguage -> en -> $originalLanguage; theme restored"
}

Register-DLTest -Id 'launcher-config-and-method-validation' -Category 'launcher' -Name 'Invalid settings, methods and window actions rejected' -Fixture 'launcher-api' -Tags @('launcher','api','errors') -Body {
    $rejections = @(
        @('config.save', @{ values = @{ UnknownKey = 1 } }, 'config.save-unknown-key'),
        @('config.save', @{ values = @{ Language = 'fr' } }, 'config.save-invalid-language'),
        @('config.save', @{ values = @{ soloMode = 'yes' } }, 'config.save-invalid-solo-mode'),
        @('window.action', @{ action = 'bogus' }, 'window.action-invalid'),
        @('app.nope', @{}, 'unknown-method')
    )
    foreach ($case in $rejections) {
        $response = Invoke-DLLauncherCall $case[0] $case[1] -AllowError
        Assert-DLTrue ($response.ok -eq $false) ("$($case[2]) was not rejected")
    }
    $accepted = Invoke-DLLauncherCall 'window.action' @{ action = 'show-training' }
    Assert-DLTrue ($accepted.ok -eq $true) 'window.action show-training was rejected'
    return "rejected=$($rejections.Count) accepted=show-training"
}
