# Run inside the server VM. Without -Apply this only reads the local CSV.
[CmdletBinding()]
param([switch]$Apply, [switch]$IsolatedLab)
$ErrorActionPreference = 'Stop'
$plan = & "$PSScriptRoot\Plan.ps1"
if (-not $Apply) { return $plan }
if (-not $IsolatedLab) { throw 'Confirm that the VM is on an isolated private switch.' }
. "$PSScriptRoot\Guard.ps1"
Assert-HallServer $plan
$machine = Get-CimInstance Win32_ComputerSystem
if ($machine.PartOfDomain) { throw 'Forest creation requires a standalone server.' }

$result = Install-WindowsFeature -Name AD-Domain-Services, DNS, DHCP, GPMC -IncludeManagementTools
if (-not $result.Success) { throw 'Role installation failed. Inspect Server Manager.' }
if ($result.RestartNeeded -eq 'Yes') { throw 'Restart the VM and repeat this phase.' }
$recovery = Read-Host 'New directory recovery (DSRM) password' -AsSecureString
Install-ADDSForest -DomainName $plan.Domain -DomainNetbiosName HALL -InstallDns -SafeModeAdministratorPassword $recovery
