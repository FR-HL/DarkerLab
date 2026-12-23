# Lightweight test registry and assertions for the permanent DarkerLab test module.
# PowerShell 5.1 compatible; no external test framework required.

$script:DLTestRegistry = New-Object System.Collections.ArrayList
$script:DLFixtureRegistry = @{}

function Register-DLFixture {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [scriptblock]$Setup = { param($Context) },
        [scriptblock]$Teardown = { param($Context) }
    )
    if ($script:DLFixtureRegistry.ContainsKey($Name)) {
        throw "duplicate fixture: $Name"
    }
    $script:DLFixtureRegistry[$Name] = [pscustomobject]@{
        Name = $Name
        Setup = $Setup
        Teardown = $Teardown
    }
}

function Register-DLTest {
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Category,
        [Parameter(Mandatory = $true)][string]$Name,
        [string]$Description = '',
        [string]$Fixture = '',
        [string[]]$Tags = @(),
        [scriptblock]$Body
    )
    if (-not $Body) { throw "test $Id has no body" }
    if ($Id -notmatch '^[a-z0-9][a-z0-9._-]*$') { throw "invalid test id: $Id" }
    if (@($script:DLTestRegistry | Where-Object { $_.Id -eq $Id }).Count -gt 0) {
        throw "duplicate test id: $Id"
    }
    $script:DLTestRegistry.Add([pscustomobject]@{
        Id = $Id
        Category = $Category
        Name = $Name
        Description = $Description
        Fixture = $Fixture
        Tags = @($Tags)
        Body = $Body
    }) | Out-Null
}

function Skip-DLTest {
    param([Parameter(Mandatory = $true)][string]$Reason)
    $error = New-Object System.Exception ("SKIP: " + $Reason)
    $error.Data['DLTestSkip'] = $true
    throw $error
}

function Assert-DLTrue {
    param([Parameter(Mandatory = $true)][bool]$Condition, [string]$Message = 'expected true')
    if (-not $Condition) { throw $Message }
}

function Assert-DLEqual {
    param($Actual, $Expected, [string]$Message = '')
    if ($Actual -ne $Expected) {
        $prefix = if ($Message) { $Message + ': ' } else { '' }
        throw ("{0}expected '{1}', got '{2}'" -f $prefix, [string]$Expected, [string]$Actual)
    }
}

function Assert-DLNotEqual {
    param($Actual, $Unexpected, [string]$Message = '')
    if ($Actual -eq $Unexpected) {
        $prefix = if ($Message) { $Message + ': ' } else { '' }
        throw ("{0}did not expect '{1}'" -f $prefix, [string]$Unexpected)
    }
}

function Assert-DLMatch {
    param([AllowNull()]$Text, [Parameter(Mandatory = $true)][string]$Pattern, [string]$Message = '')
    if ([string]$Text -notmatch $Pattern) {
        $prefix = if ($Message) { $Message + ': ' } else { '' }
        $sample = [string]$Text
        if ($sample.Length -gt 300) { $sample = $sample.Substring(0, 300) + '...' }
        throw ("{0}text did not match /{1}/; text={2}" -f $prefix, $Pattern, $sample)
    }
}

function Assert-DLNotMatch {
    param([AllowNull()]$Text, [Parameter(Mandatory = $true)][string]$Pattern, [string]$Message = '')
    if ([string]$Text -match $Pattern) {
        $prefix = if ($Message) { $Message + ': ' } else { '' }
        throw ("{0}text unexpectedly matched /{1}/" -f $prefix, $Pattern)
    }
}

function Assert-DLNotNull {
    param($Value, [string]$Message = 'expected non-null value')
    if ($null -eq $Value) { throw $Message }
}

function Assert-DLNotNullOrWhiteSpace {
    param([AllowNull()][string]$Value, [string]$Message = 'expected non-empty string')
    if ([string]::IsNullOrWhiteSpace($Value)) { throw $Message }
}

function Assert-DLThrows {
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Body,
        [string]$Pattern = '',
        [string]$Message = 'expected exception'
    )
    $threw = $false
    $text = ''
    try {
        & $Body | Out-Null
    } catch {
        $threw = $true
        $text = $_.Exception.Message
    }
    if (-not $threw) { throw $Message }
    if ($Pattern -and $text -notmatch $Pattern) {
        throw ("{0}: exception did not match /{1}/; text={2}" -f $Message, $Pattern, $text)
    }
    return $text
}

function Assert-DLCount {
    param($Collection, [int]$Expected, [string]$Message = '')
    $count = @($Collection).Count
    if ($count -ne $Expected) {
        $prefix = if ($Message) { $Message + ': ' } else { '' }
        throw ("{0}expected count {1}, got {2}" -f $prefix, $Expected, $count)
    }
}
