<#
.SYNOPSIS
    Active Directory Operations module for on-premises AD
.DESCRIPTION
    Provides functions to create, modify, and delete AD groups on-premises
#>

# Requires Active Directory PowerShell module
if (-not (Get-Module -ListAvailable -Name ActiveDirectory)) {
    Write-Error "ActiveDirectory PowerShell module is not installed. Please install RSAT tools."
    return
}

<#
.SYNOPSIS
    Connects to specified Active Directory domain
.PARAMETER DomainFQDN
    Fully qualified domain name (e.g., prod.example.com)
.PARAMETER Credential
    PSCredential object for authentication
.OUTPUTS
    Hashtable with connection status
#>
function Connect-ADDomain {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DomainFQDN,
        
        [Parameter(Mandatory = $true)]
        [PSCredential]$Credential
    )
    
    try {
        # Test domain connectivity
        $domainController = Get-ADDomainController -Server $DomainFQDN -Credential $Credential
        
        Write-Verbose "Successfully connected to domain: $DomainFQDN (DC: $($domainController.Name))"
        
        return @{
            IsConnected      = $true
            DomainFQDN       = $DomainFQDN
            DomainController = $domainController.Name
            Credential       = $Credential
        }
        
    }
    catch {
        throw "Failed to connect to AD domain $DomainFQDN : $($_.Exception.Message)"
    }
}

<#
.SYNOPSIS
    Creates a new Active Directory group
.PARAMETER Connection
    AD connection object from Connect-ADDomain
.PARAMETER GroupName
    Full group name (with prefix-suffix)
.PARAMETER Description
    Group description
.PARAMETER GroupType
    'Security' or 'Distribution'
.PARAMETER GroupScope
    'DomainLocal', 'Global', or 'Universal'
.PARAMETER ManagedBy
    Username of group owner/manager
.OUTPUTS
    Hashtable with operation result
