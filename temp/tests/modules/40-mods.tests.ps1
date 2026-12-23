# External mod runtime tests: discovery, disable file, init, registry, asset import, event API, grant, extract, persistence.

function Get-DLFirstSummarySelected {
    param($Summary)
    $items = @($Summary.selected)
    if ($items.Count -eq 0) { return $null }
    return $items[0]
}

Register-DLTest -Id 'mods-setup-scan-and-restart' -Category 'mods' -Name 'Install example mods + QA probe, scan modules, restart launcher' -Fixture 'solo' -Tags @('mods','setup') -Body {
    param($ctx)
    $repoRoot = $script:DLTestEnv.RepoRoot
    $dataRoot = Get-DLDataRoot
    $modsDest = Join-Path $dataRoot 'mods'
    New-Item -ItemType Directory -Force -Path $modsDest | Out-Null
    Get-ChildItem -LiteralPath (Join-Path $repoRoot 'mods') -Directory -Filter 'example-*' | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $modsDest $_.Name) -Recurse -Force
    }
    $probeDir = Join-Path $modsDest 'qa-probe'
    New-Item -ItemType Directory -Force -Path (Join-Path $probeDir 'assets') | Out-Null
    Write-DLAtomicText (Join-Path $probeDir 'manifest.json') '{"schema":1,"id":"qa-probe","name":"QA Probe","version":"1.0.0","apiVersion":1,"entry":"main.lua","enabled":true,"gameVersion":"*","dependencies":[],"assets":"assets","description":"QA probe for solo mod runtime","author":"DarkerLab"}'
    $probeLua = @'
local M = {}
local granted = false
function M.init(ctx)
  ctx.log('qa-probe init mode=' .. tostring(ctx.mode()))
  local item, err = ctx.registerItem({
    id = 'qa-probe:token',
    name = 'QA Token',
    stackable = true, maxStack = 5, width = 1, height = 1,
    baseItemId = 'Id_Item_Ale_2001',
    gameItemId = 'Id_Item_Ale_2001',
  })
  if not item then error('registerItem failed: ' .. tostring(err)) end
  ctx.registerSystem('qa-probe:probe', { title = 'QA Probe', mode = ctx.mode() })
  ctx.onEvent('phase', function(ev)
    ctx.log('qa-probe phase ' .. tostring(ev.from) .. '->' .. tostring(ev.to))
    if ev.to == 'dungeon' and not granted then
      granted = true
      local ok, result = ctx.game.grantItem('qa-probe:token', 1)
      ctx.log('qa-probe grant=' .. tostring(ok) .. ' result=' .. tostring(type(result)))
      local count, countResult = ctx.game.itemCount('qa-probe:token')
      ctx.log('qa-probe count=' .. tostring(count) .. ' value=' .. tostring(countResult))
      local dataOk, dataErr = ctx.data.set('phaseSeen', tostring(ev.to))
      ctx.log('qa-probe data=' .. tostring(dataOk) .. ' err=' .. tostring(dataErr))
    end
  end)
  ctx.onTick(function() end)
  ctx.onUnload(function() ctx.log('qa-probe unload') end)
  return M
end
return M
'@
    Write-DLAtomicText (Join-Path $probeDir 'main.lua') $probeLua

    $beforeSummary = (Invoke-DLLauncherCall 'solo.summary' @{}).result
    $beforeSelected = Get-DLFirstSummarySelected $beforeSummary
    Assert-DLNotNull $beforeSelected 'solo.summary selected missing before mods restart'
    $beforeDb = Get-DLSoloDbInfo
    $beforeState = Get-DLSoloState

    $null = Restart-DLSoloLauncherControl
    $modules = @((Invoke-DLLauncherCall 'app.modules' @{}).result.modules)
    $exampleCount = @($modules | Where-Object { $_.modId -like 'example-*' }).Count
    $probeEntry = @($modules | Where-Object { $_.modId -eq 'qa-probe' }) | Select-Object -First 1
    Assert-DLEqual $exampleCount 12 'example mod count'
    Assert-DLNotNull $probeEntry 'qa-probe not discovered'
    Assert-DLTrue ($probeEntry.enabled -eq $true -and $probeEntry.available -eq $true) 'qa-probe not enabled/available'

    $ctx.Mods = @{
        BaselineSelected = $beforeSelected
        BaselineDb = $beforeDb
        BaselineSession = [string]$beforeState.session
        RuntimeCtx = $null
        ModRun = ''
    }
    return ("examples=$exampleCount probeEnabled=$($probeEntry.enabled) probeAvailable=$($probeEntry.available)")
}

