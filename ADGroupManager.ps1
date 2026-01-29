<#
.SYNOPSIS
    AD Groups Management Automation - Main Script
.DESCRIPTION
    Automates Active Directory and Azure AD group management via Jira tickets
.PARAMETER Mode
    Execution mode: Auto (process all approved tickets), Manual (specific ticket), or Test (dry run)
.PARAMETER TicketId
    Specific Jira ticket ID (required for Manual and Test modes)
.PARAMETER ConfigPath
    Path to configuration directory (default: ./config)
.EXAMPLE
    .\ADGroupManager.ps1 -Mode Auto
.EXAMPLE
    .\ADGroupManager.ps1 -Mode Manual -TicketId "IADM-123"
.EXAMPLE
    .\ADGroupManager.ps1 -Mode Test -TicketId "IADM-123"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Auto', 'Manual', 'Test')]
    [string]$Mode,
    
    [Parameter(Mandatory = $false)]
    [string]$TicketId,
    
    [Parameter(Mandatory = $false)]
    [string]$ConfigPath = "./config"
)

# Set strict mode and stop on errors
Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# Import required modules
$modulePath = Join-Path $PSScriptRoot "modules"
Import-Module (Join-Path $modulePath "SecurityHelpers.psm1") -Force
Import-Module (Join-Path $modulePath "Validator.psm1") -Force
Import-Module (Join-Path $modulePath "AuditLogger.psm1") -Force
Import-Module (Join-Path $modulePath "JiraClient.psm1") -Force
Import-Module (Join-Path $modulePath "ADOperations.psm1") -Force
Import-Module (Join-Path $modulePath "AzureADOperations.psm1") -Force

# Enable secure TLS
Enable-SecureTLS

# Check execution policy
Test-ExecutionPolicy | Out-Null

# Script version
$SCRIPT_VERSION = "1.0.0"

Write-Host "AD Groups Management Automation v$SCRIPT_VERSION" -ForegroundColor Cyan
Write-Host "Mode: $Mode`n" -ForegroundColor Yellow

#region Configuration Loading

function Load-Configuration {
    param([string]$ConfigPath)
    
    Write-Host "Loading configuration..." -ForegroundColor Gray
    
    # For MVP, using simplified configuration loading
    # TODO: Implement full YAML parsing
    
    $config = @{
        Jira    = @{
            BaseUrl     = "https://yourcompany.atlassian.net"
            ApiTokenEnv = "JIRA_API_TOKEN"
            Email       = "service-account@yourcompany.com"
            JqlQuery    = 'project = IADM AND status = "Approved" AND labels = "ad-automation" AND "Automation Status" != "Processed"'
        }
        Domains = @{
            OnPrem = @(
                @{ Id = "domain1"; FQDN = "prod.example.com" },
                @{ Id = "domain2"; FQDN = "dev.example.com" },
                @{ Id = "domain3"; FQDN = "test.example.com" },
                @{ Id = "domain4"; FQDN = "uat.example.com" }
            )
            Azure  = @{
                Id       = "azure"
                TenantId = "YOUR-TENANT-ID"
            }
        }
    }
    
    Write-Host "Configuration loaded successfully.`n" -ForegroundColor Green
    return $config
}

#endregion

#region Authentication

function Get-ADCredentials {
    Write-Host "`nActive Directory Authentication Required" -ForegroundColor Yellow
    Write-Host "Please enter your AD credentials:`n" -ForegroundColor Gray
    
    $credential = Get-Credential -Message "Enter your Active Directory credentials"
    
    if (-not $credential) {
        throw "AD credentials are required to proceed"
    }
    
    return $credential
}

function Connect-ToJira {
    param($Config)
    
    Write-Host "Connecting to Jira..." -ForegroundColor Gray
    
    # Get Jira API token from environment
    $apiToken = [Environment]::GetEnvironmentVariable($Config.Jira.ApiTokenEnv)
    
    if ([string]::IsNullOrWhiteSpace($apiToken)) {
        throw "Jira API token not found. Please set environment variable: $($Config.Jira.ApiTokenEnv)"
    }
    
    $jiraConnection = Connect-JiraAPI -BaseUrl $Config.Jira.BaseUrl `
        -ApiToken $apiToken `
        -Email $Config.Jira.Email
    
    Write-Host "Connected to Jira as: $($jiraConnection.User)`n" -ForegroundColor Green
    
    return $jiraConnection
}

#endregion

#region Ticket Processing

