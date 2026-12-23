# Homelab Infrastructure Portfolio

![Status: Active Build](https://img.shields.io/badge/Status-Active%20Build-yellow)
![Hypervisor: Proxmox VE](https://img.shields.io/badge/Hypervisor-Proxmox%20VE-E57000)
![Domain: lab.dylanpierre.com](https://img.shields.io/badge/AD%20Forest-lab.dylanpierre.com-0078D6)

> [!NOTE]
> **Work in Progress:** This repository is a living portfolio documenting my self-hosted IT and systems administration homelab. Each subdirectory covers a standalone build, service deployment, or troubleshooting write-up as the environment grows.

## Overview

This homelab is built on **Proxmox VE** to practice real-world enterprise infrastructure workflows — from hypervisor administration, Windows Server / Active Directory, and DNS/networking to systematic fault isolation across OS, hypervisor, and physical hardware layers.

---

## Projects & Lab Modules

| Module | Status | Description | Key Technologies |
| --- | --- | --- | --- |
| [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) | 🟡 Phase 1 Complete | Deployment of primary Windows Server 2025 Active Directory Domain Controller (`ADDC1`) on Proxmox VE, including VirtIO integration, static IP/DHCP reservation, snapshot discipline, and hardware-level RAM failure RCA. | Proxmox VE, Windows Server 2025, AD DS, DNS, VirtIO, Memtest86+ |
| *Upcoming Modules* | ⚪ Planned | Domain-joined Windows clients, OU/GPO security baselines, Linux/Docker services, networking/VLAN segmentation, and monitoring/logging. | Windows 11, GPO, Linux, Monitoring |

---

## Core Environment

| Component | Details |
| --- | --- |
| **Proxmox Host** | Node `Interface` — 12th Gen Intel Core i5-12450H (4P+4E / 12T) |
| **LAN Subnet** | `192.168.0.0/24` (Gateway: `192.168.0.1`) |
| **Active Directory Forest** | `lab.dylanpierre.com` |
| **Primary Domain Controller** | `ADDC1` — VM `102` (`192.168.0.23`) |

---

## Repository Structure

```text
homelab/
├── README.md                    # Lab overview and project index
└── proxmox-ad-dc/               # Phase 1: Windows Server 2025 AD DS & DNS on Proxmox VE
    ├── README.md                # Full build walkthrough, specs, and troubleshooting log
    └── assets/
        └── images/              # Screenshots and diagnostic captures
```

> [!TIP]
> Credentials, secrets, and raw unredacted artifacts are intentionally excluded from this repository.
