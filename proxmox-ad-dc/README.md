[← Back to Homelab Index](../README.md)

# Proxmox VE Active Directory Domain Controller (`ADDC1`) & Client Onboarding

![Status: Complete](https://img.shields.io/badge/Status-Complete-2E7D32)
![Hypervisors: Proxmox VE & VMware](https://img.shields.io/badge/Hypervisors-Proxmox%20VE%20%7C%20VMware-E57000)
![OS: Server 2025 & Win 11 Pro](https://img.shields.io/badge/OS-Server%202025%20%7C%20Win%2011%20Pro-0078D6)
![Focus: AD DS, DNS & PowerShell](https://img.shields.io/badge/Services-AD%20DS%20%7C%20DNS%20%7C%20PowerShell-2E7D32)

> [!NOTE]
> **Status — Phases 1–4 Complete:**
> - **Phase 1:** Windows Server 2025 Domain Controller (`ADDC1`) on Proxmox VE.
> - **Phase 2:** Bridged Windows 11 Pro client (`Win11-Client-1`), split-horizon DNS fix, PowerShell domain join, and AD user sign-in verification.
> - **Phase 3:** Tiered RBAC workstation admin delegation (`Workstation Admins`), local break-glass `Administrator` hardening, and public-workstation hardening GPOs (`Public Workstations - Hardening`).
> - **Phase 4:** Bulk Active Directory user onboarding automation via PowerShell ([`New-LabUsers.ps1`](./scripts/New-LabUsers.ps1) + [`users.csv`](./scripts/users.csv)) with RBAC department groups (`GG-*`), `-DryRun` previews, and timestamped CSV audit logs.

## Overview

On-premises Active Directory lab (`lab.dylanpierre.com` / `ADLAB`) with an always-on **Windows Server 2025** Domain Controller on **Proxmox VE** (`Interface`) and an on-demand **Windows 11 Pro** client on **VMware Workstation Pro** bridged onto the same LAN. Covers end-to-end AD deployment, RBAC workstation administration and public-workstation security baselines via Group Policy, local break-glass account hardening, PowerShell CSV-driven user onboarding automation, and full troubleshooting logs for a defective Proxmox host RAM module and a Cloudflare/Pi-hole split-horizon DNS conflict.

### Key Skills
- **Virtualization:** Proxmox VE (VirtIO SCSI, `virtio-win-guest-tools`, QEMU Guest Agent, snapshots) + bridged VMware Workstation clients.
- **Windows Server & AD:** Server 2025, AD DS forest deployment (`lab.dylanpierre.com`), DNS Server role, OU design (`Lab/{Users,Workstations,Groups}`), PowerShell domain joins (`Add-Computer`).
- **Group Policy & IAM:** Tiered workstation admin delegation (`Workstation Admins` security group via GPO Local Users and Groups preferences), public-workstation hardening GPOs (Interactive Logon, cached logons = `0`, automated user profile cleanup), RSOP verification (`gpupdate` / `gpresult /r /scope computer`), and local break-glass admin hardening (`Get-LocalUser`, `lusrmgr.msc`).
- **Automation (PowerShell):** CSV-driven AD user provisioning ([`New-LabUsers.ps1`](./scripts/New-LabUsers.ps1)) with `-DryRun` previews, secure credential prompting (`Read-Host -AsSecureString`), idempotent duplicate skipping, RBAC group assignment, per-row `try`/`catch` isolation, and per-run CSV audit logging.
- **Networking & DNS:** Static IPv4 + router DHCP reservation, client-scoped AD DNS, split-horizon DNS resolution.
- **Troubleshooting:** ISO hash checks, Windows Panther logs (`setuperr.log`), cross-OS testing, `dmesg -wT`, Memtest86+ DIMM/slot isolation, and GPO/UAC logon token diagnosis.

---

## Architecture & Specs

```mermaid
flowchart TB
    Router["Gateway / Router<br/>192.168.0.1/24<br/>DHCP Reservation: BC-24-11-0A-66-49 → .23"]
    subgraph Proxmox["Proxmox VE Host — Node: Interface (Always-On, 8 GB RAM)"]
        ADDC1["VM 102: ADDC1<br/>Windows Server 2025 Standard<br/>192.168.0.23/24<br/>Roles: AD DS, DNS<br/>Forest: lab.dylanpierre.com"]
    end
    subgraph WorkstationHost["Main PC — VMware Workstation Pro (On-Demand, Bridged)"]
        WIN11["Win11-Client-1<br/>Windows 11 Pro x64<br/>192.168.0.38/24 (DHCP)<br/>DNS: 192.168.0.23"]
    end
    PiHole["Pi-hole DNS<br/>192.168.0.196"]
    UpstreamDNS["Quad9 DNS<br/>9.9.9.9"]

    Router --- Proxmox
    Router --- WorkstationHost
    WIN11 -- "AD DS / DNS (192.168.0.23)" --> ADDC1
    ADDC1 -. "Forwarder / Local DNS" .-> PiHole
    ADDC1 -. "Fallback DNS" .-> UpstreamDNS
```

<details>
<summary><strong>VM Hardware &amp; Network Specifications (<code>ADDC1</code> &amp; <code>Win11-Client-1</code>)</strong> — Click to expand</summary>

### VM `102` (`ADDC1`) — Primary Domain Controller

| Component | Configuration |
| --- | --- |
| **Host / VM ID** | Proxmox node `Interface` (Intel Core i5-12450H, 4P+4E / 12T) / VM `102` |
| **OS** | Windows Server 2025 Standard Evaluation (Desktop Experience) |
| **Compute** | 4 vCPU · 4096 MB RAM |
| **Storage** | 60 GB Local Disk (`VirtIO SCSI Single`, `Discard` on) |
| **Guest Tools** | QEMU Guest Agent (`qemu-ga-x86_64`) + `virtio-win-guest-tools` (`v0.1.302`) |
| **Network** | `192.168.0.23/24` · Gateway `192.168.0.1` · Reserved MAC `BC-24-11-0A-66-49` |
| **DNS (Pre-Promotion)** | Preferred: `192.168.0.196` (Pi-hole) · Alternate: `9.9.9.9` (Quad9) |
| **AD Forest / Paths** | `lab.dylanpierre.com` · `C:\WINDOWS\NTDS` & `C:\WINDOWS\SYSVOL` |

### `Win11-Client-1` — On-Demand Workstation

| Component | Configuration |
| --- | --- |
| **Hypervisor** | VMware Workstation Pro (`25H2 or later`) on Windows 11 Home PC |
| **OS** | Windows 11 Pro x64 |
| **Compute / Storage** | 4 vCPU · 4096 MB RAM · 64 GB Disk (Split) |
| **Network** | Bridged (`Ethernet0`, `Intel(R) 82574L`) · DHCP `192.168.0.38/24` · Gateway `192.168.0.1` |
| **Client DNS** | Preferred: `192.168.0.23` (`ADDC1`) · Alternate: *(blank)* |
| **AD NetBIOS / OU** | `ADLAB` · `lab.dylanpierre.com/Lab/Workstations` |
| **Local Accounts** | `Administrator` (enabled — break-glass local admin) · `WIN01` (OOBE setup account, disabled) |

> [!TIP]
> Lab Administrator and DSRM passwords are omitted from this public repo.

</details>

---

## Build Walkthroughs

<details>
<summary><strong>Phase 1: Primary Domain Controller (<code>ADDC1</code>)</strong> — Click to expand</summary>

<a id="phase1-step1"></a>
### 1. OS Install & VirtIO Storage Driver

Configured the VM with **VirtIO SCSI Single** (`Discard` enabled) and mounted [`virtio-win-0.1.302.iso`](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/virtio-win-0.1.302.iso) so Windows Setup could detect the virtual disk.

1. Selected **Windows Server 2025 Standard Evaluation (Desktop Experience)** ([Issue 1](#issue-1)).

   <img src="./assets/images/01-windows-server-image-selection.png" alt="Windows Server 2025 Image Selection" width="600" />

2. Loaded the **Red Hat VirtIO SCSI controller** driver (`D:\amd64\2k25\viostor.inf`) ([Issue 2](#issue-2)).

   <img src="./assets/images/02-virtio-scsi-driver.png" alt="VirtIO SCSI Driver Selection" width="600" />

3. Verified the GPT/UEFI layout on `Disk 0` (`200 MB` EFI, `16 MB` MSR, `59.8 GB` Primary) and finished setup ([Issue 3](#issue-3)).

   <img src="./assets/images/03-disk-partition-layout.png" alt="Windows Server Disk Partition Layout" width="600" />

---

<a id="phase1-step2"></a>
### 2. Guest Tools, Snapshot & Updates

1. Installed **QEMU Guest Agent** (`qemu-ga-x86_64`).
2. Installed **`virtio-win-guest-tools`** (VirtIO NIC, ballooning, and display drivers — [Issue 4](#issue-4)).
3. Took a Proxmox snapshot (`PreWinUpdate`, RAM included) as a rollback point.

   <img src="./assets/images/04-proxmox-pre-winupdate-snapshot.png" alt="Proxmox PreWinUpdate Snapshot" width="600" />

4. Installed all Windows Updates (including optional updates).

---

### 3. Static IP & DHCP Reservation

1. Assigned static IPv4 `192.168.0.23/24` with gateway `192.168.0.1`.

   <img src="./assets/images/05-static-ipv4-config.png" alt="Static IPv4 Network Configuration" width="420" />

2. Reserved `192.168.0.23` for MAC `BC-24-11-0A-66-49` in the router's DHCP table to prevent IP conflicts.

   <img src="./assets/images/06-router-dhcp-reservation.png" alt="Router DHCP Reservation" width="600" />

---

### 4. AD DS & DNS Promotion

1. Installed **Active Directory Domain Services** and **DNS Server** roles via Server Manager.

   <img src="./assets/images/07-ad-ds-and-dns-roles.png" alt="Installing AD DS and DNS Server Roles" width="650" />

2. Promoted the server to a Domain Controller in a new forest: **`lab.dylanpierre.com`**.

   <img src="./assets/images/08-ad-ds-forest-configuration.png" alt="AD DS Forest Configuration" width="600" />

3. Kept the default database, log, and SYSVOL paths (`C:\WINDOWS\NTDS` and `C:\WINDOWS\SYSVOL`) and completed promotion.

   <img src="./assets/images/09-ad-ds-default-paths.png" alt="AD DS Default Paths" width="600" />

4. Took a second Proxmox snapshot after promotion finished.

</details>

<details>
<summary><strong>Phase 2: Windows 11 Client Provisioning, Domain Join &amp; Sign-In Verification</strong> — Click to expand</summary>

<a id="phase2-step1"></a>
### 1. Why Run the Client on VMware Workstation?

After removing the bad RAM stick in Phase 1 ([Issue 3](#issue-3)), the Proxmox node (`Interface`) is down to 8 GB RAM. Running both `ADDC1` and a 4 GB Windows 11 client on 8 GB risks host OOM crashes.

- **`ADDC1`** stays always-on on Proxmox (`Interface`).
- **`Win11-Client-1`** runs on-demand on the main PC via **VMware Workstation Pro** in **Bridged** mode, putting it directly on `192.168.0.0/24` alongside `ADDC1`.

### 2. Provisioning & Patching `Win11-Client-1`

1. Created `Win11-Client-1` (`4 vCPU`, `4096 MB RAM`, `64 GB Split Disk`, `Bridged (Automatic)`).

   <img src="./assets/images/11-win11-client-vm-config.png" alt="VMware Workstation Win11-Client-1 VM Summary" width="400" />

2. Installed **Windows 11 Pro** (required for AD domain join).

   <img src="./assets/images/12-win11-pro-image-selection.png" alt="Windows 11 Pro Image Selection" width="600" />

3. Signed in with local account `WIN01` and ran **Windows Update** (cumulative patches, `.NET`, and VMware/Broadcom drivers).

   <img src="./assets/images/13-win11-client-updates.png" alt="Windows 11 Client Updates" width="600" />

---

<a id="phase2-step3"></a>
### 3. Client-Level DNS Configuration

`Win11-Client-1` pulled `192.168.0.38/24` via DHCP, but `nslookup lab.dylanpierre.com` queried **Pi-hole (`192.168.0.196`)** and resolved to Cloudflare instead of `ADDC1` ([Issue 5](#issue-5)).

Changed DNS at the **client NIC level** rather than router-wide DHCP so home devices stay on Pi-hole if `ADDC1` goes offline:

1. Opened Network Connections (`Win + R` → `ncpa.cpl`).

   <img src="./assets/images/15-open-network-connections-ncpa.png" alt="Opening ncpa.cpl via Run Dialog" width="600" />

2. Opened `Ethernet0` **Properties** → **Internet Protocol Version 4 (TCP/IPv4)**.

   <img src="./assets/images/16-ethernet0-adapter-properties.png" alt="Ethernet0 Adapter Context Menu" width="550" />

   <img src="./assets/images/17-ethernet0-ipv4-selection.png" alt="Ethernet0 IPv4 Selection" width="356" />

3. Kept DHCP for IPv4, set **Preferred DNS** to **`192.168.0.23`** (`ADDC1`), and left **Alternate DNS** blank so Windows cannot fail over away from AD DNS.

   <img src="./assets/images/18-client-dns-pointed-to-addc1.png" alt="Configuring Client Preferred DNS to ADDC1" width="395" />

4. Verified outbound connectivity with `ping 1.1.1.1` (4/4 replies, `13 ms` avg).

   <img src="./assets/images/19-connectivity-ping-test.png" alt="Ping 1.1.1.1 Connectivity Verification" width="600" />

---

### 4. Domain Join Command (PowerShell)

Ran the domain join from an elevated PowerShell prompt on `Win11-Client-1`:

```powershell
Add-Computer -DomainName "lab.dylanpierre.com" -Credential (Get-Credential) -Restart
```

<img src="./assets/images/20-powershell-domain-join.png" alt="PowerShell Domain Join Command" width="650" />

---

<a id="phase2-step5"></a>
### 5. Domain Authentication Verification & Hardening Goals

1. Created a standard domain user account (`dpierre@lab.dylanpierre.com` / `ADLAB\dpierre`) under `lab.dylanpierre.com/Lab/Users` with *"User must change password at next logon"* enabled.

   <img src="./assets/images/21-ad-test-user-dpierre.png" alt="Creating Test Domain User dpierre in ADUC" width="450" />

2. Tested signing into `WIN11-CLIENT-1` with `dpierre`. Windows prompted *"The user's password must be changed before signing in"*, confirming live Kerberos/AD authentication and password policy enforcement against `ADDC1`.

   <img src="./assets/images/22-domain-signin-password-change-prompt.png" alt="Successful Domain Sign-In Prompting Password Change" width="600" />

3. Because `WIN11-CLIENT-1` is modeled as a **public/shared workstation**, testing surfaced three hardening items carried into **Phase 3**:
   - Hide the last signed-in domain user on the login screen (Interactive Logon GPO).
   - Disable cached domain logins (`0`) so offline logins cannot use cached hashes if `ADDC1` is unreachable *(requiring a secured local break-glass admin account first)*.
   - Automatically remove local user profile folders after sign-out/use to reclaim disk space.

</details>

<details>
<summary><strong>Phase 3: Workstation RBAC, Break-Glass Admin &amp; Hardening GPOs</strong> — Click to expand</summary>

<a id="phase3-step1"></a>
### 1. Delegated Workstation Administration (Tiered Admin & GPO)

To manage `WIN11-CLIENT-1` without signing into a workstation with a **Domain Admin** account (which exposes Domain Admin credentials in client memory), delegated local workstation admin rights via RBAC and Group Policy:

1. Created a dedicated workstation admin account (`dylan-adm`) separate from the standard daily user (`dpierre`).
2. Organized OUs under `Lab` (`Users`, `Workstations`, `Groups`), moved `WIN11-CLIENT-1` into `Lab/Workstations`, created the **`Workstation Admins`** security group under `Lab/Groups`, and added `dylan-adm` as a member.

   <img src="./assets/images/23-ad-ou-workstation-admins-group.png" alt="Lab OU Structure and Workstation Admins Security Group" width="320" />

3. In **Group Policy Management (`gpmc.msc`)**, created and linked **`Workstations - Local Administrators`** directly to `Lab/Workstations`.

   <img src="./assets/images/24-gpmc-link-gpo-workstations-ou.png" alt="Creating and Linking GPO on Workstations OU" width="480" />

4. Configured `Computer Configuration > Preferences > Control Panel Settings > Local Users and Groups` to **`Update`** `Administrators (built-in)` and add **`ADLAB\Workstation Admins`** without removing existing members.

   <img src="./assets/images/25-gpo-local-administrators-workstation-admins.png" alt="GPO Local Group Preference Adding ADLAB Workstation Admins" width="460" />

5. On `WIN11-CLIENT-1`, checked `net localgroup administrators` (which initially showed only `ADLAB\Domain Admins`, `Administrator`, and the local setup account `WIN01`), ran `gpupdate /force`, and confirmed `ADLAB\Workstation Admins` was added ([Issue 6](#issue-6)).

   <img src="./assets/images/26-client-gpupdate-local-administrators-verify.png" alt="PowerShell gpupdate and Local Administrators Verification" width="650" />

---

<a id="phase3-step2"></a>
### 2. Securing the Local Break-Glass Administrator Account

Before disabling cached domain logins, audited and locked down the local accounts on `WIN11-CLIENT-1` so exactly one secured break-glass local admin exists for offline recovery:

1. Audited local accounts with `Get-LocalUser` — confirmed built-in `Administrator` was disabled (`False`) while the OOBE setup account `WIN01` remained active (`True`).

   <img src="./assets/images/27-client-get-localuser-audit.png" alt="Get-LocalUser Audit on WIN11-CLIENT-1" width="650" />

2. Opened Local Users and Groups (`lusrmgr.msc`) as `dylan-adm` ([Issue 7](#issue-7)), set a dedicated password on built-in `Administrator`, enabled it as the break-glass local admin, and disabled `WIN01`.

   <img src="./assets/images/28-lusrmgr-enable-admin-disable-win01.png" alt="lusrmgr Local Users Showing Administrator Enabled and WIN01 Disabled" width="650" />

3. Verified local break-glass sign-in works using `.\Administrator` (`Sign in to: WIN11-CLIENT-1`).

   <img src="./assets/images/29-local-administrator-breakglass-login.png" alt="Successful Local Break-Glass Login with .\Administrator" width="550" />

---

<a id="phase3-step3"></a>
### 3. Public-Workstation Hardening GPO (`Public Workstations - Hardening`)

With the local break-glass `Administrator` verified, created and linked **`Public Workstations - Hardening`** to `Lab/Workstations` in **Group Policy Management (`gpmc.msc`)** to apply all three public-workstation policies:

| Goal | GPO Path | Policy & Value |
| --- | --- | --- |
| Hide last signed-in user | `Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options` | **`Interactive logon: Don't display last signed-in`** → **`Enabled`** |
| Disable cached domain logins | `Computer Configuration > Policies > Windows Settings > Security Settings > Local Policies > Security Options` | **`Interactive logon: Number of previous logons to cache (in case domain controller is not available)`** → **`0`** |
| Auto-delete local user profiles | `Computer Configuration > Policies > Administrative Templates > System > User Profiles` | **`Delete user profiles older than a specified number of days on system restart`** → **`Enabled` (`1` day)** |

Applied and verified policy delivery on `WIN11-CLIENT-1` from an elevated PowerShell prompt:

```powershell
gpupdate /force
gpresult /r /scope computer
```

Confirmed **`Public Workstations - Hardening`** applied alongside `Workstations - Local Administrators` and `Default Domain Policy`:

<img src="./assets/images/30-client-gpresult-public-hardening-gpo.png" alt="gpupdate and gpresult Confirming Public Workstations Hardening GPO Applied" width="600" />

</details>

<details>
<summary><strong>Phase 4: PowerShell AD User Onboarding Automation (<code>New-LabUsers.ps1</code>)</strong> — Click to expand</summary>

<a id="phase4-step1"></a>
### 1. Script Overview & Design

Built [`scripts/New-LabUsers.ps1`](./scripts/New-LabUsers.ps1) to automate bulk Active Directory user onboarding from a sanitized CSV ([`scripts/users.csv`](./scripts/users.csv)) instead of clicking through ADUC manually.

- **Configurable Parameters:** Accepts `-CsvPath`, `-DefaultOU`, `-GroupsOU`, `-DomainName`, `-DefaultPassword`, `-CreateMissingGroups`, `-DryRun`, and `-LogPath` to control script behavior, file paths, and target AD locations.
- **Helper Functions:**
  - `Write-StatusLine` — Prints color-coded, timestamped console output.
  - `New-LogEntry` — Builds a structured log row collected in `$results` and exported to a **new timestamped CSV log file per run** (`scripts\logs\New-LabUsers_<timestamp>.csv`) rather than appending to one file, keeping a clean audit record per onboarding batch and avoiding column mismatches if the schema changes later.
  - `Resolve-SamAccountName` — Generates a `sAMAccountName` (first initial + last name) if omitted from the CSV, and sanitizes it (strips invalid characters, lowercases, and enforces AD's 20-character limit).
- **Pre-Flight Checks & Security:** Verifies the `ActiveDirectory` module, AD connectivity, target OUs (`Lab/Users` and `Lab/Groups`), CSV structure, and log directory before touching AD. On live runs without `-DefaultPassword`, prompts securely via `Read-Host -AsSecureString` so no passwords are ever hardcoded in the repository.
- **Provisioning Loop:** Iterates through the CSV in a `foreach` loop inside a per-row `try`/`catch` block (so one bad row logs `Failed` without aborting the rest of the batch). Trims and validates each row, skips existing accounts for idempotency, builds `$userParams` with `-ChangePasswordAtLogon $true`, honors the `-DryRun` gate before making changes, creates the user via `New-ADUser`, and assigns semicolon-separated security groups (optionally creating missing Global Security groups in `Lab/Groups` when `-CreateMissingGroups` is passed).
- **Audit Summary:** Exports all recorded outcomes to the timestamped CSV log and prints a final `Total / Created / Warnings / Skipped / Failed / DryRun` summary to the console.

---

<a id="phase4-step2"></a>
### 2. Sample Onboarding Dataset (`scripts/users.csv`)

Sanitized 5-user dataset (using classic writers/philosophers) used to test default OU fallback, explicit `TargetOU` overrides, department RBAC group assignment (keeping standard users out of `Workstation Admins` per least privilege), and missing-group handling:

| FirstName | LastName | SamAccountName | Department | Title | Groups | TargetOU |
| --- | --- | --- | --- | --- | --- | --- |
| `Marcus` | `Aurelius` | `maurelius` | `IT` | `Systems Technician` | `GG-IT` | *(blank → defaults to `Lab/Users`)* |
| `Niccolo` | `Machiavelli` | `nmachiavelli` | `Engineering` | `Software Engineer` | `GG-Engineering` | *(blank → defaults to `Lab/Users`)* |
| `Mary` | `Shelley` | `mshelley` | `Finance` | `Financial Analyst` | `GG-Finance` | *(blank → defaults to `Lab/Users`)* |
| `Jane` | `Austen` | `jausten` | `Human Resources` | `HR Coordinator` | `GG-HR` | *(blank → defaults to `Lab/Users`)* |
| `George` | `Orwell` | `gorwell` | `Operations` | `Operations Specialist` | `GG-Operations` | `OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com` |

---

<a id="phase4-step3"></a>
### 3. Pre-Creating `GG-IT` & Separating Daily vs. Admin Accounts

Before running the onboarding script, created the **`GG-IT`** Global Security group under `Lab/Groups` via PowerShell to align with department-based RBAC (intended for IT department resources such as file shares, printers, and internal apps) and to test how the script handles an existing group alongside missing ones:

```powershell
New-ADGroup -Name "GG-IT" -SamAccountName "GG-IT" `
    -GroupCategory Security -GroupScope Global `
    -Path "OU=Groups,OU=Lab,DC=lab,DC=dylanpierre,DC=com"
```

Verified `GG-IT` appeared alongside `Workstation Admins` under `Lab/Groups` in ADUC:

<img src="./assets/images/31-ps-create-gg-it-group.png" alt="Creating GG-IT Global Security Group via PowerShell and Verifying in ADUC" width="650" />

Added the standard daily account (`dpierre`)—and **not** `dylan-adm`—to `GG-IT`, then verified membership:

```powershell
Add-ADGroupMember -Identity "GG-IT" -Members "dpierre"
Get-ADGroupMember -Identity "GG-IT" | Select-Object Name, SamAccountName
```

<img src="./assets/images/32-ps-add-verify-dpierre-gg-it.png" alt="Adding dpierre to GG-IT and Verifying Membership in PowerShell" width="650" />

> [!TIP]
> **Why `dpierre` goes in `GG-IT` while `dylan-adm` stays only in `Workstation Admins`:** Keeping day-to-day activities (web, email, department shares) on a standard account limits the blast radius of phishing or malware, avoids exposing privileged credentials in memory during routine work, and keeps audit trails clearly separated between normal user activity and intentional admin elevation.

---

<a id="phase4-step4"></a>
### 4. Staging & Executing `New-LabUsers.ps1` on `ADDC1`

1. Enabled **Remote Desktop (with NLA)** on `ADDC1` to connect via `mstsc` and transfer `New-LabUsers.ps1` and `users.csv` into a dedicated **`C:\Scripts\AD-Onboarding\`** directory (outside personal user profiles and never inside `SYSVOL`).

   <img src="./assets/images/33-addc1-enable-rdp-nla.png" alt="Enabling Remote Desktop with NLA on ADDC1" width="380" />

   <img src="./assets/images/34-addc1-scripts-directory.png" alt="Dedicated C:\Scripts\AD-Onboarding Directory on ADDC1" width="600" />

2. Ran **`.\New-LabUsers.ps1 -DryRun`** first to verify CSV parsing, AD connectivity, target OUs, and group mappings without making any changes (`Total: 5 | DryRun: 5`, log saved to `logs\New-LabUsers_20261229-193742.csv`):

   <img src="./assets/images/35-ps-new-labusers-dryrun.png" alt="DryRun Execution Previewing All Five Onboarding Accounts" width="650" />

3. Ran **`.\New-LabUsers.ps1`** (without `-CreateMissingGroups`) and entered the temporary onboarding password securely at the masked prompt. Confirmed `maurelius` provisioned cleanly into `GG-IT`, while the other 4 accounts created under `Lab/Users` with `CreatedWithWarnings` for the missing `GG-*` department groups (`Total: 5 | Created: 5 (Warnings: 4)`):

   <img src="./assets/images/36-ps-new-labusers-default-run-warnings.png" alt="Default Script Run Creating Users and Flagging Missing Department Groups" width="650" />

4. Tested **`.\New-LabUsers.ps1 -CreateMissingGroups`** — on the first attempt, existing accounts were skipped before group creation ([Issue 8](#issue-8)). After removing the 5 staged test accounts and re-running with `-CreateMissingGroups`, all 4 missing Global Security groups (`GG-Engineering`, `GG-Finance`, `GG-HR`, `GG-Operations`) were auto-created under `Lab/Groups` and all 5 users provisioned with zero warnings (`Total: 5 | Created: 5 (Warnings: 0)`):

   <img src="./assets/images/37-ps-new-labusers-create-missing-groups.png" alt="Full Provisioning Run Auto-Creating Missing Department Groups in Lab/Groups" width="650" />

</details>

---

## Troubleshooting Log

<a id="issue-1"></a>
<details>
<summary><strong>Issue 1:</strong> Windows Setup Boot Failures (Corrupted ISO Upload) — <em>Phase 1</em></summary>

← [Phase 1, Step 1](#phase1-step1)

- **Symptom:** VM failed to boot into Windows Setup from the uploaded ISO.
- **Investigation:** Hardware tweaks did nothing. File hashes between the PC and Proxmox node did not match, even after re-uploading.
- **Cause:** Corruption during upload to the Proxmox node (later explained by faulty host RAM in [Issue 3](#issue-3)).
- **Fix:** Downloaded the ISO directly onto the Proxmox node by URL; VM booted cleanly.

</details>

<a id="issue-2"></a>
<details>
<summary><strong>Issue 2:</strong> No Disks Visible in Windows Setup — <em>Phase 1</em></summary>

← [Phase 1, Step 1](#phase1-step1)

- **Symptom:** No storage devices appeared during disk selection despite an attached 60 GB disk.
- **Cause:** Windows Setup lacks native **VirtIO SCSI** drivers.
- **Fix:** Mounted `virtio-win-0.1.302.iso` and loaded `D:\amd64\2k25\viostor.inf`, exposing `Disk 0`.

</details>

<a id="issue-3"></a>
<details>
<summary><strong>Issue 3:</strong> Mid-Install Crashes (<code>0x80070570</code>) — Bad Host RAM — <em>Phase 1 · Phase 2</em></summary>

← [Phase 1, Step 1](#phase1-step1) · [Phase 2, Step 1](#phase2-step1)

- **Symptom:** Windows Server Setup crashed repeatedly while applying the OS image.
- **Investigation:**
  1. Checked Windows Panther logs (`X:\Windows\Panther\setuperr.log`, `setupact.log`, and `C:\$WINDOWS.~BT\Sources\Panther\setuperr.log`):
     ```text
     2026-12-20 02:42:12, Error SP SPWIMCallback: Error in apply of
     \\?\Volume{d7950138-aa3a-43d9-8c6b-3320c12fac91}\$WINDOWS.~BT\NewOS\Windows\WinSxS\wow64_microsoft-windows-security-spp-tools_31bf3856ad364e35_10.0.2...
     CApplyWIM: Failure while applying image 2 for E:\Sources\Install.wim. Error 0x80070570[gle=0x00000570]
     ```
     *(`0x80070570` = `ERROR_FILE_CORRUPT`)*
  2. Verified the ISO was intact. Switched to **SeaBIOS** and **IDE** — still failed.
  3. Tested an **Ubuntu** install on the same VM — also failed, pointing to the Proxmox host.
  4. Checked `dmesg -wT` on the host and found segfaults across unrelated daemons (`pvestatd`, `call_rcu`, `pve-firewall`).
  5. Ran **Memtest86+ v7.20** across both DIMMs and both slots:
     - **Both sticks:** Hundreds of errors within seconds.
     - **Stick A, Slot 1:** Hundreds of errors.
     - **Stick B, Slot 1:** 1 error → **Stick B, Slot 2:** 0 errors.
     - **Stick A, Slot 2:** Hundreds of errors.

     <img src="./assets/images/10-memtest86-ram-failure.jpg" alt="Memtest86+ v7.20 Memory Failure on Host Interface" width="600" />
     <br/>
     *Memtest86+ v7.20 failure on `Interface` (`i5-12450H`), Test #6 bit-flip (`Expected: 0000000000000040`, `Found: 0000000000000050` at `0000387ec018`).*
- **Cause:** Defective RAM module (**Stick A**) on the Proxmox host corrupting memory writes.
- **Fix:** Removed Stick A; Windows Server 2025 installed cleanly on the first try.

</details>

<a id="issue-4"></a>
<details>
<summary><strong>Issue 4:</strong> No Network Connectivity Post-Install (<code>ADDC1</code>) — <em>Phase 1</em></summary>

← [Phase 1, Step 2](#phase1-step2)

- **Symptom:** No network access and no NIC shown under Network Adapters after install.
- **Cause:** Missing VirtIO NIC (`NetKVM`) driver.
- **Fix:** Ran `virtio-win-guest-tools`; network came up immediately.

</details>

<a id="issue-5"></a>
<details>
<summary><strong>Issue 5:</strong> Split-Horizon DNS Collision (Pi-hole → Cloudflare) — <em>Phase 2</em></summary>

← [Phase 2, Step 3](#phase2-step3)

- **Symptom:** `Win11-Client-1` could not locate a Domain Controller for `lab.dylanpierre.com`.
- **Investigation:** `nslookup lab.dylanpierre.com` hit **Pi-hole (`192.168.0.196`)** and returned public Cloudflare proxy IPs instead of `ADDC1`:

  <img src="./assets/images/14-client-dns-split-horizon-issue.png" alt="Split-Horizon DNS Resolution via Pi-hole to Cloudflare" width="600" />

- **Cause:** `dylanpierre.com` is a live public domain on Cloudflare, so querying Pi-hole resolved `lab.dylanpierre.com` externally instead of returning `ADDC1`'s internal AD DNS/SRV records.
- **Fix:** Pointed `Win11-Client-1`'s `Ethernet0` DNS directly to `192.168.0.23` (`ADDC1`) with Alternate DNS blank, keeping non-lab home devices on Pi-hole.

</details>

<a id="issue-6"></a>
<details>
<summary><strong>Issue 6:</strong> UAC Elevation Failed After Creating <code>Workstation Admins</code> GPO — <em>Phase 3</em></summary>

← [Phase 3, Step 1](#phase3-step1)

- **Symptom:** After creating and linking `Workstations - Local Administrators` to `Lab/Workstations`, initial UAC elevation on `WIN11-CLIENT-1` failed for `dylan-adm`.
- **Investigation:** Ran `net localgroup administrators` on `WIN11-CLIENT-1` — `ADLAB\Workstation Admins` was not yet listed (only `ADLAB\Domain Admins`, `Administrator`, and the local OOBE account `WIN01`, which also surfaced that `WIN01` still held local admin rights).
- **Cause:** `WIN11-CLIENT-1` had not pulled the new computer-scoped Group Policy yet (background refresh defaults to ~90 minutes or system startup).
- **Fix:** Ran `gpupdate /force` (alternatively, restart the workstation). Re-running `net localgroup administrators` confirmed `ADLAB\Workstation Admins` was applied, and UAC elevation succeeded.

</details>

<a id="issue-7"></a>
<details>
<summary><strong>Issue 7:</strong> Access Denied in Local Users and Groups (<code>lusrmgr.msc</code>) as <code>dylan-adm</code> — <em>Phase 3</em></summary>

← [Phase 3, Step 2](#phase3-step2)

- **Symptom:** Attempting to set the password on `Administrator` and disable `WIN01` in `lusrmgr.msc` while signed in as `dylan-adm` returned *"Access is denied"*, even though `ADLAB\Workstation Admins` was present in local `Administrators` and `whoami /groups` showed the group enabled in elevated PowerShell.
- **Cause:** The active desktop session still held a pre-refresh logon/elevation context from before the GPO local group change took effect (and `lusrmgr.msc` launched via `Win + R` opens non-elevated under UAC).
- **Fix:** Restarted `WIN11-CLIENT-1` and signed back in as `dylan-adm` to establish a fresh logon token; `lusrmgr.msc` then permitted enabling `Administrator` and disabling `WIN01`.

</details>

<a id="issue-8"></a>
<details>
<summary><strong>Issue 8:</strong> <code>-CreateMissingGroups</code> Skipped Group Creation on Already-Created Users — <em>Phase 4</em></summary>

← [Phase 4, Step 4](#phase4-step4)

- **Symptom:** After running `.\New-LabUsers.ps1` without `-CreateMissingGroups` (which created all 5 users with `CreatedWithWarnings` for missing department groups), re-running `.\New-LabUsers.ps1 -CreateMissingGroups` skipped all 5 users and did not create `GG-Engineering`, `GG-Finance`, `GG-HR`, or `GG-Operations`.
- **Cause:** By design, the script's idempotency guard (`if ($null -ne $existingUser) { continue }`) skips any existing `SamAccountName` before reaching group creation/assignment, preventing unintended modifications to existing accounts on re-runs.
- **Workaround / Takeaway:** Removed the newly staged test accounts and re-ran `.\New-LabUsers.ps1 -CreateMissingGroups`, cleanly creating all 4 missing groups and provisioning all 5 users with `0` warnings. *(Future enhancement: add an explicit `-SyncExistingGroups` switch to reconcile group memberships for existing users without recreating the account.)*

</details>
