# Training camp command allowlist, logs and launcher stop/check/restart lifecycle.

Register-DLTest -Id 'training-invalid-command-rejected' -Category 'training' -Name 'Unknown training command rejected' -Fixture 'training' -Tags @('training','errors') -Body {
    $response = Invoke-DLLauncherCall 'training.send' @{ command = 'bogus-command' } -AllowError
    Assert-DLTrue ($response.ok -eq $false) 'unknown training command should be rejected'
    Assert-DLMatch ([string]$response.error) '训练命令无效|Training command invalid' "unexpected rejection: $($response.error)"
    Assert-DLNotMatch ([string]$response.error) '桥未连接|not connected' 'bridge disconnected instead of allowlist rejection'
    return "backend rejected: $($response.error)"
}

Register-DLTest -Id 'training-unified-logs-available' -Category 'training' -Name 'Unified logs readable after training session' -Fixture 'training' -Tags @('training','diagnostics') -Body {
    $logs = (Invoke-DLLauncherCall 'logs.read' @{}).result
    Assert-DLNotNullOrWhiteSpace ([string]$logs.text) 'logs.read returned empty text'
    $logPath = Join-Path (Get-DLDataRoot) 'runtime\DarkerLab.txt'
    Assert-DLTrue (Test-Path -LiteralPath $logPath -PathType Leaf) "unified log missing: $logPath"
    $content = [IO.File]::ReadAllText($logPath, [Text.Encoding]::UTF8)
    Assert-DLMatch $content 'Training|训练|launcher' 'unified log missing launcher section'
    return "logs.read chars=$(([string]$logs.text).Length); unified=$([IO.FileInfo]::new($logPath).Length) bytes"
}

Register-DLTest -Id 'training-launcher-stop-check-restart' -Category 'training' -Name 'Stop training, check package, restart and reconnect' -Fixture 'training' -Tags @('training','launcher','lifecycle') -Body {
    $null = Invoke-DLLauncherCall 'launcher.stop' @{}
    $stopped = Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.stop
    Assert-DLTrue ($stopped.running -eq $false) 'launcher still reports running=true after stop'
    $null = Invoke-DLLauncherCall 'launcher.check' @{}
    $checked = Wait-DLLauncherIdle -TimeoutSeconds 180
    Assert-DLTrue ($checked.flow.ready -eq $true) ("post-stop check not ready: " + ($checked.flow | ConvertTo-Json -Compress))
    $null = Invoke-DLLauncherCall 'launcher.start' @{}
    $null = Wait-DLLauncherIdle -TimeoutSeconds 300
    $ready = Wait-DLLauncherCondition 'training restart ready' 180 {
        param($r)
        return $r.running -eq $true -and $r.connected -eq $true -and $r.state.has_player -eq '1' -and $r.state.phase -eq 'room_ready'
    }
    return "stop -> check ready -> restart ready; class=$($ready.state.class_name) phase=$($ready.state.phase)"
}