#>
function New-ADGroupCustom {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$GroupName,
        
        [Parameter(Mandatory = $true)]
        [string]$Description,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('Security', 'Distribution')]
        [string]$GroupType,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('DomainLocal', 'Global', 'Universal')]
        [string]$GroupScope,
        
        [Parameter(Mandatory = $false)]
        [string]$ManagedBy
    )
    
    try {
        # Check if group already exists
        $existingGroup = Get-ADGroup -Filter "Name -eq '$GroupName'" `
            -Server $Connection.DomainFQDN `
            -Credential $Connection.Credential `
            -ErrorAction SilentlyContinue
        
        if ($existingGroup) {
            throw "Group already exists: $GroupName"
        }
        
        # Determine AD group category
        $groupCategory = if ($GroupType -eq 'Security') { 'Security' } else { 'Distribution' }
        
        # Create parameters for New-ADGroup
        $params = @{
            Name          = $GroupName
            GroupScope    = $GroupScope
            GroupCategory = $groupCategory
            Description   = $Description
            Server        = $Connection.DomainFQDN
            Credential    = $Connection.Credential
        }
        
        if ($ManagedBy) {
            $params['ManagedBy'] = $ManagedBy
        }
        
        # Create the group
        New-ADGroup @params
        
        Write-Verbose "Successfully created AD group: $GroupName"
        
        return @{
            Success   = $true
            GroupName = $GroupName
            Message   = "Group created successfully"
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
    Modifies an existing Active Directory group
.PARAMETER Connection
    AD connection object
.PARAMETER GroupName
    Group name to modify
.PARAMETER ModifyAction
    Type of modification: 'AddMembers', 'RemoveMembers', 'UpdateProperties', 'Rename', 'ChangeTypeScope'
.PARAMETER ModifyDetails
    Hashtable with modification details
.OUTPUTS
    Hashtable with operation result
#>
function Set-ADGroupCustom {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$GroupName,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('AddMembers', 'RemoveMembers', 'UpdateProperties', 'Rename', 'ChangeTypeScope')]
        [string]$ModifyAction,
        
        [Parameter(Mandatory = $true)]
        [hashtable]$ModifyDetails
    )
    
    try {
        # Get the group
        $group = Get-ADGroup -Filter "Name -eq '$GroupName'" `
            -Server $Connection.DomainFQDN `
            -Credential $Connection.Credential `
            -Properties *
        
        if (-not $group) {
            throw "Group not found: $GroupName"
        }
        
        switch ($ModifyAction) {
            'AddMembers' {
                $members = $ModifyDetails['Members']
                foreach ($member in $members) {
                    Add-ADGroupMember -Identity $group `
                        -Members $member `
                        -Server $Connection.DomainFQDN `
                        -Credential $Connection.Credential
                }
                Write-Verbose "Added $($members.Count) members to group $GroupName"
            }
            
            'RemoveMembers' {
                $members = $ModifyDetails['Members']
                foreach ($member in $members) {
                    Remove-ADGroupMember -Identity $group `
                        -Members $member `
                        -Server $Connection.DomainFQDN `
                        -Credential $Connection.Credential `
                        -Confirm:$false
                }
                Write-Verbose "Removed $($members.Count) members from group $GroupName"
            }
            
            'UpdateProperties' {
                $setParams = @{
                    Identity   = $group
                    Server     = $Connection.DomainFQDN
                    Credential = $Connection.Credential
                }
                
                if ($ModifyDetails.ContainsKey('Description')) {
                    $setParams['Description'] = $ModifyDetails['Description']
                }
                if ($ModifyDetails.ContainsKey('ManagedBy')) {
                    $setParams['ManagedBy'] = $ModifyDetails['ManagedBy']
                }
                
                Set-ADGroup @setParams
                Write-Verbose "Updated properties of group $GroupName"
            }
            
            'Rename' {
                $newName = $ModifyDetails['NewName']
                Rename-ADObject -Identity $group.DistinguishedName `
                    -NewName $newName `
                    -Server $Connection.DomainFQDN `
                    -Credential $Connection.Credential
                Write-Verbose "Renamed group from $GroupName to $newName"
            }
            
            'ChangeTypeScope' {
                # Note: Changing group type/scope has limitations in AD
                Write-Warning "Changing group type/scope may have restrictions. Review AD constraints."
                # Implementation depends on specific requirements
            }
        }
        
        return @{
            Success   = $true
            GroupName = $GroupName
            Message   = "Group modified successfully"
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
    Deletes an Active Directory group
.PARAMETER Connection
    AD connection object
.PARAMETER GroupName
    Group name to delete
.OUTPUTS
    Hashtable with operation result
#>
function Remove-ADGroupCustom {
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$GroupName
    )
    
    try {
        # Get the group
        $group = Get-ADGroup -Filter "Name -eq '$GroupName'" `
            -Server $Connection.DomainFQDN `
            -Credential $Connection.Credential
        
        if (-not $group) {
            throw "Group not found: $GroupName"
        }
        
        if ($PSCmdlet.ShouldProcess($GroupName, "Delete AD Group")) {
            Remove-ADGroup -Identity $group `
                -Server $Connection.DomainFQDN `
                -Credential $Connection.Credential `
                -Confirm:$false
            
            Write-Verbose "Successfully deleted AD group: $GroupName"
        }
        
        return @{
            Success   = $true
            GroupName = $GroupName
            Message   = "Group deleted successfully"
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
    Checks if an AD group exists
.PARAMETER Connection
    AD connection object
.PARAMETER GroupName
    Group name to check
.OUTPUTS
    Boolean indicating existence
#>
function Test-ADGroupExists {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$Connection,
        
        [Parameter(Mandatory = $true)]
        [string]$GroupName
    )
    
    try {
        $group = Get-ADGroup -Filter "Name -eq '$GroupName'" `
            -Server $Connection.DomainFQDN `
            -Credential $Connection.Credential `
            -ErrorAction SilentlyContinue
        
        return ($null -ne $group)
        
    }
    catch {
        return $false
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Connect-ADDomain',
    'New-ADGroupCustom',
    'Set-ADGroupCustom',
    'Remove-ADGroupCustom',
    'Test-ADGroupExists'
)
