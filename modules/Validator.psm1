<#
.SYNOPSIS
    Validator module for AD Groups Management Automation
.DESCRIPTION
    Provides validation functions for naming conventions, ticket data, and batch operations
#>

# Import required modules for YAML parsing
function Import-YamlConfig {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ConfigPath
    )
    
    if (-not (Test-Path $ConfigPath)) {
        throw "Configuration file not found: $ConfigPath"
    }
    
    # Simple YAML parser for our config structure
    $content = Get-Content $ConfigPath -Raw
    return ConvertFrom-Yaml -Yaml $content
}

function ConvertFrom-Yaml {
    param([string]$Yaml)
    # Using PowerShell-Yaml module if available, otherwise fallback to JSON
    if (Get-Module -ListAvailable -Name powershell-yaml) {
        Import-Module powershell-yaml
        return ConvertFrom-Yaml $Yaml
    }
    else {
        # Fallback: Convert YAML to hashtable manually (simplified)
        Write-Warning "PowerShell-Yaml module not found. Using simplified YAML parser."
        # For MVP, we'll use a simple parser
        return @{}
    }
}

<#
.SYNOPSIS
    Validates group name against naming convention rules
.PARAMETER GroupName
    Base group name (without prefix/suffix)
.PARAMETER Platform
    Target platform: 'on_prem' or 'azure'
.PARAMETER NamingRulesPath
    Path to naming-rules.yaml configuration file
.OUTPUTS
    Hashtable with IsValid (bool) and ErrorMessage (string) keys
#>
function Test-NamingConvention {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$GroupName,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('on_prem', 'azure')]
        [string]$Platform,
        
        [Parameter(Mandatory = $false)]
        [string]$NamingRulesPath = "./config/naming-rules.yaml"
    )
    
    try {
        # Load naming rules (for now, using hardcoded rules - YAML parsing TBD)
        $minLength = 2
        $maxLength = 50
        $allowedCharsPattern = "^[A-Za-z0-9-_]+$"
        
        # Validate length
        if ($GroupName.Length -lt $minLength) {
            return @{
                IsValid      = $false
                ErrorMessage = "Group name too short. Minimum length: $minLength characters."
            }
        }
        
        if ($GroupName.Length -gt $maxLength) {
            return @{
                IsValid      = $false
                ErrorMessage = "Group name too long. Maximum length: $maxLength characters."
            }
        }
        
        # Validate allowed characters
        if ($GroupName -notmatch $allowedCharsPattern) {
            return @{
                IsValid      = $false
                ErrorMessage = "Group name contains invalid characters. Allowed: A-Z, a-z, 0-9, -, _"
            }
        }
        
        return @{
            IsValid      = $true
            ErrorMessage = ""
        }
        
    }
    catch {
        return @{
            IsValid      = $false
            ErrorMessage = "Validation error: $($_.Exception.Message)"
        }
    }
}

<#
.SYNOPSIS
    Generates full group name with prefix and suffix
.PARAMETER BaseName
    Base group name provided by user
.PARAMETER Platform
    Target platform: 'on_prem' or 'azure'
.PARAMETER GroupType
    For on-prem: 'Security' or 'Distribution'
    For Azure: 'Security Group', 'M365 Group', or 'Distribution List'
.OUTPUTS
    Full group name: {prefix}-{BaseName}-{suffix}
#>
function Get-GeneratedGroupName {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BaseName,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('on_prem', 'azure')]
        [string]$Platform,
        
        [Parameter(Mandatory = $true)]
        [string]$GroupType
    )
    
    # Determine prefix based on platform
    $prefix = if ($Platform -eq 'azure') { 'AZ' } else { 'APP' }
    
    # Determine suffix based on group type
    $suffix = switch ($GroupType) {
        'Security' { 'SEC' }
        'Distribution' { 'DL' }
        'Security Group' { 'SEC' }
        'M365 Group' { 'M365' }
        'Distribution List' { 'DL' }
        default { 'GRP' }
    }
    
    return "$prefix-$BaseName-$suffix"
}

<#
.SYNOPSIS
    Validates required ticket data fields
.PARAMETER TicketData
    Hashtable containing ticket fields
.OUTPUTS
    Hashtable with IsValid (bool) and MissingFields (array) keys
