<#
.SYNOPSIS
    Bulk-provisions Active Directory user accounts from a CSV file for lab.dylanpierre.com.

.DESCRIPTION
    Reads a sanitized CSV file of onboarding users, validates required fields, creates
    enabled AD accounts in Lab/Users (or a per-row TargetOU), sets standard identity and
    department attributes, enforces a password change at next logon, assigns security
    groups, and writes a timestamped CSV audit log of all actions and outcomes.

    Designed for Windows Server 2025 (Windows PowerShell 5.1+) on ADDC1.
    Supports -DryRun to preview all changes before modifying Active Directory.

.PARAMETER CsvPath
    Path to the input CSV file. Defaults to 'users.csv' in the script directory.

.PARAMETER DefaultOU
    Default target Organizational Unit Distinguished Name for new users when the CSV
    TargetOU column is blank. Defaults to 'OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com'.

.PARAMETER GroupsOU
    Organizational Unit Distinguished Name used when creating missing security groups
    with -CreateMissingGroups. Defaults to 'OU=Groups,OU=Lab,DC=lab,DC=dylanpierre,DC=com'.

.PARAMETER DomainName
    AD DNS domain suffix for UserPrincipalName and EmailAddress. Defaults to the current
    AD domain DNSRoot (e.g., 'lab.dylanpierre.com').

.PARAMETER DefaultPassword
    Temporary initial password (SecureString) applied to newly created accounts.
    If omitted during a live run, the script prompts securely via Read-Host.
    All created accounts are required to change this password at next logon.

.PARAMETER CreateMissingGroups
    If specified, creates any security groups referenced in the CSV that do not yet exist
    as Global Security groups under -GroupsOU before assigning membership.

.PARAMETER DryRun
    If specified, previews all user and group provisioning actions without modifying
    Active Directory or prompting for a password.

.PARAMETER LogPath
    Output path for the structured CSV run log. Defaults to
    '<script_dir>\logs\New-LabUsers_<yyyyMMdd-HHmmss>.csv'.

.EXAMPLE
    .\New-LabUsers.ps1 -DryRun
    Previews provisioning against users.csv without making any changes in Active Directory.

.EXAMPLE
    .\New-LabUsers.ps1 -CreateMissingGroups
    Prompts for a temporary onboarding password, creates missing department groups in
    Lab/Groups, provisions users in Lab/Users, and writes a CSV log under .\logs\.

.EXAMPLE
    .\New-LabUsers.ps1 -CsvPath .\users.csv -DefaultOU "OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com"
    Runs provisioning using an explicit CSV path and target OU.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$CsvPath = (Join-Path -Path $PSScriptRoot -ChildPath 'users.csv'),

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$DefaultOU = 'OU=Users,OU=Lab,DC=lab,DC=dylanpierre,DC=com',

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$GroupsOU = 'OU=Groups,OU=Lab,DC=lab,DC=dylanpierre,DC=com',

    [Parameter()]
    [string]$DomainName,

    [Parameter()]
    [SecureString]$DefaultPassword,

    [Parameter()]
    [switch]$CreateMissingGroups,

    [Parameter()]
    [switch]$DryRun,

    [Parameter()]
    [string]$LogPath = (Join-Path -Path $PSScriptRoot -ChildPath ("logs\New-LabUsers_{0}.csv" -f (Get-Date -Format 'yyyyMMdd-HHmmss')))
)

#Requires -Version 5.1
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

#region Helper Functions

function Write-StatusLine {
    param (
        [Parameter(Mandatory)]
        [ValidateSet('INFO', 'OK', 'SKIP', 'WARN', 'ERROR', 'DRYRUN')]
        [string]$Level,

        [Parameter(Mandatory)]
        [string]$Message
    )

    $colorMap = @{
        INFO   = 'Cyan'
        OK     = 'Green'
        SKIP   = 'DarkYellow'
        WARN   = 'Yellow'
        ERROR  = 'Red'
        DRYRUN = 'Magenta'
    }

    $timestamp = Get-Date -Format 'HH:mm:ss'
    Write-Host ("[{0}] [{1,-6}] {2}" -f $timestamp, $Level, $Message) -ForegroundColor $colorMap[$Level]
}