function Process-Ticket {
    param(
        [hashtable]$TicketData,
        [hashtable]$Config,
        [PSCredential]$ADCredential,
        [bool]$DryRun = $false
    )
    
    $ticketId = $TicketData.TicketId
    $results = @{
        TicketId        = $ticketId
        Success         = $false
        Message         = ""
        GroupsProcessed = @()
    }
    
    try {
        Write-Host "`n================================================" -ForegroundColor Cyan
        Write-Host "Processing Ticket: $ticketId" -ForegroundColor Cyan
        Write-Host "================================================`n" -ForegroundColor Cyan
        
        # Validate ticket data
        $validation = Test-TicketData -TicketData $TicketData
        if (-not $validation.IsValid) {
            $missingFields = $validation.MissingFields -join ", "
            throw "Missing required fields: $missingFields"
        }
        
        # Determine platform
        $platform = if ($TicketData.Domain -eq 'azure') { 'azure' } else { 'on_prem' }
        
        # Validate naming convention
        $groupType = if ($platform -eq 'azure') { $TicketData.AzureGroupType } else { $TicketData.ADGroupType }
        $nameValidation = Test-NamingConvention -GroupName $TicketData.GroupName -Platform $platform
        
        if (-not $nameValidation.IsValid) {
            throw "Naming validation failed: $($nameValidation.ErrorMessage)"
        }
        
        # Generate full group name
        $fullGroupName = Get-GeneratedGroupName -BaseName $TicketData.GroupName `
            -Platform $platform `
            -GroupType $groupType
        
        Write-Host "Generated Group Name: $fullGroupName" -ForegroundColor White
        Write-Host "Action: $($TicketData.Action)" -ForegroundColor White
        Write-Host "Domain: $($TicketData.Domain)`n" -ForegroundColor White
        
        if ($DryRun) {
            Write-Host "[DRY RUN] Would execute: $($TicketData.Action) on $fullGroupName" -ForegroundColor Yellow
            $results.Success = $true
            $results.Message = "Dry run successful - no changes made"
            return $results
        }
        
        # Execute operation based on platform
        if ($platform -eq 'azure') {
            $opResult = Process-AzureADOperation -TicketData $TicketData -FullGroupName $fullGroupName
        }
        else {
            $opResult = Process-ADOperation -TicketData $TicketData -FullGroupName $fullGroupName `
                -Config $Config -Credential $ADCredential
        }
        
        if ($opResult.Success) {
            Write-Host "`n✓ Operation completed successfully" -ForegroundColor Green
            $results.Success = $true
            $results.Message = $opResult.Message
        }
        else {
            Write-Host "`n✗ Operation failed: $($opResult.Message)" -ForegroundColor Red
            $results.Message = $opResult.Message
        }
        
        # Write audit log
        $status = if ($opResult.Success) { 'SUCCESS' } else { 'FAILED' }
        Write-AuditLog -TicketId $ticketId `
            -Action $TicketData.Action.ToUpper() `
            -Domain $TicketData.Domain `
            -GroupName $fullGroupName `
            -Status $status `
            -Engineer $env:USERNAME `
            -Notes $opResult.Message
        
        return $results
        
    }
    catch {
        Write-Host "`n✗ Error processing ticket: $($_.Exception.Message)" -ForegroundColor Red
        
        $results.Success = $false
        $results.Message = $_.Exception.Message
        
        # Write audit log for failure
        Write-AuditLog -TicketId $ticketId `
            -Action "ERROR" `
            -Domain $TicketData.Domain `
            -GroupName "N/A" `
            -Status "FAILED" `
            -Engineer $env:USERNAME `
            -Notes $_.Exception.Message
        
        return $results
    }
}

function Process-ADOperation {
    param(
        [hashtable]$TicketData,
        [string]$FullGroupName,
        [hashtable]$Config,
        [PSCredential]$Credential
    )
    
    # Find domain FQDN
    $domain = $Config.Domains.OnPrem | Where-Object { $_.Id -eq $TicketData.Domain } | Select-Object -First 1
    
    if (-not $domain) {
        throw "Domain not found in configuration: $($TicketData.Domain)"
    }
    
    # Connect to AD domain
    $adConnection = Connect-ADDomain -DomainFQDN $domain.FQDN -Credential $Credential
    
    # Execute operation
    switch ($TicketData.Action) {
        'Create' {
            return New-ADGroupCustom -Connection $adConnection `
                -GroupName $FullGroupName `
                -Description $TicketData.GroupDescription `
                -GroupType $TicketData.ADGroupType `
                -GroupScope $TicketData.ADGroupScope `
                -ManagedBy $TicketData.GroupOwner
        }
        'Modify' {
            $modifyDetails = @{}
            # Parse ModifyDetails from ticket (JSON format expected)
            if ($TicketData.ModifyDetails) {
                $modifyDetails = ConvertFrom-Json $TicketData.ModifyDetails
            }
            
            return Set-ADGroupCustom -Connection $adConnection `
                -GroupName $FullGroupName `
                -ModifyAction $TicketData.ModifyAction `
                -ModifyDetails $modifyDetails
        }
        'Delete' {
            return Remove-ADGroupCustom -Connection $adConnection -GroupName $FullGroupName -Confirm:$false
        }
    }
}

