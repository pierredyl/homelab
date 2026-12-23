[← Back to Homelab Index](../README.md)

# Proxmox VE Active Directory Domain Controller (`ADDC1`)

![Status: Work in Progress](https://img.shields.io/badge/Status-Work%20in%20Progress-yellow)
![Hypervisor: Proxmox VE](https://img.shields.io/badge/Hypervisor-Proxmox%20VE-E57000)
![OS: Windows Server 2025](https://img.shields.io/badge/OS-Windows%20Server%202025-0078D6)
![Focus: AD DS & DNS](https://img.shields.io/badge/Services-AD%20DS%20%7C%20DNS-2E7D32)

> [!NOTE]
> **Project Status — Active Build (Phase 1 Complete):** This repository documents an ongoing enterprise-style homelab built on Proxmox VE. **Phase 1** covers provisioning, hardening/snapshotting, troubleshooting, and promoting the primary Windows Server 2025 Active Directory Domain Controller (`ADDC1`). Additional VMs, domain-joined clients, Group Policy baselines, and services will be added in upcoming phases.

## Overview

This project documents the end-to-end deployment of an on-premises Active Directory environment running on **Proxmox VE** (node `Interface`). Beyond the standard installation steps, this write-up captures real-world infrastructure troubleshooting across the storage, network, OS, hypervisor, and physical hardware layers — including isolating a defective RAM module through Windows Setup Panther logs, Linux kernel ring buffer inspection (`dmesg`), and slot-by-slot memory testing.

### Skills & Concepts Demonstrated
- **Virtualization & Guest Integration:** Proxmox VE VM provisioning, VirtIO SCSI paravirtualized storage (`viostor`), `virtio-win-guest-tools`, QEMU Guest Agent, and pre/post-change snapshot discipline.
- **Windows Server & Identity:** Windows Server 2025 Standard (Desktop Experience), Active Directory Domain Services (AD DS), new forest deployment (`lab.dylanpierre.com`), and DNS Server role configuration.
- **Networking:** Static IPv4 addressing paired with router-level DHCP reservation to prevent address conflicts.
- **Systematic Root-Cause Analysis (RCA):** Checksum verification, Windows Panther log forensics (`setuperr.log` / `setupact.log`), cross-OS fault isolation, Linux kernel log analysis (`dmesg -wT`), and hardware diagnostics (Memtest DIMM/slot isolation).

---

## Lab Architecture & Specifications

```mermaid
flowchart TB
    Router["Gateway / Router<br/>192.168.0.1/24<br/>DHCP Reservation: BC-24-11-0A-66-49 → .23"]
    subgraph Proxmox["Proxmox VE Host — Node: Interface"]
        ADDC1["VM 102: ADDC1<br/>Windows Server 2025 Standard<br/>192.168.0.23/24<br/>Roles: AD DS, DNS<br/>Forest: lab.dylanpierre.com"]
        Future["Upcoming Lab VMs (Planned)<br/>Windows Clients · Member Servers · Monitoring"]
    end
    LocalDNS["Local DNS<br/>192.168.0.196"]
    UpstreamDNS["Quad9 DNS<br/>9.9.9.9"]

    Router --- Proxmox
    ADDC1 -. "Pre-Promotion DNS" .-> LocalDNS
    ADDC1 -. "Fallback DNS" .-> UpstreamDNS
    Future -. "Planned Domain Join" .-> ADDC1
```

### VM `102` (`ADDC1`) Configuration

| Component | Configuration |
| --- | --- |
| **Proxmox Node / VM ID** | `Interface` (Intel Core i5-12450H, 4P+4E / 12T) / VM `102` (`ADDC1`) |
| **Operating System** | Windows Server 2025 Standard Evaluation (Desktop Experience) |
| **vCPU** | 4 Cores |
| **Memory** | 4096 MB (4 GB) |
| **Storage** | 60 GB Local Disk (`VirtIO SCSI Single`, `Discard` enabled) |
| **Guest Tooling** | QEMU Guest Agent (`qemu-ga-x86_64`) + `virtio-win-guest-tools` (`v0.1.302`) |
| **IPv4 Address / Subnet** | `192.168.0.23` / `255.255.255.0` (`/24`, network `192.168.0.0/24`) |
| **Default Gateway** | `192.168.0.1` |
| **MAC Address (Reserved)** | `BC-24-11-0A-66-49` (static DHCP reservation on gateway) |
| **DNS (Pre-Promotion)** | Preferred: `192.168.0.196` · Alternate: `9.9.9.9` |
| **AD Forest / Root Domain** | `lab.dylanpierre.com` |
| **AD DS Paths** | Database & Logs: `C:\WINDOWS\NTDS` · SYSVOL: `C:\WINDOWS\SYSVOL` |

> [!TIP]
> **Security Note:** Lab Administrator and Directory Services Restore Mode (DSRM) credentials are intentionally omitted from this public documentation.

---

## Phase 1: Build Walkthrough

### 1. OS Installation & VirtIO Storage Driver Injection

To maximize disk performance and enable trim/discard support on Proxmox, the VM was configured with a **VirtIO SCSI Single** controller rather than emulated IDE/SATA. Because Windows Setup does not include paravirtualized VirtIO drivers out of the box, the [`virtio-win-0.1.302.iso`](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/virtio-win-0.1.302.iso) image was mounted as a secondary CD/DVD drive during setup.

1. Selected **Windows Server 2025 Standard Evaluation (Desktop Experience)**.

   ![Windows Server 2025 Image Selection](./assets/images/01-windows-server-image-selection.png)

2. Loaded the **Red Hat VirtIO SCSI controller** driver (`D:\amd64\2k25\viostor.inf`) so Windows Setup could detect the 60 GB virtual disk.

   ![VirtIO SCSI Driver Selection](./assets/images/02-virtio-scsi-driver.png)

3. Verified the resulting GPT/UEFI disk layout on `Disk 0` (`200 MB` EFI System, `16 MB` MSR, `59.8 GB` Primary) and completed OS installation.

   ![Windows Server Disk Partition Layout](./assets/images/03-disk-partition-layout.png)

---

### 2. Guest Integration, Snapshotting & Patching

Immediately after first boot:
1. Installed the **QEMU Guest Agent** (`qemu-ga-x86_64`) for clean host-to-guest shutdowns, IP reporting, and filesystem freeze during snapshots/backups.
2. Ran the **`virtio-win-guest-tools`** installer to provide missing paravirtualized drivers (including the VirtIO network adapter, ballooning, and display drivers).
3. Took a Proxmox snapshot (`PreWinUpdate`, including RAM state) as a clean rollback point before applying updates.

   ![Proxmox PreWinUpdate Snapshot](./assets/images/04-proxmox-pre-winupdate-snapshot.png)

4. Ran **Windows Update** and installed all available security, cumulative, and optional updates.

---

### 3. Static IP Addressing & DHCP Reservation

Domain Controllers and DNS servers require predictable, non-changing IP addresses. To ensure reliability on the LAN:

1. Configured a static IPv4 address (`192.168.0.23/24`, gateway `192.168.0.1`) on the Windows network adapter.

   ![Static IPv4 Network Configuration](./assets/images/05-static-ipv4-config.png)

2. Added a matching **DHCP reservation** on the router for MAC address `BC-24-11-0A-66-49` → `192.168.0.23` so the router's DHCP pool cannot lease the same address to another host.

   ![Router DHCP Reservation](./assets/images/06-router-dhcp-reservation.png)

---

### 4. Active Directory Domain Services & DNS Promotion

1. Opened **Add Roles and Features Wizard** in Server Manager and installed **Active Directory Domain Services** and **DNS Server** (along with the default management tools).

   ![Installing AD DS and DNS Server Roles](./assets/images/07-ad-ds-and-dns-roles.png)

2. Promoted the server to a Domain Controller by creating a new forest with root domain name **`lab.dylanpierre.com`** and configuring a DSRM recovery password.

   ![AD DS Forest Configuration](./assets/images/08-ad-ds-forest-configuration.png)

3. Kept the default AD DS database, log, and SYSVOL paths (`C:\WINDOWS\NTDS` and `C:\WINDOWS\SYSVOL`), passed the prerequisites check, and completed promotion.

   ![AD DS Default Paths](./assets/images/09-ad-ds-default-paths.png)

4. Captured a second **Proxmox snapshot** once AD DS promotion and post-reboot verification completed.

---

## Troubleshooting Log (Root Cause Analysis)

Several non-trivial issues surfaced during this build. Documenting the full diagnostic process highlights how faults were isolated across network, driver, OS, hypervisor, and physical hardware layers.

### Issue 1: Windows Setup Boot Failures (ISO Corruption)
- **Symptom:** The VM repeatedly failed to boot into Windows Setup from the uploaded ISO.
- **Investigation:** Adjusting Proxmox VM hardware settings had no effect. Comparing file hashes between the local workstation and the Proxmox node showed a **checksum mismatch** — and re-uploading the ISO produced another mismatch.
- **Root Cause:** Data corruption occurring during the upload/transfer path from the workstation to the Proxmox node (later corroborated by the faulty host RAM identified in Issue 3).
- **Resolution:** Downloaded the ISO directly onto the Proxmox node via URL and verified integrity. The VM booted cleanly into Windows Setup.

### Issue 2: No Storage Devices Visible in Windows Setup
- **Symptom:** The disk selection screen listed no available drives despite a 60 GB virtual disk being attached.
- **Root Cause:** The VM used a paravirtualized **VirtIO SCSI Single** controller, which Windows Server Setup does not include natively.
- **Resolution:** Mounted `virtio-win-0.1.302.iso` and loaded `D:\amd64\2k25\viostor.inf` (Red Hat VirtIO SCSI controller), immediately exposing `Disk 0`.

### Issue 3: Mid-Install Crashes (`0x80070570`) — Defective Host RAM
- **Symptom:** Windows Server Setup consistently crashed partway through applying the OS image.
- **Investigation:**
  1. Inspected Windows Setup Panther logs (`X:\Windows\Panther\setuperr.log`, `setupact.log`, and post-crash `C:\$WINDOWS.~BT\Sources\Panther\setuperr.log`), which surfaced a WIM apply corruption error:
     ```text
     2026-12-20 02:42:12, Error SP SPWIMCallback: Error in apply of
     \\?\Volume{d7950138-aa3a-43d9-8c6b-3320c12fac91}\$WINDOWS.~BT\NewOS\Windows\WinSxS\wow64_microsoft-windows-security-spp-tools_31bf3856ad364e35_10.0.2...
     CApplyWIM: Failure while applying image 2 for E:\Sources\Install.wim. Error 0x80070570[gle=0x00000570]
     ```
     *(Error `0x80070570` = `ERROR_FILE_CORRUPT`.)*
  2. Verified the ISO itself was healthy. Ruled out firmware and storage bus issues by testing **SeaBIOS** and switching from **VirtIO** to **IDE** — failures persisted.
  3. Tested an **Ubuntu** installation on the same VM to rule out Windows-specific causes; it also failed, pointing to the Proxmox host rather than the guest OS.
  4. Monitored the Proxmox host kernel ring buffer with `dmesg -wT` and observed widespread segmentation faults across unrelated host services (`pvestatd`, `call_rcu`, `pve-firewall`, etc.) — a classic indicator of memory instability.
  5. Ran **Memtest86+ v7.20** and systematically isolated both DIMMs across both motherboard slots:
     - **Both sticks installed:** Hundreds of errors within seconds.
     - **Stick A in Slot 1:** Hundreds of errors.
     - **Stick B in Slot 1:** 1 error; re-tested **Stick B in Slot 2** → **0 errors**.
     - **Stick A in Slot 2:** Hundreds of errors.

     ![Memtest86+ v7.20 Memory Failure on Host Interface](./assets/images/10-memtest86-ram-failure.jpg)
     *Memtest86+ v7.20 failure on the Proxmox host (`i5-12450H`), showing a bit-flip during Test #6 (`Expected: 0000000000000040` vs. `Found: 0000000000000050` at `0000387ec018`).*
- **Root Cause:** Faulty physical RAM module (**Stick A**) on the Proxmox host causing silent memory corruption during disk/WIM writes and host daemon segfaults.
- **Resolution:** Removed the defective RAM module, leaving the verified healthy DIMM installed. Re-attempted the Windows Server 2025 installation, which completed without error.

### Issue 4: No Network Connectivity Post-Install
- **Symptom:** After OS installation completed, the VM had no network access and no adapter listed under Windows Network Adapters.
- **Root Cause:** Missing VirtIO network adapter (`NetKVM`) driver for the paravirtualized Proxmox NIC.
- **Resolution:** Installed `virtio-win-guest-tools`, which installed the VirtIO network driver and immediately restored connectivity.

---

## Project Roadmap (In Progress)

- [x] **Phase 1: Core Hypervisor & Primary Domain Controller (`ADDC1`)**
  - [x] Diagnose and resolve host hardware stability (defective DIMM isolation)
  - [x] Provision Windows Server 2025 VM with VirtIO SCSI + QEMU Guest Agent
  - [x] Configure static IPv4 & router DHCP reservation (`192.168.0.23`)
  - [x] Install AD DS & DNS roles and promote forest `lab.dylanpierre.com`
  - [x] Establish Proxmox snapshot checkpoints (`PreWinUpdate` and post-promotion)
- [ ] **Phase 2: Active Directory Administration & Domain Hardening** *(Planned)*
  - [ ] Verify AD-integrated DNS zones, reverse lookup zone, and DNS forwarders
  - [ ] Design Organizational Unit (OU) hierarchy, security groups, and least-privilege admin accounts
  - [ ] Implement Group Policy Objects (GPOs) and security baselines
- [ ] **Phase 3: Client Workstations & Lab Expansion** *(Planned)*
  - [ ] Provision Windows client VMs and join them to `lab.dylanpierre.com`
  - [ ] Document login, GPO validation, and DNS resolution from domain-joined endpoints
  - [ ] Expand lab with additional member servers / Linux hosts / monitoring or SIEM tooling