function New-LogEntry {
    param (
        [string]$SamAccountName,
        [string]$UserPrincipalName,
        [string]$TargetOU,
        [string]$Department,
        [string]$GroupsAssigned,
        [string]$Action,
        [string]$Status,
        [string]$Message
    )

    [PSCustomObject]@{
        Timestamp         = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
        SamAccountName    = $SamAccountName
        UserPrincipalName = $UserPrincipalName
        TargetOU          = $TargetOU
        Department        = $Department
        GroupsAssigned    = $GroupsAssigned
        Action            = $Action
        Status            = $Status
        Message           = $Message
    }
}

function Resolve-SamAccountName {
    param (
        [string]$ProvidedSam,
        [string]$FirstName,
        [string]$LastName
    )

    $candidate = if (-not [string]::IsNullOrWhiteSpace($ProvidedSam)) {
        $ProvidedSam.Trim()
    }
    else {
        "{0}{1}" -f $FirstName.Trim().Substring(0, 1), $LastName.Trim()
    }

    # Keep only standard AD logon characters and enforce 20-char sAMAccountName limit
    $sanitized = ($candidate -replace '[^a-zA-Z0-9._-]', '').ToLower()
    if ($sanitized.Length -gt 20) {
        $sanitized = $sanitized.Substring(0, 20)
    }

    return $sanitized
}

#endregion

#region Pre-Flight Checks

Write-StatusLine -Level INFO -Message "Starting AD user onboarding script."
if ($DryRun) {
    Write-StatusLine -Level DRYRUN -Message "DRY RUN mode enabled — no changes will be made to Active Directory."
}

try {
    Import-Module ActiveDirectory -ErrorAction Stop
}
catch {
    Write-StatusLine -Level ERROR -Message "ActiveDirectory module is unavailable. Run this on ADDC1 or a machine with RSAT AD DS tools installed."
    throw
}

if (-not (Test-Path -Path $CsvPath -PathType Leaf)) {
    Write-StatusLine -Level ERROR -Message "CSV file not found at '$CsvPath'."
    throw "CSV file not found: $CsvPath"
}

try {
    $adDomain = Get-ADDomain -ErrorAction Stop
    if ([string]::IsNullOrWhiteSpace($DomainName)) {
        $DomainName = $adDomain.DNSRoot
    }
    Write-StatusLine -Level INFO -Message "Connected to AD domain '$DomainName' (PDC: $($adDomain.PDCEmulator))."
}
catch {
    Write-StatusLine -Level ERROR -Message "Failed to query Active Directory domain: $($_.Exception.Message)"
    throw
}

# Verify default OU exists before processing
try {
    $null = Get-ADOrganizationalUnit -Identity $DefaultOU -ErrorAction Stop
}
catch {
    Write-StatusLine -Level ERROR -Message "Default OU '$DefaultOU' does not exist or cannot be accessed."
    throw
}

# Verify GroupsOU if -CreateMissingGroups was requested
if ($CreateMissingGroups) {
    try {
        $null = Get-ADOrganizationalUnit -Identity $GroupsOU -ErrorAction Stop
    }
    catch {
        Write-StatusLine -Level ERROR -Message "Groups OU '$GroupsOU' does not exist. Create it or pass a valid -GroupsOU."
        throw
    }
}

# Load and validate CSV structure
$rows = @(Import-Csv -Path $CsvPath)
if ($rows.Count -eq 0) {
    Write-StatusLine -Level WARN -Message "CSV '$CsvPath' contains no rows. Nothing to process."
    return
}

$requiredColumns = @('FirstName', 'LastName', 'Department')
$csvColumns = $rows[0].PSObject.Properties.Name
$missingColumns = @($requiredColumns | Where-Object { $_ -notin $csvColumns })
if ($missingColumns.Count -gt 0) {
    $missingList = $missingColumns -join ', '
    Write-StatusLine -Level ERROR -Message "CSV is missing required column(s): $missingList"
    throw "Missing required CSV column(s): $missingList"
}