Register-DLTest -Id 'mods-restart-db-persistence' -Category 'mods' -Name 'Selected character persists across launcher restart' -Fixture 'solo' -Tags @('mods','persistence') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing; run mods-setup-scan-and-restart first'
    $summary = (Invoke-DLLauncherCall 'solo.summary' @{}).result
    $selected = Get-DLFirstSummarySelected $summary
    Assert-DLNotNull $selected 'solo.summary selected missing after restart'
    $baseline = $ctx.Mods.BaselineSelected
    Assert-DLEqual ([string]$selected.characterId) ([string]$baseline.characterId) 'character id after restart'
    Assert-DLEqual ([string]$selected.classId) ([string]$baseline.classId) 'class id after restart'
    Assert-DLEqual ([string]$selected.level) ([string]$baseline.level) 'level after restart'
    Assert-DLEqual ([string]$selected.experience) ([string]$baseline.experience) 'experience after restart'
    return ("selected=" + ($selected | ConvertTo-Json -Compress))
}

Register-DLTest -Id 'mods-disable-skin' -Category 'mods' -Name 'Disable example-skin and persist disabled list' -Fixture 'solo' -Tags @('mods','enablement') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    $toggle = (Invoke-DLLauncherCall 'mods.setEnabled' @{ modId = 'example-skin'; enabled = $false }).result
    $skinEntry = @($toggle.modules | Where-Object { $_.modId -eq 'example-skin' }) | Select-Object -First 1
    Assert-DLNotNull $skinEntry 'example-skin entry missing after toggle'
    Assert-DLTrue ($skinEntry.enabled -eq $false) 'example-skin still enabled'
    Assert-DLTrue ($skinEntry.runtimeDisabled -eq $true) 'example-skin runtimeDisabled not true'
    $disabledFile = Join-Path (Get-DLDataRoot) 'runtime\mods-disabled.json'
    Assert-DLTrue (Test-Path -LiteralPath $disabledFile -PathType Leaf) 'mods-disabled.json missing'
    $disabledText = [IO.File]::ReadAllText($disabledFile, [Text.Encoding]::UTF8)
    Assert-DLMatch $disabledText 'example-skin' 'disabled file missing example-skin'
    return ("skin=" + ($skinEntry | ConvertTo-Json -Compress) + " disabledFile=$disabledText")
}

Register-DLTest -Id 'mods-runtime-load-skip-disabled' -Category 'mods' -Name 'Runtime loads 12 mods + probe and skips disabled skin' -Fixture 'solo' -Tags @('mods','runtime') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    $runtime = Start-DLSoloGameAndWaitHall -OldSession ([string]$ctx.Mods.BaselineSession)
    $ctx.Mods.RuntimeCtx = $runtime
    $ue4 = [string]$runtime.UE4
    Assert-DLMatch $ue4 '\[MODS\].*qa-probe init mode=solo' 'qa-probe init missing'
    Assert-DLMatch $ue4 '\[MODS\].*skip example-skin: disabled' 'disabled skin skip log missing'
    Assert-DLNotMatch $ue4 '\[MODS\].*skip qa-probe' 'qa-probe unexpectedly skipped'
    return ("probeInit=" + ($ue4 -match 'qa-probe init mode=solo') + " skipSkin=" + ($ue4 -match 'skip example-skin: disabled'))
}

Register-DLTest -Id 'mods-registry-snapshot' -Category 'mods' -Name 'Mod registry records 13 mods, item and system without failures' -Fixture 'solo' -Tags @('mods','registry') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    $registryPath = Join-Path (Get-DLDataRoot) 'runtime\mod-registry.json'
    Assert-DLTrue (Test-Path -LiteralPath $registryPath -PathType Leaf) 'mod-registry.json missing'
    $reg = [IO.File]::ReadAllText($registryPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $modEntries = @($reg.mods.PSObject.Properties)
    $failedStates = @($modEntries | Where-Object { $_.Value.state -eq 'failed' })
    $skinState = ($reg.mods.PSObject.Properties | Where-Object { $_.Name -eq 'example-skin' }).Value.state
    $itemNames = @($reg.items.PSObject.Properties.Name)
    $systemNames = @($reg.systems.PSObject.Properties.Name)
    Assert-DLEqual $modEntries.Count 13 'registry mod count'
    Assert-DLCount $failedStates 0 'failed mods'
    Assert-DLEqual ([string]$skinState) 'disabled' 'example-skin registry state'
    Assert-DLTrue ($itemNames -contains 'qa-probe:token') 'registry missing qa-probe item'
    Assert-DLTrue ($itemNames -contains 'example-fishing:salt-herring') 'registry missing example fishing item'
    Assert-DLTrue ($systemNames -contains 'qa-probe:probe') 'registry missing qa-probe system'
    return "mods=$($modEntries.Count) items=$($itemNames.Count) systems=$($systemNames.Count) skin=$skinState failed=0"
}