#>
function Test-TicketData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$TicketData
    )
    
    $requiredFields = @('Action', 'Domain', 'GroupOwner', 'Description', 'GroupName')
    $missingFields = @()
    
    foreach ($field in $requiredFields) {
        if (-not $TicketData.ContainsKey($field) -or [string]::IsNullOrWhiteSpace($TicketData[$field])) {
            $missingFields += $field
        }
    }
    
    # Conditional validation based on domain
    if ($TicketData['Domain'] -ne 'azure') {
        # On-prem AD requires GroupType and GroupScope
        if (-not $TicketData.ContainsKey('ADGroupType') -or [string]::IsNullOrWhiteSpace($TicketData['ADGroupType'])) {
            $missingFields += 'ADGroupType'
        }
        if (-not $TicketData.ContainsKey('ADGroupScope') -or [string]::IsNullOrWhiteSpace($TicketData['ADGroupScope'])) {
            $missingFields += 'ADGroupScope'
        }
    }
    elseif ($TicketData['Domain'] -eq 'azure') {
        # Azure requires AzureGroupType
        if (-not $TicketData.ContainsKey('AzureGroupType') -or [string]::IsNullOrWhiteSpace($TicketData['AzureGroupType'])) {
            $missingFields += 'AzureGroupType'
        }
    }
    
    # Modify operation requires additional fields
    if ($TicketData['Action'] -eq 'Modify') {
        if (-not $TicketData.ContainsKey('ModifyAction') -or [string]::IsNullOrWhiteSpace($TicketData['ModifyAction'])) {
            $missingFields += 'ModifyAction'
        }
        if (-not $TicketData.ContainsKey('ModifyDetails') -or [string]::IsNullOrWhiteSpace($TicketData['ModifyDetails'])) {
            $missingFields += 'ModifyDetails'
        }
    }
    
    return @{
        IsValid       = ($missingFields.Count -eq 0)
        MissingFields = $missingFields
    }
}

<#
.SYNOPSIS
    Parses batch data from CSV or JSON format
.PARAMETER BatchData
    String containing CSV or JSON data
.PARAMETER Format
    Data format: 'CSV' or 'JSON'
.OUTPUTS
    Array of hashtables, each representing a group to create
#>
function ConvertFrom-BatchData {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BatchData,
        
        [Parameter(Mandatory = $true)]
        [ValidateSet('CSV', 'JSON')]
        [string]$Format,
        
        [Parameter(Mandatory = $false)]
        [int]$MaxSize = 1048576,  # 1MB default
        
        [Parameter(Mandatory = $false)]
        [int]$MaxCount = 100  # Max 100 groups
    )
    
    try {
        # Validate batch size limits
        $sizeCheck = Test-BatchSizeLimits -BatchData $BatchData -MaxSize $MaxSize -MaxCount $MaxCount
        if (-not $sizeCheck.IsValid) {
            throw $sizeCheck.ErrorMessage
        }
        if ($Format -eq 'JSON') {
            # Parse JSON
            $groups = ConvertFrom-Json $BatchData -ErrorAction Stop
            
            # Validate structure
            if (-not $groups -or $groups.Count -eq 0) {
                throw "JSON data is empty or invalid"
            }
            
            # Validate count
            if ($groups.Count -gt $MaxCount) {
                throw "Batch contains $($groups.Count) groups, maximum is $MaxCount"
            }
            
            # Validate each group has minimum required fields
            for ($i = 0; $i -lt $groups.Count; $i++) {
                $group = $groups[$i]
                if (-not $group.PSObject.Properties['name'] -and -not $group.PSObject.Properties['GroupName']) {
                    throw "Group at index $i missing required 'name' or 'GroupName' field"
                }
            }
            
            return $groups
            
        }
        elseif ($Format -eq 'CSV') {
            # Parse CSV
            $csvData = $BatchData | ConvertFrom-Csv -ErrorAction Stop
            
            # Validate structure
            if (-not $csvData -or $csvData.Count -eq 0) {
                throw "CSV data is empty or invalid"
            }
            
            # Validate count
            if ($csvData.Count -gt $MaxCount) {
                throw "Batch contains $($csvData.Count) groups, maximum is $MaxCount"
            }
            
            # Check for required column
            $firstGroup = $csvData[0]
            if (-not $firstGroup.PSObject.Properties['GroupName'] -and -not $firstGroup.PSObject.Properties['name']) {
                throw "CSV missing required 'GroupName' or 'name' column"
            }
            
            return $csvData
        }
        
    }
    catch {
        throw "Failed to parse batch data: $($_.Exception.Message)"
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Test-NamingConvention',
    'Get-GeneratedGroupName',
    'Test-TicketData',
    'ConvertFrom-BatchData'
)
