# Run on a Hyper-V host. Creates powered-off guests only, each with a fresh disk.
[CmdletBinding(SupportsShouldProcess=$true)]
param(
    [string]$ServerIso,
    [string]$ClientIso,
    [string]$Destination,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
$switchName = 'Hall-Private'
$guests = @(
    [pscustomobject]@{ Name='Hall-DC01'; Memory=4GB; Disk=64GB; Iso=$ServerIso }
    [pscustomobject]@{ Name='Hall-PACK01'; Memory=6GB; Disk=80GB; Iso=$ClientIso }
)
if (-not $Apply) { return $guests }
if (-not $Destination -or $Destination -notmatch '^[A-Za-z]:\\' -or
    (Test-Path -LiteralPath $Destination)) { throw 'Choose a new absolute local directory' }
Import-Module Hyper-V
if (Get-VMSwitch | Where-Object Name -eq $switchName) { throw 'Switch name already in use' }
$existing = @(Get-VM | Select-Object -ExpandProperty Name)
foreach ($guest in $guests) {
    if ($guest.Name -in $existing) { throw "VM already exists: $($guest.Name)" }
    if (-not $guest.Iso -or $guest.Iso -notmatch '^[A-Za-z]:\\.+\.iso$' -or
        -not (Test-Path -LiteralPath $guest.Iso -PathType Leaf)) { throw "Supply local ISO for $($guest.Name)" }
}
if (-not $PSCmdlet.ShouldProcess($Destination,'Create a private switch and two powered-off VMs')) { return }
New-Item -ItemType Directory -Path $Destination | Out-Null
New-VMSwitch -Name $switchName -SwitchType Private | Out-Null
foreach ($guest in $guests) {
    $spec = @{
        Name = $guest.Name
        Generation = 2
        MemoryStartupBytes = $guest.Memory
        NewVHDPath = Join-Path $Destination ($guest.Name + '.vhdx')
        NewVHDSizeBytes = $guest.Disk
        Path = $Destination
        SwitchName = $switchName
    }
    $vm = New-VM @spec
    Set-VMProcessor -VMName $vm.Name -Count 2
    $dvd = Add-VMDvdDrive -VMName $vm.Name -Path $guest.Iso -Passthru
    Set-VMFirmware -VMName $vm.Name -FirstBootDevice $dvd
    Get-VMNetworkAdapter -VMName $vm.Name | Select-Object VMName,SwitchName
}