# Prompt securely for a temporary initial password on live runs (no hardcoded credentials)
if (-not $DryRun -and $null -eq $DefaultPassword) {
    $DefaultPassword = Read-Host -Prompt 'Enter temporary initial password for new users (must meet domain complexity)' -AsSecureString
    if ($null -eq $DefaultPassword -or $DefaultPassword.Length -eq 0) {
        Write-StatusLine -Level ERROR -Message "Temporary password cannot be empty."
        throw "Empty password provided."
    }
}

# Ensure log directory exists
$logDir = Split-Path -Path $LogPath -Parent
if (-not [string]::IsNullOrWhiteSpace($logDir) -and -not (Test-Path -Path $logDir)) {
    New-Item -Path $logDir -ItemType Directory -Force | Out-Null
}

#endregion

#region Provision Users

$results = New-Object System.Collections.Generic.List[object]
$rowNumber = 0

foreach ($row in $rows) {
    $rowNumber++
    $firstName  = if ($row.PSObject.Properties['FirstName'])      { [string]$row.FirstName }      else { '' }
    $lastName   = if ($row.PSObject.Properties['LastName'])       { [string]$row.LastName }       else { '' }
    $rawSam     = if ($row.PSObject.Properties['SamAccountName']) { [string]$row.SamAccountName } else { '' }
    $department = if ($row.PSObject.Properties['Department'])     { [string]$row.Department }     else { '' }
    $title      = if ($row.PSObject.Properties['Title'])          { [string]$row.Title }          else { '' }
    $rawGroups  = if ($row.PSObject.Properties['Groups'])         { [string]$row.Groups }         else { '' }
    $rawOU      = if ($row.PSObject.Properties['TargetOU'])       { [string]$row.TargetOU }       else { '' }

    $firstName  = $firstName.Trim()
    $lastName   = $lastName.Trim()
    $department = $department.Trim()
    $title      = $title.Trim()
    $targetOU   = if ([string]::IsNullOrWhiteSpace($rawOU)) { $DefaultOU } else { $rawOU.Trim() }

    if ([string]::IsNullOrWhiteSpace($firstName) -or [string]::IsNullOrWhiteSpace($lastName)) {
        $msg = "Row ${rowNumber}: Missing FirstName or LastName."
        Write-StatusLine -Level ERROR -Message $msg
        $results.Add((New-LogEntry -SamAccountName $rawSam -UserPrincipalName '' -TargetOU $targetOU -Department $department -GroupsAssigned '' -Action 'Validate' -Status 'Failed' -Message $msg))
        continue
    }

    $sam         = Resolve-SamAccountName -ProvidedSam $rawSam -FirstName $firstName -LastName $lastName
    $displayName = "$firstName $lastName"
    $upn         = "$sam@$DomainName"
    $groupList   = @($rawGroups -split ';' | ForEach-Object { $_.Trim() } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

    try {
        # Validate per-row TargetOU if different from DefaultOU
        if ($targetOU -ne $DefaultOU) {
            try {
                $null = Get-ADOrganizationalUnit -Identity $targetOU -ErrorAction Stop
            }
            catch {
                throw "Target OU '$targetOU' not found."
            }
        }

        # Idempotency check: skip existing accounts cleanly
        $existingUser = Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue
        if ($null -ne $existingUser) {
            $msg = "User '$sam' already exists ($($existingUser.DistinguishedName)). Skipped."
            Write-StatusLine -Level SKIP -Message $msg
            $results.Add((New-LogEntry -SamAccountName $sam -UserPrincipalName $upn -TargetOU $targetOU -Department $department -GroupsAssigned '' -Action 'CreateUser' -Status 'Skipped' -Message $msg))
            continue
        }

        $userParams = @{
            Name                  = $displayName
            GivenName             = $firstName
            Surname               = $lastName
            DisplayName           = $displayName
            SamAccountName        = $sam
            UserPrincipalName     = $upn
            EmailAddress          = $upn
            Department            = $department
            Title                 = $title
            Description           = "Provisioned via New-LabUsers.ps1 ($department)"
            Path                  = $targetOU
            Enabled               = $true
            ChangePasswordAtLogon = $true
            ErrorAction           = 'Stop'
        }

        if (-not $DryRun) {
            $userParams['AccountPassword'] = $DefaultPassword
            New-ADUser @userParams

            $assignedGroups = New-Object System.Collections.Generic.List[string]
            $groupWarnings  = New-Object System.Collections.Generic.List[string]

            foreach ($groupName in $groupList) {
                $adGroup = Get-ADGroup -Filter "Name -eq '$groupName'" -ErrorAction SilentlyContinue

                if ($null -eq $adGroup) {
                    if ($CreateMissingGroups) {
                        $adGroup = New-ADGroup -Name $groupName `
                            -SamAccountName $groupName `
                            -GroupCategory Security `
                            -GroupScope Global `
                            -Path $GroupsOU `
                            -Description "Auto-created by New-LabUsers.ps1" `
                            -PassThru `
                            -ErrorAction Stop
                        Write-StatusLine -Level INFO -Message "Created missing security group '$groupName' in '$GroupsOU'."
                    }
                    else {
                        $warnMsg = "Group '$groupName' not found (re-run with -CreateMissingGroups to auto-create)"
                        Write-StatusLine -Level WARN -Message "${sam}: $warnMsg"
                        $groupWarnings.Add($warnMsg)
                        continue
                    }
                }

                Add-ADGroupMember -Identity $adGroup -Members $sam -ErrorAction Stop
                $assignedGroups.Add($groupName)
            }

            $status = if ($groupWarnings.Count -gt 0) { 'CreatedWithWarnings' } else { 'Created' }
            $msg = if ($groupWarnings.Count -gt 0) {
                "User created; warnings: $($groupWarnings -join ' | ')"
            }
            else {
                "User created in '$targetOU'; ChangePasswordAtLogon enforced."
            }

            Write-StatusLine -Level OK -Message "$sam ($displayName) -> $status | Groups: $(if ($assignedGroups.Count) { $assignedGroups -join ', ' } else { 'None' })"
            $results.Add((New-LogEntry -SamAccountName $sam -UserPrincipalName $upn -TargetOU $targetOU -Department $department -GroupsAssigned ($assignedGroups -join ';') -Action 'CreateUser' -Status $status -Message $msg))
        }
        else {
            # DryRun mode
            $msg = "Would create '$sam' ($displayName) in '$targetOU' with groups [$($groupList -join ', ')] and enforce password change at logon."
            Write-StatusLine -Level DRYRUN -Message $msg
            $results.Add((New-LogEntry -SamAccountName $sam -UserPrincipalName $upn -TargetOU $targetOU -Department $department -GroupsAssigned ($groupList -join ';') -Action 'CreateUser' -Status 'DryRun' -Message $msg))
        }
    }
    catch {
        $errMsg = $_.Exception.Message
        Write-StatusLine -Level ERROR -Message "Failed processing '$sam': $errMsg"
        $results.Add((New-LogEntry -SamAccountName $sam -UserPrincipalName $upn -TargetOU $targetOU -Department $department -GroupsAssigned '' -Action 'CreateUser' -Status 'Failed' -Message $errMsg))
    }
}

#endregion

#region Write Log & Summary

$results | Export-Csv -Path $LogPath -NoTypeInformation -Encoding UTF8

$createdCount = @($results | Where-Object { $_.Status -in @('Created', 'CreatedWithWarnings') }).Count
$warnCount    = @($results | Where-Object { $_.Status -eq 'CreatedWithWarnings' }).Count
$skippedCount = @($results | Where-Object { $_.Status -eq 'Skipped' }).Count
$failedCount  = @($results | Where-Object { $_.Status -eq 'Failed' }).Count
$dryRunCount  = @($results | Where-Object { $_.Status -eq 'DryRun' }).Count

Write-Host ''
Write-StatusLine -Level INFO -Message "=== Provisioning Summary ==="
Write-StatusLine -Level INFO -Message ("Total: {0} | Created: {1} (Warnings: {2}) | Skipped: {3} | Failed: {4} | DryRun: {5}" -f `
    $results.Count, $createdCount, $warnCount, $skippedCount, $failedCount, $dryRunCount)
Write-StatusLine -Level INFO -Message "Log saved to: $LogPath"

#endregion