Register-DLTest -Id 'mods-runtime-icon-asset-import' -Category 'mods' -Name 'Mod icon asset imported from mod assets directory' -Fixture 'solo' -Tags @('mods','assets') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    Assert-DLNotNull $ctx.Mods.RuntimeCtx 'mods runtime context missing'
    $ue4 = [string]$ctx.Mods.RuntimeCtx.UE4
    Assert-DLMatch $ue4 'mod asset imported item=' 'mod asset import log missing'
    $imported = [regex]::Matches($ue4, 'mod asset imported item=[^\r\n]+') | Select-Object -First 3 | ForEach-Object { $_.Value }
    return ($imported -join ' | ')
}

Register-DLTest -Id 'solo-mod-event-grant-item-count-data' -Category 'mods' -Name 'Mod event grants item, counts it and stores mod data' -Fixture 'solo' -Tags @('mods','event','api') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    Assert-DLNotNull $ctx.Mods.RuntimeCtx 'mods runtime context missing'
    $active = Read-DLKeyValues (Get-DLSoloPaths).ActiveCharacter
    $classId = [int]$active['class']
    $profile = Get-Content -LiteralPath (Join-Path $script:DLTestEnv.RepoRoot 'src\mod\adapt\profile.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $className = (@($profile.classes | Where-Object { [int]$_.id -eq $classId }) | Select-Object -First 1).name
    Assert-DLNotNullOrWhiteSpace $className "class name missing for class $classId"
    $dungeonCtx = Invoke-DLSoloDungeon 'crypt-vault' 'normal' "$className\($classId\)" 'Ruins_5x5_HR_R_P'
    $modRun = [string]$dungeonCtx.State.run
    $ctx.Mods.ModRun = $modRun
    $probeCtx = Wait-DLSolo 'qa-probe phase event/grant/count/data' 60 {
        param($c)
        return ($c.UE4 -match 'qa-probe phase lobby->dungeon') -and
            ($c.UE4 -match 'qa-probe grant=true') -and
            ($c.UE4 -match 'qa-probe count=true value=[1-9]') -and
            ($c.UE4 -match 'qa-probe data=true') -and
            ($c.UE4 -match 'inventory grant item=Id_Item_Ale_2001 qty=1')
    }
    Assert-DLMatch ([string]$probeCtx.UE4) 'qa-probe grant=true' 'grant log missing'
    Assert-DLMatch ([string]$probeCtx.UE4) 'qa-probe count=true value=[1-9]' 'count log missing'
    Assert-DLMatch ([string]$probeCtx.UE4) 'qa-probe data=true' 'data log missing'
    Assert-DLMatch ([string]$probeCtx.UE4) 'inventory grant item=Id_Item_Ale_2001 qty=1' 'grant inventory log missing'
    $events = [regex]::Matches([string]$probeCtx.UE4, 'qa-probe (phase|grant|count|data)=[^\r\n]+') | ForEach-Object { $_.Value }
    return ("run=$modRun " + (($events | Select-Object -First 5) -join ' | '))
}

Register-DLTest -Id 'solo-mod-run-extract-and-save' -Category 'mods' -Name 'Extract mod test run and save inventory' -Fixture 'solo' -Tags @('mods','extract') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    Assert-DLNotNullOrWhiteSpace ([string]$ctx.Mods.ModRun) 'mod run id missing'
    $modRun = [string]$ctx.Mods.ModRun
    $expectedRun = $modRun
    $null = Wait-DLSolo "mod run $modRun dungeon ready" 90 {
        param($c)
        return ([string]$c.State.run -eq $expectedRun) -and
            ($c.State.phase -eq 'dungeon') -and
            ($c.UE4 -match 'dungeon ready GAS=true')
    }.GetNewClosure()
    Start-Sleep -Milliseconds 1500
    $extractCtx = Invoke-DLSoloExtract $modRun 0
    Assert-DLEqual ([string]$extractCtx.State.phase) 'hall' 'hall after mod run extract'
    Assert-DLMatch ([string]$extractCtx.Solo) ("INVENTORY saved id=char-00000001 run=" + [regex]::Escape($modRun)) 'mod run save log missing'
    return "run=$modRun"
}

