[← Back to Homelab Index](../README.md)

# Hybrid Identity: On-Premises AD to Microsoft Entra ID (`Cloud Sync`)

![Status: In Progress](https://img.shields.io/badge/Status-In%20Progress-yellow)
![Prerequisite: proxmox-ad-dc](https://img.shields.io/badge/Builds%20On-proxmox--ad--dc-0078D6)
![Cloud: Microsoft Entra ID](https://img.shields.io/badge/Cloud-Microsoft%20Entra%20ID-0078D6)
![Sync: Entra Cloud Sync](https://img.shields.io/badge/Sync-Entra%20Cloud%20Sync-2E7D32)

> [!NOTE]
> **Status: Phases 1–4 Complete**
> - **Prerequisite:** Builds directly on [`proxmox-ad-dc/`](../proxmox-ad-dc/README.md) (`ADDC1`, `lab.dylanpierre.com`).
> - **Phase 1:** Entra ID tenant setup, Cloudflare DNS TXT verification for the `lab.dylanpierre.com` subdomain, and setting it as primary.
> - **Phase 2:** Deploying the **Microsoft Entra Cloud Sync** provisioning agent on `ADDC1` with a dedicated least-privilege `Hybrid Identity Administrator` account and an auto-rotated Group Managed Service Account (`gMSA`).
> - **Phase 3:** Restructuring `ADDC1` OUs to isolate on-prem admin accounts (`Lab/Admin/{Users,Groups}`), configuring OU-scoped `AD to Microsoft Entra ID` Cloud Sync with Password Hash Sync, validating via **Provision on demand**, and verifying synced users and department groups in Entra ID.
> - **Phase 4:** Configuring the Active Directory Service Connection Point (SCP) via `ConfigureSCP.ps1`, enabling **Device sync** with a lab-sized accidental deletion threshold (`5`), scoping `Lab/Workstations`, resolving a `SkipReason: JoinNotFound` (`userCertificate`) device provisioning error, and verifying `Win11-Client-1` in Entra ID as **Microsoft Entra hybrid joined**.

## Overview

This project extends my on-premises Active Directory lab ([`proxmox-ad-dc/`](../proxmox-ad-dc/README.md)) into a **hybrid identity** environment with **Microsoft Entra ID**. Instead of running the heavier traditional Entra Connect Sync server (which requires a local SQL database), I chose **Microsoft Entra Cloud Sync**, a lightweight provisioning agent managed from the Entra admin center that fits cleanly on my 8 GB Proxmox host. The write-up covers verifying the `lab.dylanpierre.com` subdomain via Cloudflare DNS without touching my root personal domain, fixing IE Enhanced Security and `AADSTS50020` sign-in errors during agent registration, configuring a gMSA service account, isolating on-prem admin accounts under Microsoft's Enterprise Access Model, scoping Cloud Sync to `Lab/Users`, `Lab/Groups`, and `Lab/Workstations` with Password Hash Synchronization and Device Sync, configuring the forest SCP for **Microsoft Entra hybrid join**, and troubleshooting a `JoinNotFound` (`userCertificate`) device sync issue on an on-demand Windows 11 client.

### Key Skills
- **Cloud Identity & Hybrid Architecture (Microsoft Entra ID):** Tenant access configuration, custom subdomain verification, least-privilege admin roles (`Hybrid Identity Administrator`), cloud-only vs. external Microsoft Accounts (`live.com`), managed (PHS) vs. federated auth, and Same Sign-On vs. Single Sign-On (SSO) design.
- **Hybrid Identity, Directory Sync & Hybrid Join:** Microsoft Entra Cloud Sync provisioning agent installation, OU-scoped `AD to Microsoft Entra ID` user/group/device sync, Password Hash Synchronization (PHS), Active Directory Service Connection Point (SCP) deployment (`ConfigureSCP.ps1`), **Provision on demand** validation (`Get-ADUser` / `Get-ADComputer` DN lookup), and agent health verification (`services.msc` + Entra admin center).
- **Privilege Separation & Service Account Security:** Isolating on-prem admin accounts and groups (`Lab/Admin/{Users,Groups}`) from cloud sync under Microsoft's Enterprise Access Model, tuning accidental deletion thresholds (`5`), and deploying a Group Managed Service Account (`provAgentgMSA` / `pGMSA_4b14652b$`) for automated password rotation.
- **DNS Management (Cloudflare):** Scoped subdomain `TXT` verification (`lab.dylanpierre.com`) inside the `dylanpierre.com` zone without impacting root web or email records.
- **Troubleshooting:** Windows Server IE Enhanced Security Configuration blocks (`login.live.com`), `AADSTS50020` personal MSA authentication failures, and Cloud Sync device provisioning `JoinNotFound` skips caused by an unpopulated `userCertificate` attribute.

---

## Architecture & Specs

```mermaid
flowchart TB
    subgraph OnPrem["On-Premises LAN: Proxmox VE (Interface) &amp; VMware Workstation"]
        ADDC1["VM 102: ADDC1<br/>Windows Server 2025<br/>Forest: lab.dylanpierre.com (SCP Configured)<br/>192.168.0.23/24"]
        InScope["In-Scope OUs<br/>Lab/Users, Lab/Groups &amp; Lab/Workstations"]
        Excluded["Excluded OUs (On-Prem Only)<br/>Lab/Admin/{Users,Groups}"]
        WIN11["Win11-Client-1<br/>Windows 11 Pro (192.168.0.38)<br/>Writes userCertificate via SCP"]
        Agent["Entra Cloud Sync Agent<br/>Service Account: lab.dylanpierre.com\\pGMSA_4b14652b$<br/>Updater: NT Authority\\System"]
        ADDC1 --- InScope
        ADDC1 --- Excluded
        WIN11 -. "Reads SCP / Stamps userCertificate" .-> ADDC1
        InScope --- Agent
    end

    Cloudflare["Cloudflare Public DNS<br/>Zone: dylanpierre.com<br/>TXT: lab → MS=ms42372805"]

    subgraph Cloud["Microsoft Entra ID Tenant"]
        Domain["Verified Primary Domain<br/>lab.dylanpierre.com<br/>(Fallback: pierredhomelabgmail.onmicrosoft.com)"]
        Admin["Cloud Sync Admin<br/>entra-sync-admin@lab.dylanpierre.com<br/>Role: Hybrid Identity Administrator"]
        CloudSync["Entra Connect | Cloud Sync<br/>Agent: Active · PHS: Enabled<br/>Device Sync: Enabled"]
        HybridDevice["Entra Devices<br/>Win11-Client-1 (Microsoft Entra hybrid joined)"]
        CloudSync --> HybridDevice
    end

    Agent -- "Outbound HTTPS (443)" --> CloudSync
    Cloudflare -. "Subdomain TXT Verification" .-> Domain
    Admin -. "Registers Agent" .-> CloudSync
```

<details>
<summary><strong>Hybrid Identity Environment &amp; Account Specifications</strong> (Click to expand)</summary>

| Component | Configuration |
| --- | --- |
| **Prerequisite Lab** | [`proxmox-ad-dc/`](../proxmox-ad-dc/README.md): `ADDC1` (`WIN-7QSLVKPN8HR.lab.dylanpierre.com`, `192.168.0.23`) |
| **On-Premises Forest** | `lab.dylanpierre.com` (NetBIOS: `ADLAB`) |
| **Entra Default Domain** | `pierredhomelabgmail.onmicrosoft.com` |
| **Verified Custom Domain** | `lab.dylanpierre.com` (Primary, verified via Cloudflare `TXT` record on `lab`) |
| **Cloud Registration Account** | `entra-sync-admin@lab.dylanpierre.com` (Cloud-only, **Hybrid Identity Administrator**) |
| **Sync Engine** | Microsoft Entra Connect Provisioning Agent (`AD to Microsoft Entra ID` Cloud Sync) |
| **On-Prem Service Account** | Auto-created gMSA (`lab.dylanpierre.com\pGMSA_4b14652b$`) |
| **Agent Services (`ADDC1`)** | `Microsoft Azure AD Connect Provisioning Agent` + `Microsoft Azure AD Connect Agent Updater` |
| **In-Scope OUs** | `OU=Users,OU=Lab,...` · `OU=Groups,OU=Lab,...` · `OU=Workstations,OU=Lab,DC=lab,DC=dylanpierre,DC=com` |
| **Excluded On-Prem OUs** | `Lab/Admin/Users` (`dylan-adm`) · `Lab/Admin/Groups` (`Workstation Admins`) |
| **Forest SCP (`ADDC1`)** | `azureADName:pierredhomelabgmail.onmicrosoft.com` · `azureADId:9f88d34a-4b38-4d49-a399-fb0af4da0c9b` |
| **Sync Options** | Password Hash Sync: `Enabled` · Device Sync: `Enabled` · Accidental Deletion Prevention: `Enabled` (`5`) |

</details>

---

## Build Walkthroughs

<details>
<summary><strong>Phase 1: Entra Tenant Prep &amp; Subdomain Verification (<code>lab.dylanpierre.com</code>)</strong> (Click to expand)</summary>

<a id="phase1-step1"></a>
### 1. Tenant Access & Custom Domain Setup

1. Enabled **Access management for Azure resources** on the tenant so the tenant owner account can manage subscriptions and directory resources cleanly.

   <img src="./assets/images/01-azure-access-management-toggle.png" alt="Access Management for Azure Resources Enabled" width="600" />

2. Opened **Default Directory → Custom domain names** in the Azure / Entra portal. By default, only the initial tenant domain (`pierredhomelabgmail.onmicrosoft.com`) was present.

   <img src="./assets/images/02-entra-custom-domains-initial.png" alt="Entra ID Custom Domain Names Showing Default onmicrosoft.com Domain" width="650" />

---

<a id="phase1-step2"></a>
### 2. Verifying `lab.dylanpierre.com` via Cloudflare DNS

To keep my real personal domain (`dylanpierre.com`) separate from the homelab while still letting on-prem `@lab.dylanpierre.com` users sync 1-to-1 into Entra ID, I added **only the `lab.dylanpierre.com` subdomain** as a custom domain:

1. Added `lab.dylanpierre.com` in Entra ID, which generated the ownership verification string (`MS=ms42372805`).
2. Opened **DNS → Records** for `dylanpierre.com` in Cloudflare and clicked **+ Add record**.

   <img src="./assets/images/03-cloudflare-dns-records-page.png" alt="Cloudflare DNS Records Page for dylanpierre.com" width="650" />

3. Created a `TXT` record with **Name** set strictly to **`lab`** (not `@`), **Content** set to `MS=ms42372805`, and **TTL** on `Auto`. Because `TXT` records only hold verification metadata and this record lives specifically on `lab.dylanpierre.com`, it has zero impact on root `dylanpierre.com` web or email records.

   <img src="./assets/images/04-cloudflare-txt-record-lab-subdomain.png" alt="Adding TXT Record for lab.dylanpierre.com in Cloudflare" width="550" />

4. Returned to Entra ID, verified `lab.dylanpierre.com`, and set it as the **Primary** domain.

   <img src="./assets/images/05-entra-make-lab-domain-primary.png" alt="Setting lab.dylanpierre.com as Primary Domain in Entra ID" width="480" />

</details>

<details>
<summary><strong>Phase 2: Microsoft Entra Cloud Sync Provisioning Agent Deployment</strong> (Click to expand)</summary>

<a id="phase2-step1"></a>
### 1. Downloading & Installing the Provisioning Agent

1. In the **Microsoft Entra admin center** (`Entra ID → Entra Connect → Cloud sync → Agents`), downloaded the on-premises provisioning agent on my main workstation and copied the installer over to `ADDC1` so I wouldn't have to browse the web or sign into cloud portals from the Domain Controller's browser.

   <img src="./assets/images/06-entra-cloud-sync-download-agent.png" alt="Downloading Microsoft Entra Cloud Sync On-Premises Agent" width="650" />

2. Ran the **Microsoft Entra Provisioning Agent Package Setup** installer on `ADDC1` and accepted the license terms.

   <img src="./assets/images/07-provisioning-agent-setup-start.png" alt="Microsoft Entra Provisioning Agent Package Setup" width="450" />

---

<a id="phase2-step2"></a>
### 2. Authenticating the Agent with a Dedicated `Hybrid Identity Administrator`

During the **Connect Microsoft Entra ID** step of the configuration wizard, I ran into two blockers before authentication succeeded:

- **IE Enhanced Security Configuration** blocked `https://login.live.com` inside the wizard's embedded sign-in dialog ([Issue 1](#issue-1)).

  <img src="./assets/images/08-ie-enhanced-security-login-live-block.png" alt="Internet Explorer Enhanced Security Configuration Blocking login.live.com" width="420" />

- Trying to authenticate with the personal Microsoft Account (`pierredhomelab@gmail.com`) failed with **`AADSTS50020`** because Entra Connect rejects personal `live.com` external accounts ([Issue 2](#issue-2)).

  <img src="./assets/images/09-agent-connect-entra-msa-attempt.png" alt="Initial Agent Authentication Attempt with Personal Microsoft Account" width="550" />

  <img src="./assets/images/10-aadsts50020-live-com-account-error.png" alt="AADSTS50020 Error Rejecting Personal live.com Account" width="420" />

To resolve `AADSTS50020` using least privilege:

1. Created a dedicated cloud-only account (`entra-sync-admin@lab.dylanpierre.com`) under **Users → Create new user** in Entra ID.

   <img src="./assets/images/11-entra-create-entra-sync-admin-user.png" alt="Creating Cloud-Only entra-sync-admin User in Entra ID" width="580" />

2. Assigned the **Hybrid Identity Administrator** directory role (the exact least-privilege role required for Cloud Sync instead of full Global Administrator).

   <img src="./assets/images/12-entra-assign-hybrid-identity-admin-role.png" alt="Assigning Hybrid Identity Administrator Role to entra-sync-admin" width="650" />

3. Authenticated the Provisioning Agent on `ADDC1` using **`entra-sync-admin@lab.dylanpierre.com`**.

   <img src="./assets/images/13-agent-retry-entra-sync-admin.png" alt="Re-authenticating Provisioning Agent with entra-sync-admin" width="550" />

---

<a id="phase2-step3"></a>
### 3. Configuring the gMSA Service Account & Linking `lab.dylanpierre.com`

1. On **Configure Service Account**, selected **Create gMSA** and provided one-time on-premises Domain Admin credentials (`Administrator@lab.dylanpierre.com`). Using a **Group Managed Service Account (gMSA)** keeps the sync service isolated from human accounts, blocks interactive logins, and lets Active Directory automatically generate and rotate a 240-byte random password every 30 days. The Domain Admin credentials are only used once to create the gMSA and are not stored by the agent.

   <img src="./assets/images/14-agent-configure-gmsa-domain-admin.png" alt="Configuring gMSA with On-Premises Domain Admin Credentials" width="550" />

2. On **Connect Active Directory**, verified `lab.dylanpierre.com` was automatically detected and listed under **Configured Domains**.

   <img src="./assets/images/15-agent-connect-ad-domain-detected.png" alt="Active Directory Domain lab.dylanpierre.com Automatically Detected" width="550" />

3. Reviewed the configuration summary (`lab.dylanpierre.com\provAgentgMSA` + `entra-sync-admin@lab.dylanpierre.com`) and clicked **Confirm** to register the agent.

   <img src="./assets/images/16-agent-confirm-configuration-summary.png" alt="Confirming Provisioning Agent Configuration Summary" width="550" />

---

<a id="phase2-step4"></a>
### 4. Verifying Agent Health (`services.msc` & Entra Admin Center)

1. Opened **Services (`services.msc`)** on `ADDC1` and confirmed both Cloud Sync services were **Running** (`Automatic (Delayed Start)`), with **Microsoft Azure AD Connect Provisioning Agent** running specifically under the auto-created gMSA (`lab.dylanpierre.com\pGMSA_4b14652b$`):

   <img src="./assets/images/17-addc1-services-agent-running-gmsa.png" alt="Provisioning Agent Running Under gMSA in Windows Services" width="650" />

2. Returned to **Microsoft Entra admin center → Entra Connect → Cloud sync → Agents** and confirmed `WIN-7QSLVKPN8HR.lab.dylanpierre.com` registered and reported **`active`** (external public IP redacted):

   <img src="./assets/images/18-entra-cloud-sync-agent-active.png" alt="Cloud Sync Agent Showing Active Status in Microsoft Entra Admin Center" width="650" />

</details>

<details>
<summary><strong>Phase 3: OU Privilege Isolation, Cloud Sync Configuration &amp; Provisioning Validation</strong> (Click to expand)</summary>

<a id="phase3-step1"></a>
### 1. Design Considerations: AD vs. Entra ID + Intune &amp; Same Sign-On vs. SSO

Before finalizing the sync configuration, I reviewed how on-premises Active Directory fits alongside **Microsoft Entra ID** and **Microsoft Intune** in real-world environments, specifically when to use one over the other, or both:

- **Protocols & workloads:** On-premises AD still uses legacy protocols (**Kerberos, NTLM, LDAP**) that Windows Servers, SMB file shares, and print servers rely on. Entra ID does not replace those; instead, it uses modern web authentication protocols (**OAuth 2.0, OIDC, SAML**) for cloud and SaaS applications.
- **Outage resilience:** Environments like hospitals or factories need local on-premises infrastructure so workstation logins and local services keep working even if the internet or cloud goes down.
- **Existing infrastructure:** Established organizations often have years of AD objects, permissions, and GPOs already in place, making cloud adoption a phased hybrid migration rather than an overnight cutover, which this lab models on a smaller scale.
- **Same Sign-On vs. Single Sign-On (SSO):** Syncing AD users to Entra ID with Password Hash Sync establishes a hybrid identity with **Same Sign-On**, where employees use the same username and password across local workstations and cloud apps like Word and Teams, while still signing into cloud apps separately. True **Single Sign-On (SSO)** (where signing into an office workstation automatically signs the user into cloud apps) comes when the device itself is **Microsoft Entra Hybrid Joined** or **Microsoft Entra Joined**.

---

<a id="phase3-step2"></a>
### 2. Restructuring AD OUs to Isolate On-Prem Admins (`Lab/Admin`)

Following **Microsoft's Enterprise Access Model**, I wanted to keep on-premises administration strictly separated from cloud administration by syncing only standard users and department groups while keeping on-prem admin identities (`dylan-adm`) and admin groups (`Workstation Admins`) out of Entra ID.

1. Opened **Active Directory Users and Computers (ADUC)** on `ADDC1`, created a new **`Admin`** OU under `Lab`, and added nested **`Users`** and **`Groups`** OUs underneath it (`Lab/Admin/Users` and `Lab/Admin/Groups`).
2. Moved **`dylan-adm`** into `Lab/Admin/Users` and **`Workstation Admins`** into `Lab/Admin/Groups`, leaving `WIN11-CLIENT-1` under `Lab/Workstations`.

   <img src="./assets/images/20-aduc-lab-admin-nested-ous.png" alt="New Lab Admin OU with Nested Users and Groups OUs in ADUC" width="600" />

3. Checked for GPO impact before and after moving the objects. Normally, moving AD objects between OUs needs careful review because GPO inheritance or scripts can change; in this setup, nothing breaks because `Workstations - Local Administrators` is a **computer-scoped** GPO linked to `Lab/Workstations` that references `ADLAB\Workstation Admins` by group/SID (not OU path), and no user-scoped GPOs are linked to `Lab/Users`.

---

<a id="phase3-step3"></a>
### 3. Creating &amp; Scoping the Cloud Sync Configuration

1. In **Microsoft Entra admin center → Entra Connect → Cloud sync → Configurations**, clicked **+ New configuration → AD to Microsoft Entra ID sync**.

   <img src="./assets/images/19-entra-cloud-sync-new-config.png" alt="Creating a New AD to Microsoft Entra ID Cloud Sync Configuration" width="650" />

2. Under **Scoping filters**, selected **Sync selected organizational units** (instead of *All users and groups*) and added strictly the standard user and department group OUs:
   - `OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com`
   - `OU=Groups,OU=Lab,DC=lab,DC=dylanpierre,DC=com`

   This keeps `Lab/Admin` (on-prem admin accounts and groups) and `Lab/Workstations` (since Device sync is left disabled for now) completely excluded from sync. Default attribute mappings were kept intact so `Department`, `Title`, `UPN`, and `GG-*` group memberships flow directly from AD.

   <img src="./assets/images/21-entra-cloud-sync-scoping-filters.png" alt="Configuring Cloud Sync OU Scoping Filters for Lab Users and Lab Groups" width="650" />

---

<a id="phase3-step4"></a>
### 4. Validating with Provision on Demand &amp; Enabling Sync

Before enabling full synchronization, I tested the scoping and provisioning pipeline against a single in-scope standard user:

1. On `ADDC1`, queried the exact Distinguished Name for `maurelius` in PowerShell:

   ```powershell
   Get-ADUser -Identity maurelius | Select-Object DistinguishedName
   ```

   Output: `CN=Marcus Aurelius,OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com`

   <img src="./assets/images/22-ps-get-aduser-maurelius-dn.png" alt="Querying DistinguishedName for maurelius via PowerShell on ADDC1" width="650" />

2. Ran **Provision on demand** in Entra Cloud Sync against `CN=Marcus Aurelius,OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com` and verified all three provisioning steps succeeded (**1. Import user**, **2. Determine if user is in scope**, **3. Perform action**):

   <img src="./assets/images/23-entra-provision-on-demand-maurelius-success.png" alt="Provision on Demand Succeeding for Marcus Aurelius in Entra Cloud Sync" width="650" />

3. Reviewed the final configuration summary (**Domain:** `lab.dylanpierre.com`, **Password hash sync:** `Enabled`, **Device sync:** `Disabled`, **Prevent accidental deletion:** `Enabled` at threshold `500`, scoped strictly to `Lab/Users` and `Lab/Groups`) and clicked **Enable configuration**:

   <img src="./assets/images/24-entra-cloud-sync-review-enable-config.png" alt="Review and Enable Cloud Sync Configuration Summary" width="480" />

---

<a id="phase3-step5"></a>
### 5. Verifying Synced Users &amp; Department Groups in Entra ID

After enabling Cloud Sync and waiting for the initial sync cycle to finish, I confirmed both user and group objects landed cleanly in Entra ID with on-prem admin accounts excluded:

1. Opened **Microsoft Entra admin center → Users → All users** (`8 users found`):
   - All 6 standard on-prem accounts from `Lab/Users` (`dpierre`, `gorwell`, `jausten`, `maurelius`, `mshelley`, `nmachiavelli`) synced with their `@lab.dylanpierre.com` UPNs and **`On-premises sync enabled: Yes`**.
   - The 2 cloud-only accounts (`pierredhomelab` and `entra-sync-admin`) remained **`On-premises sync enabled: No`**.
   - On-prem privileged and built-in accounts (`dylan-adm`, `Administrator`, `krbtgt`, `gMSA`) were absent, confirming the `Lab/Admin` exclusion worked as intended.

   <img src="./assets/images/25-entra-synced-users-verified.png" alt="Synced On-Premises Users Showing On-Premises Sync Enabled in Microsoft Entra ID" width="650" />

2. Opened **Groups → All groups** (`5 groups found`) and confirmed all 5 department security groups from `Lab/Groups` (`GG-Engineering`, `GG-Finance`, `GG-HR`, `GG-IT`, `GG-Operations`) synced cleanly, while `Workstation Admins` (isolated under `Lab/Admin/Groups`) remained strictly on-premises:

   <img src="./assets/images/26-entra-synced-groups-verified.png" alt="Synced Department Security Groups in Microsoft Entra ID" width="650" />

</details>

<details>
<summary><strong>Phase 4: Microsoft Entra Hybrid Join (<code>WIN11-CLIENT-1</code> &amp; Device Sync)</strong> (Click to expand)</summary>

<a id="phase4-step1"></a>
### 1. Checking &amp; Creating the Forest Service Connection Point (SCP) on `ADDC1`

Domain-joined Windows workstations use an Active Directory **Service Connection Point (SCP)** object in the Configuration partition (`CN=62a0ff2e-97b9-4513-943f-0d221bd30080`) to discover which Microsoft Entra tenant owns the forest. Because this lab uses Entra Cloud Sync rather than the older Entra Connect Sync wizard, the SCP had to be created manually using Microsoft's `ConfigureSCP.ps1` script:

1. Checked whether an SCP already existed in `lab.dylanpierre.com` via PowerShell on `ADDC1`. `$scp.Keywords` returned blank, confirming no SCP was configured yet:

   ```powershell
   $scp = New-Object System.DirectoryServices.DirectoryEntry
   $scp.Path = "LDAP://CN=62a0ff2e-97b9-4513-943f-0d221bd30080,CN=Device Registration Configuration,CN=Services,CN=Configuration,DC=lab,DC=dylanpierre,DC=com"
   $scp.Keywords
   ```

   <img src="./assets/images/27-ps-verify-scp-empty.png" alt="Verifying No Existing Service Connection Point in Active Directory" width="650" />

2. Saved Microsoft's official `ConfigureSCP.ps1` script into `C:\Scripts\SCP\` directly from the clipboard via PowerShell (`Get-Clipboard | Set-Content -Path "ConfigureSCP.ps1" -Encoding UTF8`) and verified its contents with `cat`:

   <img src="./assets/images/28-ps-save-verify-configurescp-script.png" alt="Saving and Verifying ConfigureSCP.ps1 on ADDC1" width="650" />

3. Ran `ConfigureSCP.ps1` as an Enterprise Admin, passing my tenant's initial `*.onmicrosoft.com` domain (`pierredhomelabgmail.onmicrosoft.com`, which Microsoft recommends for non-federated / PHS managed tenants so tenant discovery has no external DNS dependency) and my Entra Tenant ID (`9f88d34a-4b38-4d49-a399-fb0af4da0c9b`). Re-running `$scp.Keywords` confirmed both SCP keywords were written to AD:

   <img src="./assets/images/29-ps-verify-scp-configured.png" alt="Confirming azureADId and azureADName Keywords on Active Directory SCP" width="650" />

---

<a id="phase4-step2"></a>
### 2. Enabling Device Sync &amp; Scoping `Lab/Workstations`

1. Opened **Microsoft Entra admin center → Entra Connect → Cloud sync → `lab.dylanpierre.com` → Properties → Basics → Edit**.
2. Checked **Enable device sync** (alongside **Enable password hash sync**) and tightened the **Accidental deletion threshold** from the default `500` down to **`5`** so the guardrail is actually meaningful for a small homelab, then clicked **Apply**:

   <img src="./assets/images/30-entra-cloud-sync-enable-device-sync-basics.png" alt="Enabling Device Sync and Lowering Accidental Deletion Threshold to 5 in Cloud Sync Basics" width="420" />

3. Queried `WIN11-CLIENT-1`'s Distinguished Name on `ADDC1` to test device provisioning:

   ```powershell
   Get-ADComputer -Identity "WIN11-CLIENT-1" | Select-Object DistinguishedName
   ```

   Output: `CN=WIN11-CLIENT-1,OU=Workstations,OU=Lab,DC=lab,DC=dylanpierre,DC=com`

   <img src="./assets/images/31-ps-get-adcomputer-win11-client-1-dn.png" alt="Querying DistinguishedName for WIN11-CLIENT-1 via PowerShell" width="650" />

4. Initial provisioning failed because `Lab/Workstations` had intentionally been kept out of scope during Phase 3. Added `OU=Workstations,OU=Lab,DC=lab,DC=dylanpierre,DC=com` under **Scoping filters** and saved, keeping `Lab/Admin/{Users,Groups}` excluded.

---

<a id="phase4-step3"></a>
### 3. Troubleshooting `JoinNotFound` (`userCertificate`) &amp; Verifying Hybrid Join

1. Re-running **Provision on demand → Device** for `CN=WIN11-CLIENT-1,OU=Workstations,OU=Lab,DC=lab,DC=dylanpierre,DC=com` passed **Import computer** and **Determine if computer is in scope**, but skipped **Evaluate action to be performed** with **`SkipReason: JoinNotFound`** ([Issue 3](#issue-3)):

   <img src="./assets/images/32-entra-device-provision-joinnotfound-skipped.png" alt="Provision on Demand Skipping WIN11-CLIENT-1 with JoinNotFound" width="650" />

2. Because `WIN11-CLIENT-1` is an on-demand VMware Workstation VM, it had not booted since the SCP was created, so Windows had not yet run `Automatic-Device-Join` to write its self-signed `userCertificate` attribute onto the AD computer object. After booting `WIN11-CLIENT-1` so it read the SCP and stamped `userCertificate` in AD, re-running **Provision on demand → Device** succeeded and synced all device attributes (`accountEnabled: True`, `deviceOSType: Windows`, `deviceTrustType: ServerAd`, `displayName: Win11-Client-1`, `onPremiseSecurityIdentifier`, `SourceAnchor`, and `userCertificate: '[Redacted]'`):

   <img src="./assets/images/33-entra-device-provision-success-attributes.png" alt="Device Provision on Demand Succeeding with Mapped Attributes Including userCertificate" width="650" />

3. Signed out and back into `WIN11-CLIENT-1` so Windows completed the final registration handshake, then opened **Microsoft Entra admin center → Devices → All devices** and confirmed **`Win11-Client-1`** appeared as **`Enabled: Yes`**, **`OS: Windows`** (`10.0.26300.10253`), **`Join type: Microsoft Entra hybrid joined`**, and fully registered (**`1/1/2027, 8:15 PM`**):

   <img src="./assets/images/34-entra-devices-win11-hybrid-joined.png" alt="Win11-Client-1 Fully Registered as Microsoft Entra Hybrid Joined in Entra Admin Center" width="650" />

4. Verified single sign-on from `WIN11-CLIENT-1`: while signed into the workstation as `dpierre`, opened Microsoft Edge and navigated to `myaccount.microsoft.com`. Edge automatically signed into Microsoft as **`dpierre@lab.dylanpierre.com`** without prompting for credentials (redirecting straight to the tenant's Microsoft Authenticator setup), confirming Hybrid Join SSO worked as intended:

   <img src="./assets/images/35-win11-edge-sso-dpierre-authenticated.png" alt="Automatic Microsoft SSO Sign-In as dpierre on Hybrid Joined WIN11-CLIENT-1" width="550" />

</details>

---

## Troubleshooting Log

<a id="issue-1"></a>
<details>
<summary><strong>Issue 1:</strong> IE Enhanced Security Configuration Blocked Embedded Sign-In (<code>login.live.com</code>) (<em>Phase 2</em>)</summary>

← [Phase 2, Step 2](#phase2-step2)

- **Symptom:** Launching the Entra Provisioning Agent sign-in dialog on Windows Server 2025 triggered an Internet Explorer warning stating `https://login.live.com` was blocked by **Internet Explorer Enhanced Security Configuration**.
- **Cause:** Windows Server enables IE Enhanced Security Configuration by default for administrators, which restricts embedded webview sign-in prompts used by legacy/installer wizards.
- **Fix:** Trusted the Microsoft authentication endpoint (or added it to Trusted Sites during agent setup) so the wizard's sign-in dialog could load cleanly.

</details>

<a id="issue-2"></a>
<details>
<summary><strong>Issue 2:</strong> Agent Registration Failed with <code>AADSTS50020</code> Using Personal Microsoft Account (<em>Phase 2</em>)</summary>

← [Phase 2, Step 2](#phase2-step2)

- **Symptom:** Signing into the Provisioning Agent wizard with the tenant owner's personal Gmail-backed Microsoft Account (`pierredhomelab@gmail.com`) failed with:
  ```text
  AADSTS50020: User account 'pierredhomelab@gmail.com' from identity provider 'live.com'
  does not exist in tenant '' and cannot access the application
  'cb1056e2-e479-49de-ae31-7812af012ed8'(Microsoft Azure Active Directory Connect) in that tenant.
  ```
- **Cause:** `pierredhomelab@gmail.com` is an external personal Microsoft Account (`live.com`) rather than a native cloud account inside the tenant. The Microsoft Entra Connect / Cloud Sync registration app requires a native cloud-only account in the target tenant.
- **Fix:** Created a dedicated cloud-only account (`entra-sync-admin@lab.dylanpierre.com`), assigned the least-privilege **Hybrid Identity Administrator** role, and registered the agent cleanly with that account.

</details>

<a id="issue-3"></a>
<details>
<summary><strong>Issue 3:</strong> Device Provision on Demand Skipped with <code>JoinNotFound</code> (<code>WIN11-CLIENT-1</code>) (<em>Phase 4</em>)</summary>

← [Phase 4, Step 3](#phase4-step3)

- **Symptom:** After enabling **Device sync** and adding `OU=Workstations,OU=Lab,DC=lab,DC=dylanpierre,DC=com` to scoping filters, running **Provision on demand → Device** for `WIN11-CLIENT-1` passed **Import computer** and **Determine if computer is in scope**, then skipped Step 3 with:
  ```text
  No action required. Device '9ff6a22b-d0b4-45b6-8033-592bbfe4e631' is not a newly discovered entry
  to be provisioned in the target application, nor one with an update that should flow to a target
  entry with which it was previously matched.
  SkipReason: JoinNotFound
  ```
- **Cause:** Cloud Sync device provisioning requires the computer object in Active Directory to have its **`userCertificate`** attribute populated before creating the hybrid-joined device in Entra ID. Because `WIN11-CLIENT-1` is an on-demand VMware Workstation VM that had not been powered on after `ConfigureSCP.ps1` created the forest SCP, Windows had never executed its `Automatic-Device-Join` task to discover the SCP and write `userCertificate` back to `ADDC1`.
- **Fix:** Booted `WIN11-CLIENT-1` so Windows read the new SCP from `ADDC1` and stamped `userCertificate` onto its AD computer object, then re-ran **Provision on demand → Device**. Cloud Sync immediately provisioned `Win11-Client-1` with `deviceTrustType: ServerAd` and `userCertificate` populated, and the device appeared under **Entra ID → Devices → All devices** as **Microsoft Entra hybrid joined**.

</details>
