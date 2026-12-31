# No AD module, local administrator or live network required.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$script:passed = 0

function Assert-Case([string]$Label, [bool]$Condition) {
    if (-not $Condition) { throw "FAIL $Label" }
    $script:passed++
    Write-Host "PASS $Label"
}

function Assert-Refused([string]$Label, [scriptblock]$Action, [string]$Reason) {
    $message = ''
    try { & $Action | Out-Null } catch { $message = $_.Exception.Message }
    if ($message -notlike "*$Reason*") { throw "$Label expected '$Reason', got '$message'" }
    Assert-Case $Label $true
}

foreach ($file in Get-ChildItem -LiteralPath $root -Filter '*.ps1') {
    $tokens = $null
    $errors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
    if ($errors.Count -gt 0) { throw ($errors | Out-String) }
    Assert-Case "Parse $($file.Name)" $true
}

$previewVMs = @(& "$root\Host.ps1")
Assert-Case 'Host defaults to two VM plans' ($previewVMs.Count -eq 2 -and $previewVMs[1].Name -eq 'Hall-PACK01')
$plan = & "$root\Plan.ps1"
Assert-Case 'Four accounts' ($plan.Accounts.Count -eq 4)
Assert-Case 'Disabled staging' (@($plan.Accounts | Where-Object Enabled).Count -eq 0)
Assert-Case 'Two operators' (@($plan.Accounts | Where-Object Group -eq 'GG-Packing').Count -eq 2)
Assert-Case 'Quality assignment' ($plan.Accounts[0].Group -eq 'GG-Quality')
Assert-Case 'Server outside lease pool' ($plan.Address -eq '10.77.40.10' -and $plan.Start -eq '10.77.40.100' -and $plan.End -eq '10.77.40.149')
foreach ($phase in 'Forest','Configure','Client') {
    $preview = & "$root\$phase.ps1"
    Assert-Case "$phase defaults to preview" ($preview.Domain -eq 'hall.test')
}
foreach ($phase in 'Forest','Configure') {
    Assert-Refused "$phase guard" { & "$root\$phase.ps1" -Apply } 'isolated private switch'
}
$temp = [IO.Path]::GetTempFileName()
try {
    $header = 'Login,GivenName,Surname,Department'
    $entry = 'elin.berg,Elin,Berg,Quality'
    foreach ($sample in @(
        @{Rows=@($header); Error='1 to 50'},
        @{Rows=@($header,$entry,$entry); Error='Duplicate login'},
        @{Rows=@($header,'elin.berg,Elin,Berg,Admin'); Error='Unknown department'},
        @{Rows=@($header,'wrong,Elin,Berg,Quality'); Error='Invalid lab login'},
        @{Rows=@($header,'elin.berg,,Berg,Quality'); Error='Invalid name'},
        @{Rows=@('Login,GivenName,Surname,Role',$entry); Error='Unexpected CSV header'}
    )) {
        $sample.Rows | Set-Content -LiteralPath $temp -Encoding UTF8
        Assert-Refused $sample.Error { & "$root\Plan.ps1" -Roster $temp } $sample.Error
    }
} finally { Remove-Item -LiteralPath $temp }

# Scope these substitutes to a child scope. Never call Join in the test.
& {
    $oldName = $env:COMPUTERNAME
    try {
        $env:COMPUTERNAME = 'PACK01'
        $nic = [pscustomobject]@{ DHCPEnabled=$true; DHCPServer='10.77.40.10'; DNSDomain='hall.test' }
        $pc = [pscustomobject]@{
            Model='Virtual Machine'; Manufacturer='Microsoft Corporation'
            DomainRole=1; PartOfDomain=$true; Domain='hall.test'
        }
        $srvFixture = [pscustomobject]@{ Type='SRV'; NameTarget='dc01.hall.test.' }
        $dns = [pscustomobject]@{ ServerAddresses=@('10.77.40.10') }
        $fixture = @{ Marker='PackingHall-v1'; Trust=$true; Routed=$false }
        function Get-CimInstance($ClassName,$Filter) {
            if ($ClassName -eq 'Win32_ComputerSystem') { return $pc }
            if ($ClassName -eq 'Win32_NetworkAdapterConfiguration') { return $nic }
            throw 'Unexpected class'
        }
        function Get-NetAdapter { [pscustomobject]@{ Status='Up'; ifIndex=7 } }
        function Get-NetRoute { if ($fixture.Routed) { [pscustomobject]@{ DestinationPrefix='0.0.0.0/0' } } }
        function Get-NetIPAddress($InterfaceIndex,$AddressFamily) {
            [pscustomobject]@{ PrefixOrigin='Dhcp'; PrefixLength=24; IPAddress='10.77.40.108' }
        }
        function Get-DnsClientServerAddress($InterfaceIndex,$AddressFamily) { $dns }
        function Resolve-DnsName($Name,$Type,[switch]$DnsOnly) {
            if ($Type -eq 'SRV') { return $srvFixture }
            [pscustomobject]@{ IPAddress='10.77.40.10' }
        }
        function Test-ComputerSecureChannel { $fixture.Trust }
        function Get-ItemPropertyValue($Path,$Name) { $fixture.Marker }
        $check = { & "$root\Client.ps1" -Phase Verify }
        $messages = @(& $check)
        Assert-Case 'Simulated healthy client' ($messages.Count -eq 2)
        $fixture.Routed = $true
        Assert-Refused 'Routed guest' $check 'Unexpected default route'
        $fixture.Routed = $false
        $nic.DHCPServer = '10.77.40.11'
        Assert-Refused 'Wrong DHCP source' $check 'lease source'
        $nic.DHCPServer = '10.77.40.10'
        $dns.ServerAddresses = @('10.77.40.11')
        Assert-Refused 'Wrong resolver' $check 'option 006'
        $dns.ServerAddresses = @('10.77.40.10')
        $nic.DNSDomain = 'other.test'
        Assert-Refused 'Wrong suffix' $check 'option 015'
        $nic.DNSDomain = 'hall.test'
        $srvFixture.NameTarget = 'other.hall.test.'
        Assert-Refused 'Wrong controller' $check 'SRV records'
        $srvFixture.NameTarget = 'dc01.hall.test.'
        $fixture.Trust = $false
        Assert-Refused 'Failed trust' $check 'domain trust'
        $fixture.Trust = $true
        $fixture.Marker = 'old'
        Assert-Refused 'Stale policy' $check 'computer OU'
    } finally { $env:COMPUTERNAME = $oldName }
}
Write-Host "$script:passed offline checks passed"
