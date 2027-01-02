# Homelab Documentation

![Status: Active Lab](https://img.shields.io/badge/Status-Active%20Lab-yellow)
![Hypervisor: Proxmox VE](https://img.shields.io/badge/Hypervisor-Proxmox%20VE-E57000)
![Domain: lab.dylanpierre.com](https://img.shields.io/badge/AD%20Forest-lab.dylanpierre.com-0078D6)

> [!NOTE]
> Living documentation for my home lab: architecture notes, step-by-step build walkthroughs, PowerShell scripts, and troubleshooting logs. Each folder documents a self-contained build.

## Overview

A self-hosted lab built on **Proxmox VE** and **Microsoft Entra ID** for testing Windows Server, Active Directory, hybrid cloud identity, networking, and automation. Everything here is written up as a personal reference and practical walkthrough, including what broke and how I fixed it.

---

## Lab Builds & Walkthroughs

| Guide | Status | What's Documented | Stack |
| --- | --- | --- | --- |
| [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) | 🟢 Complete | Deploying an on-premises Windows Server 2025 Domain Controller on Proxmox VE, joining a Windows 11 Pro client, configuring workstation Group Policies, and automating user onboarding with PowerShell. | Proxmox VE, Server 2025, Win 11 Pro, AD DS/DNS, GPO, PowerShell |
| [`entra-hybrid-sync/`](./entra-hybrid-sync/README.md) | 🟡 In Progress | Extending [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) into hybrid identity with Microsoft Entra ID using Cloud Sync, subdomain DNS verification, OU-scoped user/group/device sync, and Microsoft Entra hybrid join. | Microsoft Entra ID, Entra Cloud Sync, Hybrid Join, Cloudflare DNS, AD DS |

---

## Lab Environment

| Component | Details |
| --- | --- |
| **Proxmox Host** | `Interface` (Intel Core i5-12450H, 4P+4E / 12T) |
| **LAN** | `192.168.0.0/24` (Gateway: `192.168.0.1`) |
| **AD Forest** | `lab.dylanpierre.com` |
| **Primary DC** | `ADDC1`, VM `102` (`192.168.0.23`) |
| **LAN DNS** | Pi-hole (`192.168.0.196`) + Quad9 (`9.9.9.9`) |
| **Client VM** | `Win11-Client-1`, Windows 11 Pro on VMware Workstation (`192.168.0.38`, Bridged) |
| **Cloud Identity** | Microsoft Entra ID (`lab.dylanpierre.com` verified primary) + Entra Cloud Sync Agent on `ADDC1` + Hybrid Joined `Win11-Client-1` |

---

## Repo Structure

```text
homelab/
├── README.md                    # Lab overview, environment inventory, and guide index
├── proxmox-ad-dc/               # On-prem AD DS/DNS Domain Controller + Win 11 client + PowerShell
│   ├── README.md                # Specs, step-by-step walkthrough, and troubleshooting log
│   ├── scripts/                 # PowerShell AD onboarding script & sample CSV
│   │   ├── New-LabUsers.ps1
│   │   └── users.csv
│   └── assets/
│       └── images/              # Screenshots and diagnostic captures
└── entra-hybrid-sync/           # Hybrid AD -> Microsoft Entra ID (Cloud Sync & Hybrid Join)
    ├── README.md                # Architecture, step-by-step walkthrough, and troubleshooting log
    └── assets/
        └── images/              # Redacted screenshots and troubleshooting captures
```