function Process-AzureADOperation {
    param(
        [hashtable]$TicketData,
        [string]$FullGroupName
    )
    
    # Azure AD operations (connection should already be established)
    switch ($TicketData.Action) {
        'Create' {
            return New-AzureADGroupCustom -GroupName $FullGroupName `
                -Description $TicketData.GroupDescription `
                -GroupType $TicketData.AzureGroupType `
                -Owner $TicketData.GroupOwner
        }
        'Modify' {
            $modifyDetails = @{}
            if ($TicketData.ModifyDetails) {
                $modifyDetails = ConvertFrom-Json $TicketData.ModifyDetails
            }
            
            return Set-AzureADGroupCustom -GroupName $FullGroupName `
                -ModifyAction $TicketData.ModifyAction `
                -ModifyDetails $modifyDetails
        }
        'Delete' {
            return Remove-AzureADGroupCustom -GroupName $FullGroupName -Confirm:$false
        }
    }
}

#endregion

#region Main Execution

try {
    # Load configuration
    $config = Load-Configuration -ConfigPath $ConfigPath
    
    # Connect to Jira
    $jiraConnection = Connect-ToJira -Config $config
    
    # Get AD credentials
    $adCredential = Get-ADCredentials
    
    # Connect to Azure AD if needed
    Write-Host "Connecting to Azure AD..." -ForegroundColor Gray
    $requiredScopes = @('Group.ReadWrite.All', 'Directory.ReadWrite.All')
    $azureConnection = Connect-AzureAD -TenantId $config.Domains.Azure.TenantId -Scopes $requiredScopes
    
    # Verify Azure AD scopes
    $scopeCheck = Test-AzureADScopes -RequiredScopes $requiredScopes
    if (-not $scopeCheck.IsValid) {
        throw $scopeCheck.ErrorMessage
    }
    
    Write-Host "Connected to Azure AD with required permissions`n" -ForegroundColor Green
    
    # Determine tickets to process
    if ($Mode -eq 'Manual' -or $Mode -eq 'Test') {
        if ([string]::IsNullOrWhiteSpace($TicketId)) {
            throw "TicketId parameter is required for Manual and Test modes"
        }
        
        Write-Host "Fetching ticket: $TicketId..." -ForegroundColor Gray
        $tickets = Get-ApprovedTickets -Connection $jiraConnection -JqlQuery "key = $TicketId" -MaxResults 1
        
    }
    else {
        # Auto mode - fetch all approved tickets
        Write-Host "Fetching approved tickets..." -ForegroundColor Gray
        $tickets = Get-ApprovedTickets -Connection $jiraConnection -JqlQuery $config.Jira.JqlQuery -MaxResults 50
    }
    
    if ($tickets.Count -eq 0) {
        Write-Host "`nNo tickets found to process." -ForegroundColor Yellow
        exit 0
    }
    
    Write-Host "Found $($tickets.Count) ticket(s) to process`n" -ForegroundColor Green
    
    # Process each ticket
    $summary = @{
        Total   = $tickets.Count
        Success = 0
        Failed  = 0
    }
    
    $isDryRun = ($Mode -eq 'Test')
    
    foreach ($ticket in $tickets) {
        $ticketData = Get-TicketDetails -Ticket $ticket
        
        if (-not $ticketData) {
            Write-Host "Failed to parse ticket: $($ticket.key)" -ForegroundColor Red
            $summary.Failed++
            continue
        }
        
        $result = Process-Ticket -TicketData $ticketData `
            -Config $config `
            -ADCredential $adCredential `
            -DryRun $isDryRun
        
        if ($result.Success) {
            $summary.Success++
            
            if (-not $isDryRun) {
                # Rate limit Jira API calls
                Invoke-RateLimitCheck -CallerId 'Jira'
                
                # Update Jira ticket
                Update-JiraTicket -Connection $jiraConnection `
                    -TicketId $ticketData.TicketId `
                    -Comment "Automation completed successfully: $($result.Message)" `
                    -AutomationStatus "Processed"
            }
        }
        else {
            $summary.Failed++
            
            if (-not $isDryRun) {
                # Rate limit Jira API calls
                Invoke-RateLimitCheck -CallerId 'Jira'
                
                # Sanitize error message before posting to Jira
                $safeError = Get-SafeErrorMessage -ErrorMessage $result.Message
                
                # Update Jira ticket with sanitized error
                Update-JiraTicket -Connection $jiraConnection `
                    -TicketId $ticketData.TicketId `
                    -Comment "Automation failed: $safeError" `
                    -AutomationStatus "Failed"
            }
        }
    }
    
    # Summary report
    Write-Host "`n================================================" -ForegroundColor Cyan
    Write-Host "EXECUTION SUMMARY" -ForegroundColor Cyan
    Write-Host "================================================" -ForegroundColor Cyan
    Write-Host "Total Tickets: $($summary.Total)" -ForegroundColor White
    Write-Host "Successful: $($summary.Success)" -ForegroundColor Green
    Write-Host "Failed: $($summary.Failed)" -ForegroundColor $(if ($summary.Failed -gt 0) { 'Red' } else { 'Green' })
    Write-Host "================================================`n" -ForegroundColor Cyan
    
}
catch {
    Write-Host "`n✗ FATAL ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host $_.ScriptStackTrace -ForegroundColor Gray
    exit 1
}

#endregion
