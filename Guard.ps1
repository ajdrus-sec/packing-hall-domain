function Assert-HallServer {
    param($Plan)
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Use an elevated Windows PowerShell console inside the server VM.'
    }
    $os = Get-CimInstance Win32_OperatingSystem
    if ($os.ProductType -eq 1 -or $env:COMPUTERNAME -ne $Plan.Server) {
        throw 'Expected a server named DC01.'
    }
    $machine = Get-CimInstance Win32_ComputerSystem
    if ($machine.Model -ne 'Virtual Machine' -or $machine.Manufacturer -ne 'Microsoft Corporation') {
        throw 'This exercise targets a Hyper-V guest only.'
    }
    $adapters = @(Get-NetAdapter)
    $routes = @(Get-NetRoute | Where-Object { $_.DestinationPrefix -in @('0.0.0.0/0','::/0') })
    if ($adapters.Count -ne 1 -or $adapters[0].Status -ne 'Up' -or $routes.Count) {
        throw 'Expected one connected adapter and no default route.'
    }
    $ip = @(Get-NetIPAddress -InterfaceIndex $adapters[0].ifIndex -AddressFamily IPv4)
    if ($ip.Count -ne 1 -or $ip[0].IPAddress -ne $Plan.Address -or
        $ip[0].PrefixLength -ne 24 -or $ip[0].PrefixOrigin -ne 'Manual') {
        throw 'Expected static 10.77.40.10/24.'
    }
}
