# Read-only server acceptance checks.
$ErrorActionPreference = 'Stop'
$plan = & "$PSScriptRoot\Plan.ps1"
. "$PSScriptRoot\Guard.ps1"
Assert-HallServer $plan
if ((Get-ADDomain).DNSRoot -ne $plan.Domain) { throw 'Wrong domain' }
foreach ($name in 'NTDS','Netlogon','DNS','DHCPServer') {
    if ((Get-Service $name).Status -ne 'Running') { throw "Stopped service: $name" }
}
foreach ($account in $plan.Accounts) {
    $user = Get-ADUser -Identity $account.Login -Properties MemberOf,Department
    $memberships = @($user.MemberOf | Where-Object { $_ })
    if ($user.Enabled -or $user.Department -ne $account.Department -or
        $user.DistinguishedName -ne "CN=$($account.Login),OU=People,$($plan.Base)" -or
        $memberships.Count -ne 1 -or $memberships[0] -ne "CN=$($account.Group),OU=Groups,$($plan.Base)") {
        throw "Review account $($account.Login)"
    }
}
"PASS services and $($plan.Accounts.Count) staged users"
$auth = Get-DhcpServerInDC | Where-Object { $_.DnsName -eq "DC01.$($plan.Domain)" -and "$($_.IPAddress)" -eq $plan.Address }
if (-not $auth) { throw 'DHCP authorization missing' }
$scope = Get-DhcpServerv4Scope -ScopeId $plan.Scope
if ($scope.State -ne 'Active' -or "$($scope.StartRange)" -ne $plan.Start -or
    "$($scope.EndRange)" -ne $plan.End -or "$($scope.SubnetMask)" -ne $plan.Mask) { throw 'Check scope' }
foreach ($id in 6,15) {
    $expected = if ($id -eq 6) { $plan.Address } else { $plan.Domain }
    $option = Get-DhcpServerv4OptionValue -ScopeId $plan.Scope -OptionId $id
    if (($option.Value -join ',') -ne $expected) { throw "Check DHCP option $id" }
}
$record = Resolve-DnsName "handover.$($plan.Domain)" -Type A -Server $plan.Address -DnsOnly
if ($record.IPAddress -notcontains $plan.Address) { throw 'DNS record mismatch' }
'PASS DHCP configuration and DNS record'
$link = (Get-GPInheritance -Target "OU=Workstations,$($plan.Base)").GpoLinks |
    Where-Object { $_.DisplayName -eq $plan.Policy -and $_.Enabled }
$value = Get-GPRegistryValue -Name $plan.Policy -Key $plan.Key -ValueName Site
if (-not $link -or $value.Value -ne $plan.Marker) { throw 'Check workstation policy' }
'PASS GPO definition and OU link. Test actual application on PACK01.'
