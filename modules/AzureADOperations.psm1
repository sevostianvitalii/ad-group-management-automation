<#
.SYNOPSIS
    Azure AD (Entra ID) Operations module
.DESCRIPTION
    Provides functions to create, modify, and delete Azure AD groups using Microsoft Graph
#>

# Requires Microsoft.Graph PowerShell module
if (-not (Get-Module -ListAvailable -Name Microsoft.Graph.Groups)) {
    Write-Error "Microsoft.Graph.Groups PowerShell module is not installed. Please install: Install-Module Microsoft.Graph"
    return
}

<#
.SYNOPSIS
    Connects to Azure AD using Microsoft Graph
.PARAMETER TenantId
    Azure AD Tenant ID
.PARAMETER Scopes
    Array of required Microsoft Graph scopes
.OUTPUTS
    Hashtable with connection status
#>
function Connect-AzureAD {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$TenantId,
        
        [Parameter(Mandatory = $false)]
        [string[]]$Scopes = @('Group.ReadWrite.All', 'Directory.ReadWrite.All')
    )
    
    try {
        # Connect to Microsoft Graph with specified scopes
        Connect-MgGraph -TenantId $TenantId -Scopes $Scopes -NoWelcome
        
        # Verify connection
        $context = Get-MgContext
        
        if (-not $context) {
            throw "Failed to establish Microsoft Graph connection"
        }
        
        Write-Verbose "Successfully connected to Azure AD tenant: $TenantId"
        Write-Verbose "Authenticated as: $($context.Account)"
        
        return @{
            IsConnected = $true
            TenantId    = $TenantId
            Account     = $context.Account
            Scopes      = $context.Scopes
        }
        
    }
    catch {
        throw "Failed to connect to Azure AD: $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
    Creates a new Azure AD group
.PARAMETER GroupName
    Full group name (with prefix-suffix)
.PARAMETER Description
    Group description
.PARAMETER GroupType
    'Security Group', 'M365 Group', or 'Distribution List'
.PARAMETER Owner
    UPN of group owner
.OUTPUTS
    Hashtable with operation result
#>
function New-AzureADGroupCustom {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GroupName,
        
        [Parameter(Mandatory = $true)]
        [string]$Description,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('Security Group', 'M365 Group', 'Distribution List')]
        [string]$GroupType,
        
        [Parameter(Mandatory = $false)]
        [string]$Owner
    )
    
    try {
        # Check if group already exists
        $existingGroup = Get-MgGroup -Filter "displayName eq '$GroupName'" -ErrorAction SilentlyContinue
        
        if ($existingGroup) {
            throw "Group already exists: $GroupName"
        }
        
        # Configure group parameters based on type
        $params = @{
            DisplayName     = $GroupName
            Description     = $Description
            MailEnabled     = $false
            SecurityEnabled = $true
            MailNickname    = $GroupName.Replace(' ', '').Replace('-', '')
        }
        
        switch ($GroupType) {
            'Security Group' {
                # Default settings already set
            }
            'M365 Group' {
                $params['MailEnabled'] = $true
                $params['GroupTypes'] = @('Unified')
            }
            'Distribution List' {
                $params['MailEnabled'] = $true
                $params['SecurityEnabled'] = $false
            }
        }
        
        # Create the group
        $newGroup = New-MgGroup -BodyParameter $params
        
        Write-Verbose "Successfully created Azure AD group: $GroupName (ID: $($newGroup.Id))"
        
        # Add owner if specified
        if ($Owner) {
            try {
                $user = Get-MgUser -Filter "userPrincipalName eq '$Owner'" -ErrorAction Stop
                New-MgGroupOwner -GroupId $newGroup.Id -DirectoryObjectId $user.Id
                Write-Verbose "Added owner: $Owner"
            }
            catch {
                Write-Warning "Failed to add owner: $($_.Exception.Message)"
            }
        }
        
        return @{
            Success   = $true
            GroupName = $GroupName
            GroupId   = $newGroup.Id
            Message   = "Azure AD group created successfully"
        }
        
    }
    catch {
        return @{
            Success   = $false
            GroupName = $GroupName
            Message   = $_.Exception.Message
        }
    }
}

<#
.SYNOPSIS
    Modifies an existing Azure AD group
.PARAMETER GroupName
    Group name to modify
