# Packing hall domain

A new workstation needs a lease, a domain identity and the right computer policy before the morning shift. Where would you start if it had an IP address but could not find the domain?

This two-VM exercise separates the checks at each layer. It uses fictional shift accounts and a harmless registry marker to prove whether the computer policy reached the client.

**[Offline tests and roster preview](https://github.com/ajdrus-sec/packing-hall-domain/actions)** · [Client checks](Client.ps1) · [Server checks](Verify.ps1) · [Roster](roster.csv)

```mermaid
flowchart LR
    DC["DC01 · 10.77.40.10<br/>AD DS · DNS · DHCP · GPMC"]
    SW["Hall-Private<br/>10.77.40.0/24"]
    PC["PACK01 · Windows 11<br/>DHCP client"]
    DC --- SW --- PC
```

| Decision | Lab configuration |
| --- | --- |
| Forest | hall.test / HALL, single domain controller |
| Network | One private Hyper-V switch, one NIC per guest, no gateway |
| DHCP | 10.77.40.100–149, DNS 10.77.40.10, suffix hall.test |
| Directory | Hall with People, Groups and Workstations child OUs |
| Accounts | Four disabled users, two global security groups |
| Computer policy | Only Workstations gets the Hall marker. Default domain policies are untouched. |

## Three-minute review without virtual machines

Open PowerShell in the extracted project directory.

```powershell
.\Host.ps1
$plan = .\Plan.ps1
$plan.Accounts | Format-Table Login,Department,Group,Enabled
.\Tests.ps1
```

The tests parse the scripts, exercise safe previews, reject invalid rosters and simulate a healthy client plus seven failure cases. GitHub Actions runs them in Windows PowerShell 5.1 and PowerShell 7. These tests use substitutes for Windows client commands. The server roles, DHCP leases, domain join and policy propagation require actual guests. No live deployment is claimed.

## Build the lab

Use only disposable guests. This setup concentrates services on one server for a small exercise. Keep the switch private. A guest cannot prove which switch is connected from its IP settings alone. Verify the switch on the host before enabling DHCP. Copy the project into both guests using your normal offline transfer method, for example a read-only data ISO.

### 1. Host

Use an elevated Windows PowerShell 5.1 console on a Hyper-V host with at least 10 GB of free guest memory plus host overhead, sufficient disk space and your own Windows installation media. The following example paths must be adapted. The destination must be new.

```powershell
$media = @{
    ServerIso = 'D:\Media\Server.iso'
    ClientIso = 'D:\Media\Windows11.iso'
    Destination = 'D:\Labs\Hall01'
}
.\Host.ps1 @media -Apply -WhatIf
.\Host.ps1 @media -Apply
Get-VMSwitch -Name Hall-Private | Select-Object Name,SwitchType
Get-VMNetworkAdapter -VMName Hall-DC01,Hall-PACK01 | Select-Object VMName,SwitchName
```

The script leaves both machines off. In Hyper-V Manager configure the Windows 11 guest with Secure Boot and a virtual TPM before installation. Install Windows Server 2022 Desktop Experience and Windows 11 Pro or Enterprise from suitable media. Use a supported offline provisioning method for the client. Never bridge the server to a physical network.

Set the computer names **inside** Windows to DC01 and PACK01 and restart. Set DC01 to static 10.77.40.10/24 with DNS 10.77.40.10 and no default gateway. Set PACK01 to automatic IPv4 and DNS. Keep PACK01 off while the server is being built. Retain the local administrator credentials for the disposable guests. Take clean pre-domain checkpoints of both guests while powered off.

### 2. DC01

Run these phases from an elevated Windows PowerShell 5.1 console in the project folder. Preview first. The apply switches are deliberate. Role installation and forest promotion change the VM and may restart it.

```powershell
.\Forest.ps1
.\Forest.ps1 -Apply -IsolatedLab
```

Enter a unique directory recovery password at the secure prompt. If the role installer requires an intermediate restart, reboot and repeat this phase only while the server remains standalone. Once promotion succeeds, sign in as the lab domain administrator. Allow AD DS and DNS to initialize.

```powershell
.\Configure.ps1
.\Configure.ps1 -Apply -IsolatedLab
.\Verify.ps1
```

The configuration stages accounts from CSV, links the computer GPO, adds a DNS test record, sets DHCP options 006 and 015 and authorizes the DHCP service. Allow time for authorization. The handover A record points to DC01 for name-resolution testing only. No web service is installed.

The scripts leave accounts disabled and store no passwords. A domain join uses a separate authorized credential. The configuration stops on several types of drift and may reapply its own policy value and DHCP options. Changes across roles are not transactional. Inspect partial results before repeating a phase.

### 3. PACK01

Start the client and sign in locally. Confirm that the adapter obtained a lease. Run in elevated Windows PowerShell 5.1.

```powershell
.\Client.ps1 -Phase Preflight
.\Client.ps1 -Phase Join -IsolatedLab
```

Use a lab account permitted to create the computer object in the Workstations OU. The join restarts PACK01. After reboot, sign in again, then run:

```powershell
gpupdate /target:computer /force
.\Client.ps1 -Phase Verify
gpresult /scope computer /r
```

Check for **Hall - workstation marker** and confirm that Site equals **PackingHall-v1** at `HKLM\Software\Policies\HallLab`. A registry value alone can outlast an earlier configuration. Compare it with the applied GPO list.

## Troubleshooting card

| Symptom | First check | What changes the diagnosis |
| --- | --- | --- |
| No valid lease | `ipconfig /all` on PACK01 | Check private switch membership, active scope and DHCP authorization on DC01 |
| Lease works, join fails | `Resolve-DnsName _ldap._tcp.dc._msdcs.hall.test -Type SRV` | Expect DC01.hall.test. Compare client DNS and suffix with options 006 and 015 |
| Domain joined, marker absent | `gpresult /scope computer /r` | Check the computer OU, link and policy processing before changing permissions |
| Unexpected group membership | `Get-ADPrincipalGroupMembership elin.berg` on DC01 | Compare direct assignments with the roster. Account for the primary group |

**Överlämning, övningsexempel** — PACK01 har fått en adress i rätt intervall men använder fel DNS-server. Kontrollera DHCP-alternativ 006, förnya klientens lån och slå upp domänkontrollantens SRV-post igen. Avvakta med domänanslutningen tills uppslaget fungerar.

## Evidence and reset

For a real lab run, record the guest versions, lease source, SRV answer, secure-channel result and applied GPO name. Keep raw logs, credentials and identifying system details private. Record failed checks as well as successful ones.

To reset this disposable isolated environment, shut down both guests and return both to the matching clean pre-domain state or rebuild both from scratch. Do not use this exercise as a recovery procedure for a production domain.

## Microsoft references

[Forest promotion](https://learn.microsoft.com/en-us/powershell/module/addsdeployment/install-addsforest) · [DHCP authorization](https://learn.microsoft.com/en-us/powershell/module/dhcpserver/add-dhcpserverindc) · [Scope options](https://learn.microsoft.com/en-us/powershell/module/dhcpserver/set-dhcpserverv4optionvalue) · [Computer policy](https://learn.microsoft.com/en-us/powershell/module/grouppolicy/set-gpregistryvalue) · [Domain join](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/add-computer?view=powershell-5.1)
