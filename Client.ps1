[CmdletBinding()]
param([ValidateSet('Plan','Preflight','Join','Verify')][string]$Phase = 'Plan',
      [switch]$IsolatedLab)
$ErrorActionPreference = 'Stop'
$plan = & "$PSScriptRoot\Plan.ps1"
if ($Phase -eq 'Plan') { return $plan }
if ($env:COMPUTERNAME -ne $plan.Client) { throw 'Expected PACK01' }
$pc = Get-CimInstance Win32_ComputerSystem
if ($pc.Model -ne 'Virtual Machine' -or $pc.Manufacturer -ne 'Microsoft Corporation' -or $pc.DomainRole -gt 1) {
    throw 'Expected a Hyper-V workstation guest'
}
$nics = @(Get-NetAdapter)
if ($nics.Count -ne 1 -or $nics[0].Status -ne 'Up') { throw 'Check the private switch and adapter' }
if (Get-NetRoute | Where-Object { $_.DestinationPrefix -in @('0.0.0.0/0','::/0') }) { throw 'Unexpected default route' }
$index = $nics[0].ifIndex
$config = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "InterfaceIndex=$index"
$ip = @(Get-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4)
$dns = (Get-DnsClientServerAddress -InterfaceIndex $index -AddressFamily IPv4).ServerAddresses
if (-not $config.DHCPEnabled -or $config.DHCPServer -ne $plan.Address -or
    $ip.Count -ne 1 -or $ip[0].PrefixOrigin -ne 'Dhcp' -or $ip[0].PrefixLength -ne 24 -or
    $ip[0].IPAddress -notmatch '^10\.77\.40\.1[0-4][0-9]$') { throw 'Check lease source, subnet and scope' }
if (($dns -join ',') -ne $plan.Address) { throw 'Check DHCP option 006' }
if ($config.DNSDomain -ne $plan.Domain) { throw 'Check DHCP option 015' }
$record = Resolve-DnsName "handover.$($plan.Domain)" -Type A -DnsOnly
if ($record.IPAddress -notcontains $plan.Address) { throw 'Check the handover A record' }
$locator = Resolve-DnsName "_ldap._tcp.dc._msdcs.$($plan.Domain)" -Type SRV -DnsOnly
$targets = @($locator | Where-Object Type -eq 'SRV' | ForEach-Object { $_.NameTarget.TrimEnd('.') })
if ($targets -notcontains "$($plan.Server).$($plan.Domain)") { throw 'Check domain controller SRV records' }
"PASS DHCP, DNS and domain discovery on $($ip[0].IPAddress)"
if ($Phase -eq 'Join') {
    if (-not $IsolatedLab -or $pc.PartOfDomain) { throw 'Join only an isolated workgroup client' }
    $credential = Get-Credential -Message 'Account authorized to join the lab domain'
    Add-Computer -DomainName $plan.Domain -OUPath "OU=Workstations,$($plan.Base)" -Credential $credential -Restart
}
if ($Phase -eq 'Verify') {
    if (-not $pc.PartOfDomain -or $pc.Domain -ne $plan.Domain) { throw 'Unexpected domain' }
    if (-not (Test-ComputerSecureChannel)) { throw 'Check domain trust and time synchronization' }
    $value = Get-ItemPropertyValue -Path 'HKLM:\Software\Policies\HallLab' -Name Site
    if ($value -ne $plan.Marker) { throw 'Check the computer OU and gpresult /scope computer /r' }
    'PASS domain, secure channel and workstation marker'
}
