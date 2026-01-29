<#
.SYNOPSIS
    Jira Client module for AD Groups Management Automation
.DESCRIPTION
    Provides functions to interact with Jira API for ticket management
#>

<#
.SYNOPSIS
    Connects to Jira API and validates credentials
.PARAMETER BaseUrl
    Jira base URL (e.g., https://yourcompany.atlassian.net)
.PARAMETER ApiToken
    Jira API token for authentication
.PARAMETER Email
    Email address associated with the API token
.OUTPUTS
    Hashtable containing connection details
#>
function Connect-JiraAPI {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BaseUrl,
        
        [Parameter(Mandatory = $true)]
        [string]$ApiToken,
        
        [Parameter(Mandatory = $true)]
        [string]$Email
    )
    
    try {
        # Create authorization header (Basic Auth with email:token)
        $credentials = "$Email:$ApiToken"
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($credentials)
        $encodedCredentials = [Convert]::ToBase64String($bytes)
        
        $headers = @{
            'Authorization' = "Basic $encodedCredentials"
            'Content-Type'  = 'application/json'
            'Accept'        = 'application/json'
        }
        
        # Test connection by fetching current user
        $testUrl = "$BaseUrl/rest/api/3/myself"
        $response = Invoke-RestMethod -Uri $testUrl -Method Get -Headers $headers
        
        Write-Verbose "Successfully connected to Jira as: $($response.displayName)"
        
        return @{
            BaseUrl     = $BaseUrl
            Headers     = $headers
            IsConnected = $true
            User        = $response.displayName
        }
        
    }
    catch {
        throw "Failed to connect to Jira API: $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
    Fetches approved tickets from Jira using JQL query
.PARAMETER Connection
    Jira connection object from Connect-JiraAPI
.PARAMETER JqlQuery
    JQL query to filter tickets
.PARAMETER MaxResults
    Maximum number of tickets to fetch (default: 50)
.OUTPUTS
    Array of ticket objects
#>
function Get-ApprovedTickets {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$JqlQuery,
        
        [Parameter(Mandatory = $false)]
        [int]$MaxResults = 50
    )
    
    try {
        $searchUrl = "$($Connection.BaseUrl)/rest/api/3/search"
        $body = @{
            jql        = $JqlQuery
            maxResults = $MaxResults
            fields     = @(
                'summary',
                'description',
                'status',
                'customfield_*'  # Include all custom fields
            )
        } | ConvertTo-Json
        
        $response = Invoke-RestMethod -Uri $searchUrl -Method Post -Headers $Connection.Headers -Body $body
        
        Write-Verbose "Found $($response.total) tickets matching JQL query"
        
        return $response.issues
        
    }
    catch {
        throw "Failed to fetch tickets from Jira: $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
    Parses ticket fields into standardized hashtable
.PARAMETER Ticket
    Jira ticket object
.OUTPUTS
    Hashtable with standardized field names
#>
function Get-TicketDetails {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Ticket
    )
    
    try {
        # Extract custom fields (field IDs would be configured per Jira instance)
        # For now, using generic parsing - to be customized based on actual field IDs
        
        $details = @{
            TicketId         = $Ticket.key
            Summary          = $Ticket.fields.summary
            Description      = $Ticket.fields.description
            Status           = $Ticket.fields.status.name
            
            # Custom fields - these would map to actual Jira custom field IDs
            # TODO: Update with actual custom field IDs from Jira configuration
            Action           = $Ticket.fields.customfield_10001  # Action Required
            Domain           = $Ticket.fields.customfield_10002  # Domain Selection
            GroupOwner       = $Ticket.fields.customfield_10003  # Group Owner
            GroupAltOwner    = $Ticket.fields.customfield_10004  # Group Alternative Owner
            GroupDescription = $Ticket.fields.customfield_10005  # Group Description
            GroupName        = $Ticket.fields.customfield_10006  # Group Name (Base)
            AppCode          = $Ticket.fields.customfield_10007  # Application Code
            ADGroupType      = $Ticket.fields.customfield_10008  # AD Group Type
            ADGroupScope     = $Ticket.fields.customfield_10009  # AD Group Scope
            AzureGroupType   = $Ticket.fields.customfield_10010  # Azure Group Type
            ModifyAction     = $Ticket.fields.customfield_10011  # Modify Action
            ModifyDetails    = $Ticket.fields.customfield_10012  # Modify Details
            BatchMode        = $Ticket.fields.customfield_10013  # Batch Mode
            BatchData        = $Ticket.fields.customfield_10014  # Batch Data
        }
        
        return $details
        
    }
    catch {
        Write-Error "Failed to parse ticket details: $($_.Exception.Message)"
        return $null
    }
}

<#
.SYNOPSIS
    Updates Jira ticket with operation result
.PARAMETER Connection
    Jira connection object from Connect-JiraAPI
.PARAMETER TicketId
    Jira ticket ID (e.g., IADM-123)
.PARAMETER Comment
    Comment to add to the ticket
.PARAMETER Status
    New status: 'Processed', 'Failed', or 'Skipped'
.PARAMETER AutomationStatus
    Value for Automation Status custom field
#>
function Update-JiraTicket {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$TicketId,
        
        [Parameter(Mandatory = $true)]
        [string]$Comment,
        
        [Parameter(Mandatory = $false)]
        [ValidateSet('Processed', 'Failed', 'Skipped')]
        [string]$Status,
        
        [Parameter(Mandatory = $false)]
        [string]$AutomationStatus
    )
    
    try {
        # Add comment to ticket
        $commentUrl = "$($Connection.BaseUrl)/rest/api/3/issue/$TicketId/comment"
        $commentBody = @{
            body = @{
                type    = "doc"
                version = 1
                content = @(
                    @{
                        type    = "paragraph"
                        content = @(
                            @{
                                type = "text"
                                text = $Comment
                            }
                        )
                    }
                )
            }
        } | ConvertTo-Json -Depth 10
        
        $null = Invoke-RestMethod -Uri $commentUrl -Method Post -Headers $Connection.Headers -Body $commentBody
        Write-Verbose "Added comment to ticket $TicketId"
        
        # Update Automation Status custom field if provided
        if ($AutomationStatus) {
            $updateUrl = "$($Connection.BaseUrl)/rest/api/3/issue/$TicketId"
            $updateBody = @{
                fields = @{
                    customfield_10015 = $AutomationStatus  # Automation Status field
                }
            } | ConvertTo-Json -Depth 5
            
            $null = Invoke-RestMethod -Uri $updateUrl -Method Put -Headers $Connection.Headers -Body $updateBody
            Write-Verbose "Updated Automation Status to: $AutomationStatus"
        }
        
    }
    catch {
        Write-Error "Failed to update Jira ticket: $($_.Exception.Message)"
        # Non-fatal: continue even if Jira update fails
    }
}

<#
.SYNOPSIS
    Downloads attachment from Jira ticket (for batch CSV files)
.PARAMETER Connection
    Jira connection object
.PARAMETER AttachmentId
    Jira attachment ID
.PARAMETER OutputPath
    Path to save the downloaded file
.OUTPUTS
    Path to downloaded file
#>
function Get-JiraAttachment {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$AttachmentId,
        
        [Parameter(Mandatory = $true)]
        [string]$OutputPath
    )
    
    try {
        $attachmentUrl = "$($Connection.BaseUrl)/rest/api/3/attachment/content/$AttachmentId"
        
        Invoke-WebRequest -Uri $attachmentUrl -Headers $Connection.Headers -OutFile $OutputPath
        
        Write-Verbose "Downloaded attachment to: $OutputPath"
        
        return $OutputPath
        
    }
    catch {
        throw "Failed to download Jira attachment: $($_.Exception.Message)"
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Connect-JiraAPI',
    'Get-ApprovedTickets',
    'Get-TicketDetails',
    'Update-JiraTicket',
    'Get-JiraAttachment'
)