.PARAMETER ModifyAction
    Type of modification
.PARAMETER ModifyDetails
    Hashtable with modification details
.OUTPUTS
    Hashtable with operation result
#>
function Set-AzureADGroupCustom {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GroupName,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('AddMembers', 'RemoveMembers', 'UpdateProperties', 'Rename')]
        [string]$ModifyAction,
        
        [Parameter(Mandatory = $true)]
        [hashtable]$ModifyDetails
    )
    
    try {
        # Get the group
        $group = Get-MgGroup -Filter "displayName eq '$GroupName'" -ErrorAction Stop
        
        if (-not $group) {
            throw "Group not found: $GroupName"
        }
        
        switch ($ModifyAction) {
            'AddMembers' {
                $members = $ModifyDetails['Members']
                foreach ($memberUpn in $members) {
                    try {
                        $user = Get-MgUser -Filter "userPrincipalName eq '$memberUpn'" -ErrorAction Stop
                        New-MgGroupMember -GroupId $group.Id -DirectoryObjectId $user.Id
                        Write-Verbose "Added member: $memberUpn"
                    }
                    catch {
                        Write-Warning "Failed to add member $memberUpn : $($_.Exception.Message)"
                    }
                }
            }
            
            'RemoveMembers' {
                $members = $ModifyDetails['Members']
                foreach ($memberUpn in $members) {
                    try {
                        $user = Get-MgUser -Filter "userPrincipalName eq '$memberUpn'" -ErrorAction Stop
                        Remove-MgGroupMemberByRef -GroupId $group.Id -DirectoryObjectId $user.Id
                        Write-Verbose "Removed member: $memberUpn"
                    }
                    catch {
                        Write-Warning "Failed to remove member $memberUpn : $($_.Exception.Message)"
                    }
                }
            }
            
            'UpdateProperties' {
                $updateParams = @{}
                
                if ($ModifyDetails.ContainsKey('Description')) {
                    $updateParams['Description'] = $ModifyDetails['Description']
                }
                
                if ($updateParams.Count -gt 0) {
                    Update-MgGroup -GroupId $group.Id -BodyParameter $updateParams
                    Write-Verbose "Updated properties of group $GroupName"
                }
            }
            
            'Rename' {
                $newName = $ModifyDetails['NewName']
                Update-MgGroup -GroupId $group.Id -DisplayName $newName
                Write-Verbose "Renamed group from $GroupName to $newName"
            }
        }
        
        return @{
            Success   = $true
            GroupName = $GroupName
            Message   = "Azure AD group modified successfully"
        }
        
    }
    catch {
        return @{
            Success   = $false
            GroupName = $GroupName
            Message   = $_.Exception.Message
        }
    }
}

<#
.SYNOPSIS
    Deletes an Azure AD group
.PARAMETER GroupName
    Group name to delete
.OUTPUTS
    Hashtable with operation result
#>
function Remove-AzureADGroupCustom {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GroupName
    )
    
    try {
        # Get the group
        $group = Get-MgGroup -Filter "displayName eq '$GroupName'" -ErrorAction Stop
        
        if (-not $group) {
            throw "Group not found: $GroupName"
        }
        
        if ($PSCmdlet.ShouldProcess($GroupName, "Delete Azure AD Group")) {
            Remove-MgGroup -GroupId $group.Id
            Write-Verbose "Successfully deleted Azure AD group: $GroupName"
        }
        
        return @{
            Success   = $true
            GroupName = $GroupName
            Message   = "Azure AD group deleted successfully"
        }
        
    }
    catch {
        return @{
            Success   = $false
            GroupName = $GroupName
            Message   = $_.Exception.Message
        }
    }
}

<#
.SYNOPSIS
    Checks if an Azure AD group exists
.PARAMETER GroupName
    Group name to check
.OUTPUTS
    Boolean indicating existence
#>
function Test-AzureADGroupExists {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GroupName
    )
    
    try {
        $group = Get-MgGroup -Filter "displayName eq '$GroupName'" -ErrorAction SilentlyContinue
        return ($null -ne $group)
    }
    catch {
        return $false
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Connect-AzureAD',
    'New-AzureADGroupCustom',
    'Set-AzureADGroupCustom',
    'Remove-AzureADGroupCustom',
    'Test-AzureADGroupExists'
)
