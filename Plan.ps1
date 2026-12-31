[CmdletBinding()]
param([string]$Roster = (Join-Path $PSScriptRoot 'roster.csv'))

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$rows = @(Import-Csv -LiteralPath $Roster -Encoding UTF8)
if ($rows.Count -lt 1 -or $rows.Count -gt 50) { throw 'Expected 1 to 50 lab accounts' }
if (($rows[0].PSObject.Properties.Name -join ',') -cne 'Login,GivenName,Surname,Department') {
    throw 'Unexpected CSV header'
}
$seen = @{}
$accounts = foreach ($row in $rows) {
    if ($row.Login -cnotmatch '^[a-z][a-z0-9]{0,8}\.[a-z][a-z0-9]{0,8}$') {
        throw "Invalid lab login: $($row.Login)"
    }
    if ($seen.ContainsKey($row.Login)) { throw "Duplicate login: $($row.Login)" }
    $seen[$row.Login] = $true
    if ($row.Department -cnotin @('Quality','Packing')) { throw 'Unknown department' }
    foreach ($value in @($row.GivenName, $row.Surname)) {
        if ($value -notmatch '^[\p{L}][\p{L} -]{0,30}$') { throw 'Invalid name' }
    }
    [pscustomobject]@{
        Login = $row.Login
        Given = $row.GivenName
        Surname = $row.Surname
        Department = $row.Department
        Group = 'GG-' + $row.Department
        Enabled = $false
    }
}
[pscustomobject]@{
    Domain = 'hall.test'
    Server = 'DC01'
    Client = 'PACK01'
    Address = '10.77.40.10'
    Scope = '10.77.40.0'
    Start = '10.77.40.100'
    End = '10.77.40.149'
    Mask = '255.255.255.0'
    Base = 'OU=Hall,DC=hall,DC=test'
    Policy = 'Hall - workstation marker'
    Key = 'HKLM\Software\Policies\HallLab'
    Marker = 'PackingHall-v1'
    Accounts = @($accounts)
}
