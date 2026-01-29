# Jira Custom Fields Configuration Guide

This document provides the complete list of custom fields required in your Jira project to support AD Groups Management Automation.

## Prerequisites

- Jira Administrator access
- IADM project (or your designated project for AD automation)

## Custom Fields to Create

Navigate to: **Jira Settings → Issues → Custom Fields → Create Custom Field**

---

### 1. Action Required
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `Action Required`
- **Options:**
  - `Create`
  - `Modify`
  - `Delete`
- **Default Value:** None
- **Required:** Yes
- **Description:** Type of AD group operation to perform

---

### 2. Domain Selection
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `Domain Selection`
- **Options:**
  - `domain1` (label: "Production Domain")
  - `domain2` (label: "Development Domain")
  - `domain3` (label: "Test Domain")
  - `domain4` (label: "UAT Domain")
  - `azure` (label: "Azure AD")
- **Default Value:** None
- **Required:** Yes
- **Description:** Target domain for group operation

---

### 3. Group Owner
- **Field Type:** Text Field (single line) or User Picker
- **Field Name:** `Group Owner`
- **Required:** Yes
- **Description:** Primary owner/manager of the AD group

---

### 4. Group Alternative Owner
- **Field Type:** Text Field (single line) or User Picker
- **Field Name:** `Group Alternative Owner`
- **Required:** No
- **Description:** Secondary owner/manager of the AD group

---

### 5. Group Description
- **Field Type:** Text Field (multi-line)
- **Field Name:** `Group Description`
- **Required:** Yes
- **Description:** Description of the AD group purpose

---

### 6. Group Name (Base)
- **Field Type:** Text Field (single line)
- **Field Name:** `Group Name (Base)`
- **Required:** Yes
- **Description:** Base name of the group (prefix and suffix will be added automatically)
- **Field Description (for users):** "Enter base name only. Example: 'ProjectAlpha' - the tool will generate 'APP-ProjectAlpha-SEC' automatically"

---

### 7. Application Code
- **Field Type:** Text Field (single line)
- **Field Name:** `Application Code`
- **Required:** No
- **Description:** Application code for group association

---

### 8. AD Group Type
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `AD Group Type`
- **Options:**
  - `Security`
  - `Distribution`
- **Default Value:** `Security`
- **Required:** Conditional (required when Domain Selection ≠ azure)
- **Description:** Type of on-premises AD group

---

### 9. AD Group Scope
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `AD Group Scope`
- **Options:**
  - `Domain Local`
  - `Global`
  - `Universal`
- **Default Value:** `Global`
- **Required:** Conditional (required when Domain Selection ≠ azure)
- **Description:** Scope of on-premises AD group

---

### 10. Azure Group Type
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `Azure Group Type`
- **Options:**
  - `Security Group`
  - `M365 Group`
  - `Distribution List`
- **Default Value:** None
- **Required:** Conditional (required when Domain Selection = azure)
- **Description:** Type of Azure AD group

---

### 11. Modify Action
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `Modify Action`
- **Options:**
  - `Add Members`
  - `Remove Members`
  - `Update Properties`
  - `Rename/Move`
  - `Change Type/Scope`
- **Default Value:** None
- **Required:** Conditional (required when Action Required = Modify)
- **Description:** Type of modification to perform

---

### 12. Modify Details
- **Field Type:** Text Field (multi-line)
- **Field Name:** `Modify Details`
- **Required:** Conditional (required when Action Required = Modify)
- **Description:** JSON format modification details
- **Example:**
```json
{
  "Members": ["user1@example.com", "user2@example.com"]
}
```
or
```json
{
  "Description": "Updated group description",
  "ManagedBy": "newowner@example.com"
}
```

---

### 13. Batch Mode
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `Batch Mode`
- **Options:**
  - `Single Group`
  - `Batch (CSV/JSON)`
- **Default Value:** `Single Group`
- **Required:** No
- **Description:** Indicates whether this is a single group or batch operation

---

### 14. Batch Data
- **Field Type:** Text Field (multi-line)
- **Field Name:** `Batch Data`
- **Required:** Conditional (required when Batch Mode = Batch)
- **Description:** CSV or JSON data for batch group creation
- **Example CSV:**
```csv
GroupName,Description,Owner,AltOwner,AppCode,GroupType,GroupScope,AzureGroupType
TestGroup1,Test group 1,john.doe,jane.doe,APP123,Security,Global,
TestGroup2,Test group 2,john.doe,jane.doe,APP123,Distribution,Universal,
```

