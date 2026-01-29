# Deployment Guide for AD Groups Management Automation

## Overview

This guide covers the complete deployment process for the AD Groups Management Automation tool, from prerequisites to production rollout.

---

## Prerequisites

### 1. System Requirements

**Engineer Workstations:**
- Windows 10/11 or Windows Server 2016+
- PowerShell 7.0 or later
- Network connectivity to all AD domains
- Network connectivity to Azure AD
- Internet access for Jira API

### 2. PowerShell Modules

Install required modules on each engineer workstation:

```powershell
# Check PowerShell version (must be 7.0+)
$PSVersionTable.PSVersion

# Install Active Directory module (RSAT)
# On Windows 10/11:
Add-WindowsCapability -Online -Name Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0

# On Windows Server:
Install-WindowsFeature -Name RSAT-AD-PowerShell

# Install Microsoft Graph module
Install-Module Microsoft.Graph -Scope CurrentUser -Force

# Verify installations
Get-Module -ListAvailable -Name ActiveDirectory
Get-Module -ListAvailable -Name Microsoft.Graph
```

### 3. Permissions Required

**Active Directory:**
- Engineers need permissions to create/modify/delete groups in target OUs
- Review with AD administrators which OUs the tool should target
- Consider delegating permissions to a specific OU structure

**Azure AD:**
- Engineers need `Group.ReadWrite.All` and `Directory.ReadWrite.All` permissions
- Configure via Azure AD roles or application permissions

**Jira:**
- Shared service account API token with read/write access to IADM project
- Access to custom fields API

---

## Installation Steps

### Step 1: Clone Repository

```powershell
# Clone to standard location
git clone <repository-url> C:\ADGroupManager
cd C:\ADGroupManager
```

### Step 2: Configure Domains

Edit `config/domains.yaml`:

```yaml
on_prem_domains:
  - id: domain1
    name: "Production Domain"
    fqdn: "prod.yourcompany.com"  # UPDATE THIS
    type: "ActiveDirectory"
    port: 389
    use_ssl: true
  # ... repeat for all 4 domains

azure:
  - id: azure
    name: "Azure AD"
    tenant_id: "abcd1234-efgh-5678-ijkl-9012mnop3456"  # UPDATE THIS
    type: "AzureAD"
```

### Step 3: Configure Naming Rules

Edit `config/naming-rules.yaml` to match your organization's naming convention:

```yaml
naming_convention:
  on_prem:
    prefix:
      default: "APP"  # Update as needed
    suffix:
      security_group: "SEC"  # Update as needed
      distribution_list: "DL"
```

### Step 4: Configure Jira Connection

Edit `config/settings.yaml`:

```yaml
jira:
  base_url: "https://yourcompany.atlassian.net"  # UPDATE THIS
  api_token_env: "JIRA_API_TOKEN"
  jql_query: 'project = IADM AND status = "Approved" AND labels = "ad-automation" AND "Automation Status" != "Processed"'  # UPDATE PROJECT KEY
```

### Step 5: Configure Jira Custom Fields

Follow `docs/JIRA_CONFIGURATION.md` to create all required custom fields.

After creating fields, update `modules/JiraClient.psm1` with actual Field IDs:

```powershell
# In Get-TicketDetails function, replace customfield_10XXX with actual IDs
Action = $Ticket.fields.customfield_10001  # Replace with your Field ID
Domain = $Ticket.fields.customfield_10002  # Replace with your Field ID
# ... etc
```

### Step 6: Set Up Jira API Token

```powershell
# Set environment variable (per session)
$env:JIRA_API_TOKEN = "your-api-token-here"

# OR set permanently (per user)
[Environment]::SetEnvironmentVariable("JIRA_API_TOKEN", "your-api-token-here", "User")

# OR set system-wide (requires admin)
[Environment]::SetEnvironmentVariable("JIRA_API_TOKEN", "your-api-token-here", "Machine")
```

---

## Testing Phase

### Test 1: Validate Configuration

```powershell
# Test YAML loading
Get-Content .\config\domains.yaml
Get-Content .\config\naming-rules.yaml
Get-Content .\config\settings.yaml
```

### Test 2: Test Jira Connection

```powershell
# Import JiraClient module
Import-Module .\modules\JiraClient.psm1 -Force

# Test connection
$connection = Connect-JiraAPI -BaseUrl "https://yourcompany.atlassian.net" `
    -ApiToken $env:JIRA_API_TOKEN `
    -Email "service-account@yourcompany.com"

Write-Host "Connected as: $($connection.User)"
```

### Test 3: Create Test Ticket in Jira

1. Create a test ticket in IADM project
2. Fill in all required fields
3. Set status to "Approved"
4. Add label: "ad-automation"
5. Note the ticket ID (e.g., IADM-TEST1)

### Test 4: Dry Run Test

```powershell
# Test mode - no actual changes
.\ADGroupManager.ps1 -Mode Test -TicketId "IADM-TEST1"
```

Review output:
- ✓ Configuration loaded
- ✓ Connected to Jira
- ✓ Ticket parsed correctly
- ✓ Naming validation passed
- ✓ Would execute operation (dry run)

