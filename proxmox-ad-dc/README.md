[← Back to Homelab Index](../README.md)

# Proxmox VE Active Directory Domain Controller (`ADDC1`) & Client Onboarding

![Status: Work in Progress](https://img.shields.io/badge/Status-Work%20in%20Progress-yellow)
![Hypervisors: Proxmox VE & VMware](https://img.shields.io/badge/Hypervisors-Proxmox%20VE%20%7C%20VMware-E57000)
![OS: Server 2025 & Win 11 Pro](https://img.shields.io/badge/OS-Server%202025%20%7C%20Win%2011%20Pro-0078D6)
![Focus: AD DS & DNS](https://img.shields.io/badge/Services-AD%20DS%20%7C%20DNS-2E7D32)

> [!NOTE]
> **Status — Phase 1 Complete · Phase 2 In Progress:** Phase 1 covers building and promoting the Windows Server 2025 Domain Controller (`ADDC1`) on Proxmox VE. Phase 2 covers provisioning a bridged Windows 11 Pro client (`Win11-Client-1`), fixing split-horizon DNS against Pi-hole/Cloudflare, and running the PowerShell domain join.

## Overview

On-premises Active Directory lab (`lab.dylanpierre.com`) with an always-on **Windows Server 2025** Domain Controller on **Proxmox VE** (`Interface`) and an on-demand **Windows 11 Pro** client on **VMware Workstation Pro** bridged onto the same LAN. Includes full troubleshooting logs for a defective Proxmox host RAM module and a Cloudflare/Pi-hole split-horizon DNS conflict.

### Key Skills
- **Virtualization:** Proxmox VE (VirtIO SCSI, `virtio-win-guest-tools`, QEMU Guest Agent, snapshots) + bridged VMware Workstation clients.
- **Windows Server & AD:** Server 2025, AD DS forest deployment (`lab.dylanpierre.com`), DNS Server role, PowerShell domain joins (`Add-Computer`).
- **Networking & DNS:** Static IPv4 + router DHCP reservation, client-scoped AD DNS, split-horizon DNS resolution.
- **Troubleshooting:** ISO hash checks, Windows Panther logs (`setuperr.log`), cross-OS testing, `dmesg -wT`, and Memtest86+ DIMM/slot isolation.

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
| **Local Setup Account** | `WIN01` |

> [!TIP]
> Lab Administrator and DSRM passwords are omitted from this public repo.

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
<summary><strong>Phase 2: Windows 11 Client Provisioning &amp; Domain Join (In Progress)</strong> — Click to expand</summary>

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

</details>

---

## Troubleshooting Log

<a id="issue-1"></a>
### Issue 1: Windows Setup Boot Failures (Corrupted ISO Upload)
← [Phase 1, Step 1](#phase1-step1)

- **Symptom:** VM failed to boot into Windows Setup from the uploaded ISO.
- **Investigation:** Hardware tweaks did nothing. File hashes between the PC and Proxmox node did not match, even after re-uploading.
- **Cause:** Corruption during upload to the Proxmox node (later explained by faulty host RAM in [Issue 3](#issue-3)).
- **Fix:** Downloaded the ISO directly onto the Proxmox node by URL; VM booted cleanly.

<a id="issue-2"></a>
### Issue 2: No Disks Visible in Windows Setup
← [Phase 1, Step 1](#phase1-step1)

- **Symptom:** No storage devices appeared during disk selection despite an attached 60 GB disk.
- **Cause:** Windows Setup lacks native **VirtIO SCSI** drivers.
- **Fix:** Mounted `virtio-win-0.1.302.iso` and loaded `D:\amd64\2k25\viostor.inf`, exposing `Disk 0`.

<a id="issue-3"></a>
### Issue 3: Mid-Install Crashes (`0x80070570`) — Bad Host RAM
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

<a id="issue-4"></a>
### Issue 4: No Network Connectivity Post-Install (`ADDC1`)
← [Phase 1, Step 2](#phase1-step2)

- **Symptom:** No network access and no NIC shown under Network Adapters after install.
- **Cause:** Missing VirtIO NIC (`NetKVM`) driver.
- **Fix:** Ran `virtio-win-guest-tools`; network came up immediately.

<a id="issue-5"></a>
### Issue 5: Split-Horizon DNS Collision (Pi-hole → Cloudflare)
← [Phase 2, Step 3](#phase2-step3)

- **Symptom:** `Win11-Client-1` could not locate a Domain Controller for `lab.dylanpierre.com`.
- **Investigation:** `nslookup lab.dylanpierre.com` hit **Pi-hole (`192.168.0.196`)** and returned public Cloudflare proxy IPs instead of `ADDC1`:

  <img src="./assets/images/14-client-dns-split-horizon-issue.png" alt="Split-Horizon DNS Resolution via Pi-hole to Cloudflare" width="600" />

- **Cause:** `dylanpierre.com` is a live public domain on Cloudflare, so querying Pi-hole resolved `lab.dylanpierre.com` externally instead of returning `ADDC1`'s internal AD DNS/SRV records.
- **Fix:** Pointed `Win11-Client-1`'s `Ethernet0` DNS directly to `192.168.0.23` (`ADDC1`) with Alternate DNS blank, keeping non-lab home devices on Pi-hole.
