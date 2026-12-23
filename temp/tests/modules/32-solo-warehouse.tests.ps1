# Solo warehouse roundtrip and SQLite warehouse row verification.

Register-DLTest -Id 'solo-warehouse-store' -Category 'solo' -Name 'Store one owned item into warehouse' -Fixture 'solo' -Tags @('solo','warehouse','sqlite') -Body {
    $db = Get-DLSoloDbInfo
    $owned = @($db.items | Where-Object { $_.container_kind -eq 'inventory' -and [int]$_.quantity -ge 1 }) | Select-Object -First 1
    Assert-DLNotNull $owned 'no owned inventory item available for warehouse test'
    $itemId = [string]$owned.item_id
    Clear-DLSoloLogs
    Send-DLSoloRaw "warehouse store $itemId 1"
    $expectedItem = $itemId
    $ctx = Wait-DLSolo 'warehouse store' 40 ({
        param($c)
        return ($c.Solo -match ("WAREHOUSE store id=char-00000001 item=" + [regex]::Escape($expectedItem) + " qty=1 ok=1")) -and
            ($c.UE4 -match 'warehouse synced action=store')
    }.GetNewClosure())
    $dbAfter = Get-DLSoloDbInfo
    $warehouseRows = 0
    foreach ($container in @($dbAfter.containers)) {
        if ($container.kind -eq 'warehouse') { $warehouseRows = [int]$container.item_rows }
    }
    Assert-DLEqual $warehouseRows 1 'warehouse item rows after store'
    Assert-DLMatch ([string]$ctx.UE4) 'warehouse synced action=store' 'warehouse sync log missing'
    return "item=$itemId dbWarehouseRows=$warehouseRows"
}

Register-DLTest -Id 'solo-warehouse-list' -Category 'solo' -Name 'Warehouse list returns saved row and syncs' -Fixture 'solo' -Tags @('solo','warehouse') -Body {
    Clear-DLSoloLogs
    Send-DLSoloRaw 'warehouse list'
    $ctx = Wait-DLSolo 'warehouse list' 30 {
        param($c)
        return ($c.UE4 -match 'warehouse list items=') -and ($c.Solo -match 'WAREHOUSE list') -and ($c.UE4 -match 'warehouse synced action=list')
    }
    return 'warehouse list synced'
}

Register-DLTest -Id 'solo-warehouse-take' -Category 'solo' -Name 'Take item back from warehouse and clear DB row' -Fixture 'solo' -Tags @('solo','warehouse','sqlite') -Body {
    $db = Get-DLSoloDbInfo
    $stored = @($db.items | Where-Object { $_.container_kind -eq 'warehouse' -and [int]$_.quantity -ge 1 }) | Select-Object -First 1
    Assert-DLNotNull $stored 'no warehouse item found to take'
    $itemId = [string]$stored.item_id
    Clear-DLSoloLogs
    Send-DLSoloRaw "warehouse take $itemId 1"
    $expectedItem = $itemId
    $ctx = Wait-DLSolo 'warehouse take' 40 ({
        param($c)
        return ($c.Solo -match ("WAREHOUSE take id=char-00000001 item=" + [regex]::Escape($expectedItem) + " qty=1 ok=1")) -and
            ($c.UE4 -match 'warehouse synced action=take')
    }.GetNewClosure())
    $dbAfter = Get-DLSoloDbInfo
    $warehouseRows = 0
    foreach ($container in @($dbAfter.containers)) {
        if ($container.kind -eq 'warehouse') { $warehouseRows = [int]$container.item_rows }
    }
    Assert-DLEqual $warehouseRows 0 'warehouse item rows after take'
    Assert-DLMatch ([string]$ctx.Solo) 'WAREHOUSE take' 'warehouse take log missing'
    return "item=$itemId dbWarehouseRows=$warehouseRows"
}
