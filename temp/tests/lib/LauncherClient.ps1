# Launcher named-pipe control client and lifecycle helpers.

function Get-DLLauncherPipeName {
    $root = if ($script:DLTestEnv -and $script:DLTestEnv.RepoRoot) { [string]$script:DLTestEnv.RepoRoot } else { '' }
    if ([string]::IsNullOrWhiteSpace($root)) { throw 'launcher test repository root is not resolved' }
    $normalized = $root.Replace('\', '/').TrimEnd('/').ToLowerInvariant()
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $hash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($normalized)))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
    return 'DarkerLabLauncher-' + $hash.Substring(0, 24)
}

if (-not ('DarkerLab.Testing.SnapshotFilter' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Text;

namespace DarkerLab.Testing
{
    public static class SnapshotFilter
    {
        static void SkipWs(string s, ref int i)
        {
            while (i < s.Length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n')) i++;
        }

        static string ReadString(string s, ref int i)
        {
            SkipWs(s, ref i);
            if (i >= s.Length || s[i] != '"') return null;
            int start = i;
            i++;
            var sb = new StringBuilder();
            while (i < s.Length)
            {
                char c = s[i++];
                if (c == '"') break;
                if (c == '\\' && i < s.Length)
                {
                    char e = s[i++];
                    switch (e)
                    {
                        case '"': sb.Append('"'); break;
                        case '\\': sb.Append('\\'); break;
                        case '/': sb.Append('/'); break;
                        case 'b': sb.Append('\b'); break;
                        case 'f': sb.Append('\f'); break;
                        case 'n': sb.Append('\n'); break;
                        case 'r': sb.Append('\r'); break;
                        case 't': sb.Append('\t'); break;
                        default: sb.Append(e); break;
                    }
                }
                else sb.Append(c);
            }
            return sb.ToString();
        }

        static int SkipValue(string s, int i)
        {
            SkipWs(s, ref i);
            if (i >= s.Length) return i;
            char c = s[i];
            if (c == '"')
            {
                i++;
                while (i < s.Length)
                {
                    char ch = s[i++];
                    if (ch == '\\') { if (i < s.Length) i++; }
                    else if (ch == '"') break;
                }
                return i;
            }
            if (c == '{' || c == '[')
            {
                int depth = 0;
                bool inString = false;
                while (i < s.Length)
                {
                    char ch = s[i++];
                    if (inString)
                    {
                        if (ch == '\\') { if (i < s.Length) i++; }
                        else if (ch == '"') inString = false;
                        continue;
                    }
                    if (ch == '"') { inString = true; continue; }
                    if (ch == '{' || ch == '[') depth++;
                    else if (ch == '}' || ch == ']') { depth--; if (depth == 0) break; }
                }
                return i;
            }
            while (i < s.Length && s[i] != ',' && s[i] != '}' && s[i] != ']') i++;
            return i;
        }

        // Copy only the named direct members of one JSON object range.
        static string FilterObjectRange(string s, int start, int limit, HashSet<string> fields, out bool ok)
        {
            ok = false;
            int i = start;
            SkipWs(s, ref i);
            if (i >= limit || s[i] != '{') return null;
            i++;
            var sb = new StringBuilder();
            sb.Append('{');
            bool first = true;
            while (i < limit)
            {
                SkipWs(s, ref i);
                if (i < limit && s[i] == '}') { ok = true; sb.Append('}'); return sb.ToString(); }
                if (i < limit && s[i] == ',') { i++; continue; }
                string key = ReadString(s, ref i);
                if (key == null) return null;
                SkipWs(s, ref i);
                if (i >= limit || s[i] != ':') return null;
                i++;
                SkipWs(s, ref i);
                int valueStart = i;
                int valueEnd = SkipValue(s, i);
                if (valueEnd <= valueStart) return null;
                if (fields == null || fields.Contains(key))
                {
                    if (!first) sb.Append(',');
                    first = false;
                    sb.Append(Quote(key)).Append(':').Append(s, valueStart, valueEnd - valueStart);
                }
                i = valueEnd;
            }
            return null;
        }

        static string Quote(string value)
        {
            return "\"" + value.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
        }

        // Filter the top-level "result" object; non-success or malformed responses are returned unchanged.
        public static string SelectResultFields(string response, string[] fields)
        {
            if (string.IsNullOrEmpty(response)) return response;
            var wanted = new HashSet<string>(fields ?? new string[0]);
            int i = 0;
            SkipWs(response, ref i);
            if (i >= response.Length || response[i] != '{') return response;
            i++;
            int resultStart = -1, resultEnd = -1;
            bool okFlag = false;
            while (i < response.Length)
            {
                SkipWs(response, ref i);
                if (i < response.Length && response[i] == '}') break;
                if (i < response.Length && response[i] == ',') { i++; continue; }
                string key = ReadString(response, ref i);
                if (key == null) return response;
                SkipWs(response, ref i);
                if (i >= response.Length || response[i] != ':') return response;
                i++;
                SkipWs(response, ref i);
                int valueStart = i;
                int valueEnd = SkipValue(response, i);
                if (valueEnd <= valueStart) return response;
                if (key == "result")
                {
                    resultStart = valueStart;
                    resultEnd = valueEnd;
                }
                else if (key == "ok")
                {
                    okFlag = string.CompareOrdinal(response, valueStart, "true", 0, 4) == 0;
                }
                else if (key == "error") return response;
                i = valueEnd;
            }
            if (!okFlag || resultStart < 0) return response;
            bool parsed;
            string picked = FilterObjectRange(response, resultStart, resultEnd, wanted, out parsed);
            if (!parsed || picked == null) return response;
            return "{\"ok\":true,\"result\":" + picked + "}";
        }
    }
}
'@
}

$script:DLCompactSnapshotFields = @(
    'busy', 'config', 'connected', 'consent', 'flow', 'root', 'running',
    'scanBusy', 'sequence', 'state', 'status', 'update', 'version'
)

function Invoke-DLLauncherCallRaw {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [hashtable]$Params = @{},
        [int]$TimeoutSeconds = 30
    )
    $request = @{ method = $Method; params = $Params } | ConvertTo-Json -Depth 40 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($request)
    $client = [IO.Pipes.NamedPipeClientStream]::new('.', (Get-DLLauncherPipeName), [IO.Pipes.PipeDirection]::InOut)
    try {
        $client.Connect(5000)
        $client.Write($bytes, 0, $bytes.Length)
        $client.Flush()
        $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
        $buffer = New-Object byte[] 65536
        $memory = New-Object IO.MemoryStream
        try {
            while ($true) {
                $remaining = [int][Math]::Max(1, ($deadline - (Get-Date)).TotalMilliseconds)
                if (($deadline - (Get-Date)).TotalMilliseconds -le 0) { throw 'launcher control response timed out' }
                $task = $client.ReadAsync($buffer, 0, $buffer.Length)
                if (-not $task.Wait($remaining)) { throw 'launcher control response timed out' }
                $count = $task.Result
                if ($count -le 0) { break }
                $memory.Write($buffer, 0, $count)
            }
            $text = [Text.Encoding]::UTF8.GetString($memory.ToArray())
        } finally {
            $memory.Dispose()
        }
    } finally {
        $client.Dispose()
    }
    if ([string]::IsNullOrWhiteSpace($text)) { throw 'launcher control returned no response' }
    return [string]$text
}

function Invoke-DLLauncherCall {
    param(
        [Parameter(Mandatory = $true)][string]$Method,
        [hashtable]$Params = @{},
        [switch]$AllowError
    )
    $text = Invoke-DLLauncherCallRaw $Method $Params
    $response = $text | ConvertFrom-Json
    if (-not $AllowError -and $response.ok -ne $true) {
        throw ("launcher {0} rejected: {1}" -f $Method, [string]$response.error)
    }
    return $response
}

function Get-DLLauncherSnapshot {
    param(
        [switch]$Full,
        [string[]]$Include = @()
    )
    if ($Full -or $Include.Count -gt 0) {
        $response = Invoke-DLLauncherCall 'app.snapshot' @{}
        return $response.result
    }
    $raw = Invoke-DLLauncherCallRaw 'app.snapshot' @{ compact = $true } 20
    $fields = [string[]]$script:DLCompactSnapshotFields
    $compact = [DarkerLab.Testing.SnapshotFilter]::SelectResultFields($raw, $fields)
    $response = $compact | ConvertFrom-Json
    if ($response.ok -ne $true) {
        throw ("launcher app.snapshot rejected: {0}" -f [string]$response.error)
    }
    return $response.result
}

function Wait-DLLauncherReady {
    param([int]$TimeoutSeconds = 60)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ((Get-Date) -lt $deadline) {
        try {
            $snapshot = Get-DLLauncherSnapshot
            if ($snapshot) { return $snapshot }
        } catch { }
        Start-Sleep -Milliseconds 500
    }
    throw "launcher control pipe not ready after $TimeoutSeconds s"
}

function Start-DLLauncherControl {
    param([switch]$ShowTraining)
    if (-not (Test-Path -LiteralPath $script:DLTestEnv.LauncherExe -PathType Leaf)) {
        throw "launcher EXE missing: $($script:DLTestEnv.LauncherExe)"
    }
    if ($script:DLTestEnv.LauncherProcess -and -not $script:DLTestEnv.LauncherProcess.HasExited) {
        return $script:DLTestEnv.LauncherProcess
    }
    Stop-DLTestProcesses
    Start-Sleep -Milliseconds 500
    $args = @('--headless-smoke', '--control', '--workspace', $script:DLTestEnv.RepoRoot)
    if ($ShowTraining) { $args += '--show-training' }
    $script:DLTestEnv.LauncherProcess = Start-Process -FilePath $script:DLTestEnv.LauncherExe -ArgumentList $args -PassThru
    $null = Wait-DLLauncherReady 60
    return $script:DLTestEnv.LauncherProcess
}

function Stop-DLLauncherControl {
    param([switch]$StopGame)
    $process = $script:DLTestEnv.LauncherProcess
    if ($StopGame -or ($script:DLTestEnv.LauncherProcess)) {
        try {
            $snapshot = Get-DLLauncherSnapshot
            if ($snapshot -and $snapshot.running) {
                $null = Invoke-DLLauncherCall 'launcher.stop' @{} -AllowError
                try { $null = Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.stop } catch { }
            }
        } catch { }
    }
    if ($process -and -not $process.HasExited) {
        try { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue } catch { }
        try { $null = $process.WaitForExit(5000) } catch { }
    }
    $script:DLTestEnv.LauncherProcess = $null
    Stop-DLTestProcesses
    Start-Sleep -Milliseconds 300
}

function Wait-DLLauncherIdle {
    param([int]$TimeoutSeconds = 120)
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $waitStarted = Get-Date
    while ((Get-Date) -lt $deadline) {
        $snapshot = Get-DLLauncherSnapshot
        if ($snapshot) {
            $pending = 0
            if ($snapshot.state -and $snapshot.state.PSObject.Properties['pending_commands']) {
                $pending = [int]$snapshot.state.pending_commands
            }
            if (-not $snapshot.flow.active -and -not $snapshot.busy -and -not $snapshot.scanBusy -and -not $snapshot.sequence -and $pending -eq 0) {
                return $snapshot
            }
        }
        $elapsed = ((Get-Date) - $waitStarted).TotalSeconds
        Start-Sleep -Milliseconds ($(if ($elapsed -lt 2) { 250 } elseif ($elapsed -lt 10) { 500 } else { 900 }))
    }
    throw "launcher did not become idle after $TimeoutSeconds s"
}

function Wait-DLLauncherCondition {
    param(
        [Parameter(Mandatory = $true)][string]$Description,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [Parameter(Mandatory = $true)][scriptblock]$Predicate
    )
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $waitStarted = Get-Date
    while ((Get-Date) -lt $deadline) {
        try {
            $snapshot = Get-DLLauncherSnapshot
            if ($snapshot -and (& $Predicate $snapshot)) { return $snapshot }
        } catch { }
        $elapsed = ((Get-Date) - $waitStarted).TotalSeconds
        Start-Sleep -Milliseconds ($(if ($elapsed -lt 3) { 300 } elseif ($elapsed -lt 15) { 600 } else { 1000 }))
    }
    $last = $null
    try { $last = Get-DLLauncherSnapshot } catch { }
    $detail = if ($last) { ($last | ConvertTo-Json -Depth 5 -Compress) } else { 'no snapshot' }
    throw "timed out waiting for $Description ($TimeoutSeconds s); snapshot=$detail"
}

function Initialize-DLLauncherForTraining {
    $null = Invoke-DLLauncherCall 'app.consent' @{ accepted = $true }
    $null = Invoke-DLLauncherCall 'launcher.initialize' @{}
    $null = Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.idle
    $values = @{
        SourcePath = $script:DLTestEnv.SourceGame
        TargetPath = $script:DLTestEnv.TargetGame
        soloMode = $false
    }
    $null = Invoke-DLLauncherCall 'config.save' @{ values = $values }
    $null = Wait-DLLauncherIdle -TimeoutSeconds 120
}

function Initialize-DLLauncherForSolo {
    $null = Invoke-DLLauncherCall 'app.consent' @{ accepted = $true }
    $null = Invoke-DLLauncherCall 'launcher.initialize' @{}
    $null = Wait-DLLauncherIdle -TimeoutSeconds $script:DLTestEnv.Timeouts.idle
    $values = @{
        SourcePath = $script:DLTestEnv.SourceGame
        TargetPath = $script:DLTestEnv.TargetGame
        soloMode = $true
    }
    $null = Invoke-DLLauncherCall 'config.save' @{ values = $values }
    $null = Wait-DLLauncherIdle -TimeoutSeconds 120
}
