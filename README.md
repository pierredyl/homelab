# Homelab Portfolio

![Status: Active Build](https://img.shields.io/badge/Status-Active%20Build-yellow)
![Hypervisor: Proxmox VE](https://img.shields.io/badge/Hypervisor-Proxmox%20VE-E57000)
![Domain: lab.dylanpierre.com](https://img.shields.io/badge/AD%20Forest-lab.dylanpierre.com-0078D6)

> [!NOTE]
> **Work in Progress:** Ongoing homelab builds, configurations, and troubleshooting logs. Each folder covers a specific project.

## Overview

Self-hosted infrastructure lab running on **Proxmox VE** focused on Active Directory, Windows Server, DNS/networking, virtualization, and hands-on troubleshooting across OS, hypervisor, and hardware layers.

---

## Projects

| Module | Status | Summary | Stack |
| --- | --- | --- | --- |
| [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) | 🟢 Complete | Windows Server 2025 Domain Controller (`ADDC1`) on Proxmox VE + bridged Windows 11 Pro client (`Win11-Client-1`) via VMware Workstation. Covers VirtIO setup, client-level AD DNS, bad RAM isolation, split-horizon DNS, GPO workstation admin delegation, local break-glass & public-workstation hardening GPOs, and CSV-driven PowerShell AD user onboarding automation. | Proxmox VE, VMware Workstation, Server 2025, Win 11 Pro, AD DS, DNS, GPO, PowerShell, Pi-hole, VirtIO, Memtest86+ |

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

---

## Repo Structure

```text
homelab/
├── README.md                    # Overview and project index
└── proxmox-ad-dc/               # AD DS/DNS Domain Controller + Win 11 Pro client
    ├── README.md                # Specs, collapsible build walkthroughs, and RCA log
    ├── scripts/                 # PowerShell AD onboarding automation & sample CSV
    │   ├── New-LabUsers.ps1
    │   └── users.csv
    └── assets/
        └── images/              # Screenshots and diagnostic captures
```

> [!TIP]
> Passwords, secrets, and raw notes (`raw/`) are excluded from this repository.