---

### 15. Automation Status
- **Field Type:** Single Select (Dropdown)
- **Field Name:** `Automation Status`
- **Options:**
  - `Pending`
  - `Processed`
  - `Failed`
  - `Skipped`
- **Default Value:** `Pending`
- **Required:** No
- **Description:** Internal field tracking automation processing status

---

## Field Context Configuration

After creating the fields, configure which fields appear for each Issue Type:

1. Go to **Project Settings → Fields**
2. For each field, click **⋮ → Screens**
3. Add fields to appropriate screens:
   - Create Screen
   - Edit Screen
   - View Screen

---

## Conditional Field Display (Optional)

For better UX, configure conditional display using Jira Automation or ScriptRunner:

### Rule 1: Show AD Fields for On-Prem Domains
- **Condition:** Domain Selection ≠ `azure`
- **Action:** Show `AD Group Type`, `AD Group Scope`
- **Action:** Hide `Azure Group Type`

### Rule 2: Show Azure Fields for Azure
- **Condition:** Domain Selection = `azure`
- **Action:** Show `Azure Group Type`
- **Action:** Hide `AD Group Type`, `AD Group Scope`

### Rule 3: Show Modify Fields
- **Condition:** Action Required = `Modify`
- **Action:** Show `Modify Action`, `Modify Details`

### Rule 4: Show Batch Fields
- **Condition:** Batch Mode = `Batch (CSV/JSON)`
- **Action:** Show `Batch Data`

---

## JQL Query Configuration

Update the JQL query in `config/settings.yaml` after creating the Automation Status field:

```yaml
jql_query: 'project = IADM AND status = "Approved" AND labels = "ad-automation" AND "Automation Status" != "Processed"'
```

---

## Field ID Mapping

After creating all custom fields, you need to map their Field IDs in the code:

1. Go to **Jira Settings → Issues → Custom Fields**
2. For each field, note the Field ID (format: `customfield_10XXX`)
3. Update `modules/JiraClient.psm1` in the `Get-TicketDetails` function with actual Field IDs

Example:
```powershell
Action = $Ticket.fields.customfield_10001  # Replace with actual ID
Domain = $Ticket.fields.customfield_10002  # Replace with actual ID
# ... and so on
```

---

## Testing Custom Fields

1. Create a test ticket in your Jira project
2. Verify all custom fields appear correctly
3. Test conditional display rules
4. Test with the automation tool in Test mode:
```powershell
.\ADGroupManager.ps1 -Mode Test -TicketId "IADM-TEST"
```

---

## Troubleshooting

### Fields Not Appearing
- Check field context and screens configuration
- Ensure fields are associated with correct issue types
- Verify user permissions

### Automation Not Picking Up Fields
- Confirm Field IDs are correctly mapped in code
- Check JQL query syntax
- Verify API token has read access to custom fields

---

## Reference: Complete Field List

| # | Field Name | Type | Required | Conditional |
|---|------------|------|----------|-------------|
| 1 | Action Required | Select | Yes | - |
| 2 | Domain Selection | Select | Yes | - |
| 3 | Group Owner | Text/User | Yes | - |
| 4 | Group Alternative Owner | Text/User | No | - |
| 5 | Group Description | Text | Yes | - |
| 6 | Group Name (Base) | Text | Yes | - |
| 7 | Application Code | Text | No | - |
| 8 | AD Group Type | Select | Yes | Domain ≠ azure |
| 9 | AD Group Scope | Select | Yes | Domain ≠ azure |
| 10 | Azure Group Type | Select | Yes | Domain = azure |
| 11 | Modify Action | Select | Yes | Action = Modify |
| 12 | Modify Details | Text | Yes | Action = Modify |
| 13 | Batch Mode | Select | No | - |
| 14 | Batch Data | Text | Yes | Batch Mode = Batch |
| 15 | Automation Status | Select | No | - |

---

## Next Steps

After completing Jira configuration:
1. Update Field IDs in `JiraClient.psm1`
2. Test with sample tickets
3. Train users on field usage
4. Document internal procedures
