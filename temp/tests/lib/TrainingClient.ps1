# Training camp command helpers built on the launcher named-pipe control API.

function Get-DLTrainingSnapshot {
    return Get-DLLauncherSnapshot
}

function Send-DLTrainingCommand {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [int]$TimeoutSeconds = 0
    )
    if ($TimeoutSeconds -le 0) { $TimeoutSeconds = $script:DLTestEnv.Timeouts.command }
    $response = Invoke-DLLauncherCall 'training.send' @{ command = $Command }
    $null = $response
    $snapshot = Wait-DLLauncherIdle -TimeoutSeconds $TimeoutSeconds
    return $snapshot
}

function Require-DLTrainingOk {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [int]$TimeoutSeconds = 0
    )
    $snapshot = Send-DLTrainingCommand $Command $TimeoutSeconds
    $state = $snapshot.state
    if (-not $snapshot.running -or -not $snapshot.connected) {
        throw ("training command '{0}' lost game/bridge (running={1} connected={2} sequence={3} pending={4} status={5} error={6} detail={7}) :: {8}" -f $Command, $snapshot.running, $snapshot.connected, $snapshot.sequence, $snapshot.state.pending_commands, $state.command_status, $state.command_error, (Get-DLTrainingStateText $snapshot), (Get-DLProcessDiagnostic))
    }
    if ($state.command_status -ne 'ok') {
        throw ("training command '{0}' status={1} error={2} ack={3}:{4} raw={5} effect={6}/{7} detail={8}" -f $Command, $state.command_status, $state.command_error, $state.last_ack_status, $state.last_ack_message, $state.raw_action, $state.command_effect_status, $state.command_effect_kind, $state.command_effect_detail)
    }
    return $snapshot
}

function Require-DLTrainingError {
    param(
        [Parameter(Mandatory = $true)][string]$Command,
        [int]$TimeoutSeconds = 60
    )
    $response = Invoke-DLLauncherCall 'training.send' @{ command = $Command } -AllowError
    if ($response.ok -ne $true) { return [string]$response.error }
    $snapshot = Wait-DLLauncherIdle -TimeoutSeconds $TimeoutSeconds
    $state = $snapshot.state
    if ($state.command_status -ne 'error' -and $state.last_ack_status -ne 'error') {
        throw ("training command '{0}' unexpectedly succeeded: {1}" -f $Command, $state.raw_action)
    }
    return [string]$state.command_error
}

function Get-DLTrainingModelText {
    param(
        [Parameter(Mandatory = $true)]$Snapshot,
        [Parameter(Mandatory = $true)][string]$Name
    )
    $modelSource = $Snapshot
    if (-not $Snapshot.PSObject.Properties['models']) {
        $modelSource = Get-DLLauncherSnapshot -Include @('models')
    }
    if (-not $modelSource.models) { return '' }
    $property = $modelSource.models.PSObject.Properties[$Name]
    if ($property) { return [string]$property.Value }
    return ''
}

function Get-DLTrainingStateText {
    param([Parameter(Mandatory = $true)]$Snapshot)
    $state = $Snapshot.state
    return (@($state.raw_action, $state.command_detail, $state.command_error, $state.status_detail) -join ' | ')
}
