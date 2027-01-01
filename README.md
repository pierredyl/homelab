# Homelab Portfolio

![Status: Active Build](https://img.shields.io/badge/Status-Active%20Build-yellow)
![Hypervisor: Proxmox VE](https://img.shields.io/badge/Hypervisor-Proxmox%20VE-E57000)
![Domain: lab.dylanpierre.com](https://img.shields.io/badge/AD%20Forest-lab.dylanpierre.com-0078D6)

> [!NOTE]
> **Work in Progress:** Ongoing homelab builds, configurations, and troubleshooting logs. Each folder covers a specific project.

## Overview

Self-hosted infrastructure lab running on **Proxmox VE** and **Microsoft Entra ID**, focused on Active Directory, hybrid cloud identity, Windows Server, DNS/networking, PowerShell automation, and hands-on troubleshooting across OS, hypervisor, cloud, and hardware layers.

---

## Projects

| Module | Status | Summary | Stack |
| --- | --- | --- | --- |
| [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) | 🟢 Complete | Windows Server 2025 Domain Controller (`ADDC1`) on Proxmox VE + bridged Windows 11 Pro client (`Win11-Client-1`) via VMware Workstation. Covers VirtIO setup, client-level AD DNS, bad RAM isolation, split-horizon DNS, GPO workstation admin delegation, local break-glass & public-workstation hardening GPOs, and CSV-driven PowerShell AD user onboarding automation. | Proxmox VE, VMware Workstation, Server 2025, Win 11 Pro, AD DS, DNS, GPO, PowerShell, Pi-hole, VirtIO, Memtest86+ |
| [`entra-hybrid-sync/`](./entra-hybrid-sync/README.md) | 🟡 In Progress | Extends [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) into hybrid identity with **Microsoft Entra ID** and **Entra Cloud Sync**. Covers Cloudflare DNS TXT verification for `lab.dylanpierre.com`, least-privilege `Hybrid Identity Administrator` agent registration, auto-rotated `gMSA` service account setup, and resolving IE Enhanced Security and `AADSTS50020` errors. | Microsoft Entra ID, Entra Cloud Sync, gMSA, Cloudflare DNS, AD DS, Windows Server 2025 |

---

## Environment

| Component | Details |
| --- | --- |
| **Proxmox Host** | `Interface` — Intel Core i5-12450H (4P+4E / 12T) |
| **LAN** | `192.168.0.0/24` (Gateway: `192.168.0.1`) |
| **AD Forest** | `lab.dylanpierre.com` |
| **Primary DC** | `ADDC1` — VM `102` (`192.168.0.23`) |
| **LAN DNS** | Pi-hole (`192.168.0.196`) + Quad9 (`9.9.9.9`) |
| **Client VM** | `Win11-Client-1` — Windows 11 Pro on VMware Workstation (`192.168.0.38`, Bridged) |
| **Cloud Identity** | Microsoft Entra ID (`lab.dylanpierre.com` verified primary) + Entra Cloud Sync Agent on `ADDC1` |

---

## Repo Structure

```text
homelab/
├── README.md                    # Overview and project index
├── proxmox-ad-dc/               # Project 1: On-prem AD DS/DNS DC + Win 11 client + PowerShell
│   ├── README.md                # Specs, collapsible build walkthroughs, and RCA log
│   ├── scripts/                 # PowerShell AD onboarding automation & sample CSV
│   │   ├── New-LabUsers.ps1
│   │   └── users.csv
│   └── assets/
│       └── images/              # Screenshots and diagnostic captures
└── entra-hybrid-sync/           # Project 2: Hybrid AD -> Microsoft Entra ID (Cloud Sync)
    ├── README.md                # Architecture, subdomain TXT verification, gMSA & agent setup
    └── assets/
        └── images/              # Redacted screenshots and troubleshooting captures
```

> [!TIP]
> Passwords, secrets, and raw notes (`raw/`) are excluded from this repository.
