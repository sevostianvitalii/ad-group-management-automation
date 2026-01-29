<#
.SYNOPSIS
    Security utility functions for AD Groups Management Automation
.DESCRIPTION
    Provides security-focused helper functions including error sanitization,
    input validation, and rate limiting
#>

<#
.SYNOPSIS
    Sanitizes error messages before posting to external systems (Jira)
.PARAMETER ErrorMessage
    Raw error message that may contain sensitive information
.OUTPUTS
    Sanitized error message safe for external display
#>
function Get-SafeErrorMessage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ErrorMessage
    )
    
    $safe = $ErrorMessage
    
    # Remove potential passwords, tokens, secrets
    $safe = $safe -replace '(password|token|secret|apikey)[=:\s]+\S+', '$1=***'
    
    # Redact distinguished names (AD paths)
    $safe = $safe -replace 'CN=.*?,DC=', 'CN=***,DC='
    
    # Redact IP addresses
    $safe = $safe -replace '\b\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}\b', '***.***.***.**'
    
    # Redact UPN domains (keep username)
    $safe = $safe -replace '(@)[a-zA-Z0-9.-]+\.(com|net|org)', '$1***.**'
    
    # Redact file paths
    $safe = $safe -replace '[C-Z]:\\[^\s]+', '***\***'
    
    # Generic error messages for common AD errors
    if ($safe -match 'Access.*denied') {
        $safe = "Permission denied. Please contact your administrator."
    }
    elseif ($safe -match 'cannot find.*object') {
        $safe = "The requested object was not found."
    }
    elseif ($safe -match 'already exists') {
        $safe = "The group already exists in the target domain."
    }
    
    return $safe
}

<#
.SYNOPSIS
    Validates batch operation size limits
.PARAMETER BatchData
    Batch data to validate
.PARAMETER MaxSize
    Maximum allowed size in bytes (default: 1MB)
.PARAMETER MaxCount
    Maximum number of groups allowed (default: 100)
.OUTPUTS
    Hashtable with validation result
#>
function Test-BatchSizeLimits {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BatchData,
        
        [Parameter(Mandatory = $false)]
        [int]$MaxSize = 1048576,  # 1MB
        
        [Parameter(Mandatory = $false)]
        [int]$MaxCount = 100
    )
    
    $result = @{
        IsValid      = $true
        ErrorMessage = ""
    }
    
    # Check size
    $sizeBytes = [System.Text.Encoding]::UTF8.GetByteCount($BatchData)
    if ($sizeBytes -gt $MaxSize) {
        $sizeMB = [Math]::Round($sizeBytes / 1MB, 2)
        $maxMB = [Math]::Round($MaxSize / 1MB, 2)
        $result.IsValid = $false
        $result.ErrorMessage = "Batch data size ($sizeMB MB) exceeds maximum allowed ($maxMB MB)"
        return $result
    }
    
    # Estimate count (rough check before parsing)
    $lineCount = ($BatchData -split "`n").Count
    if ($lineCount -gt ($MaxCount + 10)) {
        # +10 for headers and extra whitespace
        $result.IsValid = $false
        $result.ErrorMessage = "Batch appears to contain more than $MaxCount groups"
        return $result
    }
    
    return $result
}

<#
.SYNOPSIS
    Rate limiter for API calls (Jira, Azure AD)
.PARAMETER CallerId
    Identifier for the API being called (e.g., 'Jira', 'AzureAD')
.PARAMETER MaxCallsPerMinute
    Maximum calls allowed per minute (default: 60)
#>
function Invoke-RateLimitCheck {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CallerId,
        
        [Parameter(Mandatory = $false)]
        [int]$MaxCallsPerMinute = 60
    )
    
    # Initialize rate tracking if not exists
    if (-not $script:RateLimitTracking) {
        $script:RateLimitTracking = @{}
    }
    
    if (-not $script:RateLimitTracking.ContainsKey($CallerId)) {
        $script:RateLimitTracking[$CallerId] = @{
            Calls     = @()
            LastReset = Get-Date
        }
    }
    
    $tracker = $script:RateLimitTracking[$CallerId]
    $now = Get-Date
    
    # Remove calls older than 1 minute
    $tracker.Calls = $tracker.Calls | Where-Object { ($now - $_).TotalSeconds -lt 60 }
    
    # Check if we've hit the limit
    if ($tracker.Calls.Count -ge $MaxCallsPerMinute) {
        $oldestCall = $tracker.Calls[0]
        $waitSeconds = [Math]::Ceiling(60 - ($now - $oldestCall).TotalSeconds)
        
        Write-Warning "Rate limit reached for $CallerId. Waiting $waitSeconds seconds..."
        Start-Sleep -Seconds $waitSeconds
        
        # Clear old calls after waiting
        $tracker.Calls = @()
    }
    
    # Record this call
    $tracker.Calls += $now
}

<#
.SYNOPSIS
    Validates Azure AD connection has required scopes
.PARAMETER RequiredScopes
    Array of scope names required
.OUTPUTS
    Hashtable with validation result
#>
function Test-AzureADScopes {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$RequiredScopes
    )
    
    $result = @{
        IsValid       = $true
        MissingScopes = @()
        ErrorMessage  = ""
    }
    
    try {
        $context = Get-MgContext
        
        if (-not $context) {
            $result.IsValid = $false
            $result.ErrorMessage = "Not connected to Azure AD (Microsoft Graph)"
            return $result
        }
        
        $currentScopes = $context.Scopes
        $result.MissingScopes = $RequiredScopes | Where-Object { $_ -notin $currentScopes }
        
        if ($result.MissingScopes.Count -gt 0) {
            $result.IsValid = $false
            $result.ErrorMessage = "Missing required Azure AD permissions: $($result.MissingScopes -join ', ')"
        }
        
    }
    catch {
        $result.IsValid = $false
        $result.ErrorMessage = "Failed to check Azure AD scopes: $($_.Exception.Message)"
    }
    
    return $result
}

<#
.SYNOPSIS
    Checks PowerShell execution policy
.OUTPUTS
    Warning if execution policy may block scripts
#>
function Test-ExecutionPolicy {
    [CmdletBinding()]
    param()
    
    $policy = Get-ExecutionPolicy
    
    $restrictivePolicies = @('Restricted', 'AllSigned')
    
    if ($policy -in $restrictivePolicies) {
        Write-Warning @"
Execution policy is set to '$policy'.
This may prevent the script from running properly.

To allow script execution, run one of these commands as Administrator:
  Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
  Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope LocalMachine

For production environments, consider:
  Set-ExecutionPolicy -ExecutionPolicy AllSigned -Scope LocalMachine
  (requires code signing of PowerShell scripts)
"@
        return $false
    }
    
    return $true
}

<#
.SYNOPSIS
    Enforces TLS 1.2 or higher for secure communications
#>
function Enable-SecureTLS {
    [CmdletBinding()]
    param()
    
    try {
        # Enable TLS 1.2 and 1.3
        [Net.ServicePointManager]::SecurityProtocol = `
            [Net.SecurityProtocolType]::Tls12 -bor `
            [Net.SecurityProtocolType]::Tls13
        
        Write-Verbose "Enforced TLS 1.2+ for secure communications"
        
    }
    catch {
        Write-Warning "Failed to set TLS protocol: $($_.Exception.Message)"
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Get-SafeErrorMessage',
    'Test-BatchSizeLimits',
    'Invoke-RateLimitCheck',
    'Test-AzureADScopes',
    'Test-ExecutionPolicy',
    'Enable-SecureTLS'
)