### Test 5: Create Test Group (Non-Production)

```powershell
# Create test ticket targeting test domain
# Run in Manual mode
.\ADGroupManager.ps1 -Mode Manual -TicketId "IADM-TEST2"

# Verify group created in AD
Get-ADGroup -Filter "Name -like '*Test*'" -Server test.yourcompany.com
```

### Test 6: Batch Operation Test

Create test ticket with batch data (CSV):
```csv
GroupName,Description,Owner,AltOwner,AppCode,GroupType,GroupScope,AzureGroupType
BatchTest1,Batch test 1,john.doe,,TEST,Security,Global,
BatchTest2,Batch test 2,john.doe,,TEST,Security,Global,
```

Run:
```powershell
.\ADGroupManager.ps1 -Mode Manual -TicketId "IADM-BATCH1"
```

### Test 7: Audit Log Verification

```powershell
# Check audit logs created
Get-ChildItem .\logs\

# View recent logs
Get-Content .\logs\audit_2026-01.log | Select-Object -Last 10
```

---

## Production Rollout

### Phase 1: Pilot (Week 1)

- **Scope:** Single domain (test/dev), 2-3 engineers
- **Goal:** Validate workflow, identify issues
- **Success Criteria:** 10+ successful operations, no critical issues

### Phase 2: Expanded Pilot (Week 2-3)

- **Scope:** All non-production domains, 5-6 engineers
- **Goal:** Test all operation types (Create/Modify/Delete)
- **Success Criteria:** 50+ operations, documented procedures

### Phase 3: Production Launch (Week 4+)

- **Scope:** All domains including production
- **Goal:** Full operational use
- **Success Criteria:** Team trained, SOP documented

---

## Standard Operating Procedure (SOP)

### Daily Usage

**Morning Routine:**
```powershell
cd C:\ADGroupManager
.\ADGroupManager.ps1 -Mode Auto
```

**On-Demand Processing:**
```powershell
.\ADGroupManager.ps1 -Mode Manual -TicketId "IADM-XXX"
```

### Troubleshooting Common Issues

**Issue: Jira API Token Not Found**
```powershell
# Verify environment variable
$env:JIRA_API_TOKEN

# Re-set if missing
$env:JIRA_API_TOKEN = "your-token"
```

**Issue: AD Connection Failed**
- Verify domain FQDN in config/domains.yaml
- Check network connectivity: `Test-Connection prod.yourcompany.com`
- Verify credentials: `whoami`

**Issue: Azure AD Authentication Failed**
```powershell
# Disconnect and reconnect
Disconnect-MgGraph
Connect-MgGraph -TenantId "yourremember-tenant-id"
```

**Issue: Group Already Exists**
- Update ticket or close as duplicate
- Use Modify action instead of Create

---

## Monitoring & Maintenance

### Weekly Tasks

1. **Review Audit Logs:**
```powershell
# Check for failed operations
Get-Content .\logs\audit_*.log | Select-String "FAILED"
```

2. **Check Jira Failed Tickets:**
```
JQL: project = IADM AND "Automation Status" = "Failed"
```

3. **Verify Module Updates:**
```powershell
# Check for PowerShell module updates
Update-Module Microsoft.Graph -Force
```

### Monthly Tasks

1. **Audit Log Cleanup** (automated via retention policy)
2. **Review Naming Convention** - Update if needed
3. **Update Documentation** - Reflect any process changes

---

## Security Best Practices

1. **Credential Management:**
   - Never store AD credentials in scripts
   - Use environment variables for API tokens
   - Rotate Jira API token quarterly

2. **Access Control:**
   - Limit tool access to authorized engineers
   - Use AD group for authorization checks

3. **Audit Trail:**
   - Review audit logs monthly
   - Export logs for compliance reporting
   - Retain logs for 1 year minimum

---

## Rollback Procedure

If critical issues arise:

1. **Immediate:** Stop using the tool, revert to manual process
2. **Investigation:** Review audit logs, identify root cause
3. **Fix:** Update code/configuration as needed
4. **Retest:** Validate in test environment
5. **Resume:** Gradual rollout from test to production

---

## Support Contacts

- **Tool Owner:** IAM Team
- **AD Support:** Active Directory Administrators
- **Azure Support:** Cloud Infrastructure Team
- **Jira Support:** Jira Administrators

---

## Appendix: Quick Reference Commands

```powershell
# Auto mode - process all approved tickets
.\ADGroupManager.ps1 -Mode Auto

# Manual mode - specific ticket
.\ADGroupManager.ps1 -Mode Manual -TicketId "IADM-123"

# Test mode - dry run
.\ADGroupManager.ps1 -Mode Test -TicketId "IADM-123"

# View audit logs
Get-Content .\logs\audit_$(Get-Date -Format 'yyyy-MM').log

# Check for failures
Get-Content .\logs\audit_*.log | Select-String "FAILED"

# Update modules
Import-Module .\modules\*.psm1 -Force
```
