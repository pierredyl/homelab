# Homelab Documentation

`Domain: lab.dylanpierre.com` · `Hypervisor: Proxmox VE` · `Cloud: Microsoft Entra ID`

Documentation, build walkthroughs, PowerShell scripts, and troubleshooting notes for my home lab. Written as a practical reference of how each piece is built, configured, and fixed when things break.

## Guides

| Guide | Status | Overview |
| --- | --- | --- |
| [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) | Complete | Deploying a Windows Server 2025 Domain Controller on Proxmox VE, joining a bridged Windows 11 Pro client, configuring workstation Group Policies, and automating user onboarding with PowerShell. |
| [`entra-hybrid-sync/`](./entra-hybrid-sync/README.md) | Active | Extending [`proxmox-ad-dc/`](./proxmox-ad-dc/README.md) into hybrid identity with Microsoft Entra ID using Cloud Sync, subdomain DNS verification, OU-scoped sync, and Microsoft Entra hybrid join. |

## Lab Inventory

| Component | Details |
| --- | --- |
| **Proxmox Host** | `Interface` (Intel Core i5-12450H, 8 GB RAM) |
| **LAN** | `192.168.0.0/24` (Gateway `192.168.0.1`) |
| **AD Forest** | `lab.dylanpierre.com` (`ADLAB`) |
| **Primary DC** | `ADDC1` — VM `102`, Server 2025 (`192.168.0.23`) |
| **Client VM** | `Win11-Client-1` — Win 11 Pro, VMware Bridged (`192.168.0.38`) |
| **LAN DNS** | Pi-hole (`192.168.0.196`), fallback Quad9 (`9.9.9.9`) |
| **Cloud Identity** | Microsoft Entra ID (`lab.dylanpierre.com`), Entra Cloud Sync on `ADDC1` |

## Repository Layout

```text
homelab/
├── README.md                    # Lab inventory and guide index
├── proxmox-ad-dc/               # On-prem AD DS/DNS, client join, GPOs & PowerShell
│   ├── README.md
│   ├── scripts/
│   │   ├── New-LabUsers.ps1
│   │   └── users.csv
│   └── assets/images/
└── entra-hybrid-sync/           # Hybrid AD -> Microsoft Entra ID (Cloud Sync & Hybrid Join)
    ├── README.md
    └── assets/images/
```
