# AD Groups Management Automation

PowerShell-based automation tool for managing Active Directory and Azure AD groups via Jira tickets.

## Features

- ✅ Create, Modify, and Delete AD groups across 4 on-premises domains and Azure AD
- ✅ Automated Jira ticket processing with approval workflow
- ✅ Batch operations support (CSV/JSON)
- ✅ Naming convention validation (prefix-Name-suffix)
- ✅ Compliance-grade audit logging (1-year retention)
- ✅ Hybrid AD + Azure AD support

## Prerequisites

- PowerShell 7.0+
- Active Directory PowerShell Module
- Microsoft.Graph PowerShell Module
- Appropriate AD permissions across all target domains
- Jira API access token

## Installation

```powershell
# 1. Clone the repository
git clone <repo-url> C:\ADGroupManager
cd C:\ADGroupManager

# 2. Install required PowerShell modules
Install-Module -Name ActiveDirectory -Scope CurrentUser
Install-Module -Name Microsoft.Graph -Scope CurrentUser

# 3. Configure settings
# Edit config/domains.yaml - add your domain FQDNs and Azure tenant ID
# Edit config/naming-rules.yaml - configure prefix/suffix rules
# Edit config/settings.yaml - add Jira URL and JQL query

# 4. Set Jira API token as environment variable
$env:JIRA_API_TOKEN = "your-shared-api-token"
```

## Configuration

### config/domains.yaml
Defines the 4 on-premises AD domains and Azure AD tenant configuration.

### config/naming-rules.yaml
Defines naming convention rules for both on-prem AD and Azure AD groups.

### config/settings.yaml
General application settings including Jira connection and logging configuration.

## Usage

### Automatic Processing (All Approved Tickets)
```powershell
.\ADGroupManager.ps1 -Mode Auto
```
Prompts for AD credentials, then processes all approved tickets from Jira.

### Manual Single Ticket
```powershell
.\ADGroupManager.ps1 -Mode Manual -TicketId "IADM-123"
```
Process a specific Jira ticket.

### Test/Dry Run
```powershell
.\ADGroupManager.ps1 -Mode Test -TicketId "IADM-123"
```
Validates ticket data and simulates operations without making actual changes.

## Jira Ticket Fields

Required custom fields in your Jira project:
- Action Required (Create/Modify/Delete)
- Domain Selection (domain1-4 or azure)
- Group Owner
- Group Description
- Group Name (Base)

See documentation for complete field list and batch operation formats.

## Batch Operations

Create multiple groups from a single ticket using CSV or JSON format:

**CSV Example:**
```csv
GroupName,Description,Owner,AltOwner,AppCode,GroupType,GroupScope,AzureGroupType
TestGroup1,Test group 1,john.doe,jane.doe,APP123,Security,Global,
```

**JSON Example:**
```json
[
  {
    "name": "TestGroup1",
    "description": "Test group 1",
    "owner": "john.doe",
    "group_type": "Security",
    "group_scope": "Global"
  }
]
```

## Audit Logging

All operations are logged to `./logs/` with the following format:
```
[Timestamp] | TicketID | Action | Domain | GroupName | Status | Engineer | Notes
```

Logs are retained for 1 year for compliance purposes.

## Architecture

```
modules/
├── JiraClient.psm1          # Jira API integration
├── ADOperations.psm1        # On-premises AD operations
├── AzureADOperations.psm1   # Azure AD operations
├── Validator.psm1           # Validation logic
└── AuditLogger.psm1         # Audit logging
```

## Troubleshooting

### Authentication Issues
- Ensure your AD account has appropriate permissions
- For Azure AD, ensure you have the required Graph API scopes
- Check that JIRA_API_TOKEN environment variable is set

### Naming Convention Errors
- Review config/naming-rules.yaml for current rules
- Ensure group names contain only allowed characters (A-Za-z0-9-_)
- Check naming prefix/suffix configuration

### Connectivity Issues
- Verify domain FQDNs in config/domains.yaml
- Ensure network connectivity to all target domains
- Check firewall rules for LDAP/LDAPS ports

## Security

- Individual engineer credentials are used for AD operations (audit trail)
- Shared Jira API token for ticket processing
- All credentials prompted at runtime (not stored)
- Audit logs capture who performed each operation

## Support

For issues or enhancement requests, contact the IAM team or create a ticket in the IADM project.

## License

Internal use only - [Your Organization]
