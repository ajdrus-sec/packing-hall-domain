[CmdletBinding()]
param([switch]$Apply, [switch]$IsolatedLab)
$ErrorActionPreference = 'Stop'
$plan = & "$PSScriptRoot\Plan.ps1"
if (-not $Apply) { return $plan }
if (-not $IsolatedLab) { throw 'Confirm that the VM is on an isolated private switch.' }
. "$PSScriptRoot\Guard.ps1"
Assert-HallServer $plan
Import-Module ActiveDirectory, DhcpServer, DnsServer, GroupPolicy
$domain = Get-ADDomain -Server localhost
if ($domain.DNSRoot -ne $plan.Domain -or (Get-CimInstance Win32_ComputerSystem).DomainRole -ne 5) {
    throw 'Expected the primary controller of hall.test.'
}
$fqdn = "$($plan.Server).$($plan.Domain)"
$base = $plan.Base
$people = "OU=People,$base"
$groups = "OU=Groups,$base"
$workstations = "OU=Workstations,$base"
$tag = 'Packing Hall Lab'
$roles = @('GG-Packing','GG-Quality')
$scopes = @(Get-DhcpServerv4Scope)
if ($scopes.Count -gt 1) { throw 'Unexpected DHCP scopes' }
if ($scopes.Count -eq 1) {
    $s = $scopes[0]
    if ($s.Name -ne $tag -or "$($s.ScopeId)" -ne $plan.Scope -or
        "$($s.StartRange)" -ne $plan.Start -or "$($s.EndRange)" -ne $plan.End -or
        "$($s.SubnetMask)" -ne $plan.Mask) { throw 'Existing scope differs from the lab plan' }
}
$records = @(Get-DnsServerResourceRecord -ZoneName $plan.Domain -RRType A |
    Where-Object HostName -eq 'handover')
if ($records.Count -gt 1 -or ($records.Count -and "$($records[0].RecordData.IPv4Address)" -ne $plan.Address)) {
    throw 'Conflicting handover A record'
}

function Confirm-LabOU([string]$Name, [string]$Parent) {
    $ou = Get-ADOrganizationalUnit -SearchBase $Parent -SearchScope OneLevel -Filter "Name -eq '$Name'" -Properties Description
    if (-not $ou) {
        New-ADOrganizationalUnit -Name $Name -Path $Parent -Description $tag
    } elseif ($ou.Description -ne $tag) { throw "Unmanaged OU: $Name" }
}

Confirm-LabOU 'Hall' $domain.DistinguishedName
foreach ($name in 'People','Groups','Workstations') { Confirm-LabOU $name $base }
foreach ($role in $roles) {
    $group = Get-ADGroup -Filter "SamAccountName -eq '$role'" -Properties Description
    if (-not $group) {
        New-ADGroup -Name $role -SamAccountName $role -GroupScope Global -GroupCategory Security -Path $groups -Description $tag
    } elseif ($group.DistinguishedName -ne "CN=$role,$groups" -or $group.Description -ne $tag -or
              $group.GroupScope -ne 'Global' -or $group.GroupCategory -ne 'Security') {
        throw "Unexpected group: $role"
    }
}

foreach ($account in $plan.Accounts) {
    $login = $account.Login
    $user = Get-ADUser -Filter "SamAccountName -eq '$login'" -Properties Description,Department,MemberOf
    if (-not $user) {
        $params = @{
            Name = $login
            SamAccountName = $login
            UserPrincipalName = "$login@$($plan.Domain)"
            GivenName = $account.Given
            Surname = $account.Surname
            Department = $account.Department
            Path = $people
            Description = $tag
            Enabled = $false
        }
        New-ADUser @params
        $user = Get-ADUser -Identity $login -Properties Description,Department,MemberOf
    }
    if ($user.DistinguishedName -ne "CN=$login,$people" -or $user.Description -ne $tag -or
        $user.Department -ne $account.Department -or $user.Enabled) {
        throw "Account differs from staging plan: $login"
    }
    $target = "CN=$($account.Group),$groups"
    if (@($user.MemberOf | Where-Object { $_ -and $_ -ne $target }).Count) {
        throw "Review unexpected membership for $login"
    }
    if ($user.MemberOf -notcontains $target) {
        Add-ADGroupMember -Identity $target -Members $user
    }
}

$policy = Get-GPO -All | Where-Object DisplayName -eq $plan.Policy
if (-not $policy) {
    $policy = New-GPO -Name $plan.Policy -Comment $tag
} elseif ($policy.Description -ne $tag) { throw 'Unmanaged policy with the same name' }
Set-GPRegistryValue -Guid $policy.Id -Key $plan.Key -ValueName Site -Type String -Value $plan.Marker | Out-Null
$link = (Get-GPInheritance -Target $workstations).GpoLinks | Where-Object DisplayName -eq $plan.Policy
if (-not $link) {
    New-GPLink -Guid $policy.Id -Target $workstations -LinkEnabled Yes | Out-Null
} elseif (-not $link.Enabled) { throw 'Review the disabled policy link' }

if (-not $records.Count) {
    Add-DnsServerResourceRecordA -ZoneName $plan.Domain -Name handover -IPv4Address $plan.Address
}
if (-not $scopes.Count) {
    Add-DhcpServerv4Scope -Name $tag -StartRange $plan.Start -EndRange $plan.End -SubnetMask $plan.Mask -State InActive
}
Set-DhcpServerv4OptionValue -ScopeId $plan.Scope -DnsServer $plan.Address -DnsDomain $plan.Domain
$auth = Get-DhcpServerInDC | Where-Object DnsName -eq $fqdn
if (-not $auth) {
    Add-DhcpServerInDC -DnsName $fqdn -IPAddress $plan.Address
} elseif ("$($auth.IPAddress)" -ne $plan.Address) { throw 'DHCP authorization address differs' }
Set-DhcpServerv4Scope -ScopeId $plan.Scope -State Active
Write-Output 'Configuration submitted. Run the server checks before starting PACK01.'