Register-DLTest -Id 'solo-final-db-persistence' -Category 'mods' -Name 'SQLite persists mod data, granted item, run count and progress' -Fixture 'solo' -Tags @('mods','sqlite','persistence') -Body {
    param($ctx)
    Assert-DLNotNull $ctx.Mods 'mods setup state missing'
    Stop-DLLauncherControl
    Start-Sleep -Milliseconds 1500
    $baseline = $ctx.Mods.BaselineDb
    $after = Get-DLSoloDbInfo
    $baseExtracts = @($baseline.runs | Where-Object { $_.result -eq 'extracted' }).Count
    $afterExtracts = @($after.runs | Where-Object { $_.result -eq 'extracted' }).Count
    $baseDeaths = @($baseline.runs | Where-Object { $_.result -eq 'death' }).Count
    $afterDeaths = @($after.runs | Where-Object { $_.result -eq 'death' }).Count
    Assert-DLEqual $afterExtracts ($baseExtracts + 1) 'extracted run count after mod run'
    Assert-DLEqual $afterDeaths $baseDeaths 'death count after mod run'
    $baseChar = @($baseline.characters)[0]
    $afterChar = @($after.characters)[0]
    Assert-DLNotNull $afterChar 'characters table empty after mod run'
    Assert-DLEqual ([string]$afterChar.class_id) ([string]$baseChar.class_id) 'character class after mod run'
    $baseProgress = @($baseline.progress | Where-Object { [string]$_.character_id -eq [string]$baseChar.id })[0]
    $afterProgress = @($after.progress | Where-Object { [string]$_.character_id -eq [string]$afterChar.id })[0]
    if ($baseProgress -and $afterProgress) {
        Assert-DLEqual ([string]$afterProgress.level) ([string]$baseProgress.level) 'character level after mod run'
        Assert-DLEqual ([string]$afterProgress.experience) ([string]$baseProgress.experience) 'character experience after mod run'
    }
    $probeData = @($after.modData | Where-Object { $_.namespace -eq 'qa-probe' -and $_.key -eq 'phaseSeen' })
    Assert-DLCount $probeData 1 'qa-probe phaseSeen mod_data rows'
    Assert-DLMatch ([string]$probeData[0].value) 'dungeon' 'qa-probe phaseSeen value'
    $aleOwned = @($after.items | Where-Object { $_.item_id -eq 'Id_Item_Ale_2001' -and $_.container_kind -eq 'inventory' })
    Assert-DLTrue ($aleOwned.Count -ge 1) 'granted item missing from inventory rows'
    $warehouseRows = 0
    foreach ($container in @($after.containers)) {
        if ($container.kind -eq 'warehouse') { $warehouseRows += [int]$container.item_rows }
    }
    Assert-DLEqual $warehouseRows 0 'warehouse rows after mod run'
    return "extracts=$afterExtracts deaths=$afterDeaths modData=1 aleRows=$($aleOwned.Count) warehouseRows=$warehouseRows"
}

Register-DLTest -Id 'solo-final-registry-loaded-12-disabled-1' -Category 'mods' -Name 'Persisted registry ends with 12 loaded mods and one disabled' -Fixture 'solo' -Tags @('mods','registry','persistence') -Body {
    param($ctx)
    $registryPath = Join-Path (Get-DLDataRoot) 'runtime\mod-registry.json'
    Assert-DLTrue (Test-Path -LiteralPath $registryPath -PathType Leaf) 'mod-registry.json missing after stop'
    $reg = [IO.File]::ReadAllText($registryPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
    $entries = @($reg.mods.PSObject.Properties)
    $loaded = @($entries | Where-Object { $_.Value.state -eq 'loaded' })
    $skin = ($entries | Where-Object { $_.Name -eq 'example-skin' }).Value
    $items = @($reg.items.PSObject.Properties.Name)
    $systems = @($reg.systems.PSObject.Properties.Name)
    Assert-DLEqual $loaded.Count 12 'loaded mod count after stop'
    Assert-DLEqual ([string]$skin.state) 'disabled' 'example-skin final state'
    Assert-DLTrue ($items -contains 'qa-probe:token') 'registry missing qa-probe item after stop'
    Assert-DLTrue ($systems -contains 'qa-probe:probe') 'registry missing qa-probe system after stop'
    return "mods=$($entries.Count) loaded=$($loaded.Count) skin=$($skin.state)"
}
