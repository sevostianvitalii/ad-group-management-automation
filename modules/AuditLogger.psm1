<#
.SYNOPSIS
    Audit logging module for AD Groups Management Automation
.DESCRIPTION
    Provides compliance-grade audit logging with 1-year retention
#>

$AUDIT_LOG_FORMAT = "text"  # Plain text, tab-delimited
$RETENTION_DAYS = 365       # 1 year retention for compliance

<#
.SYNOPSIS
    Writes an audit log entry for an operation
.PARAMETER TicketId
    Jira ticket ID
.PARAMETER Action
    Operation type: CREATE, MODIFY, DELETE
.PARAMETER Domain
    Target domain identifier
.PARAMETER GroupName
    Full group name (with prefix-suffix)
.PARAMETER Status
    Operation status: SUCCESS, FAILED, SKIPPED
.PARAMETER Engineer
    Username of engineer who performed the operation
.PARAMETER Notes
    Additional notes or error messages
.PARAMETER LogPath
    Path to audit log directory (default: ./logs)
#>
function Write-AuditLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)]
        [string]$TicketId,
        
        [Parameter(Mandatory=$true)]
        [ValidateSet('CREATE', 'MODIFY', 'DELETE')]
        [string]$Action,
        
        [Parameter(Mandatory=$true)]
        [string]$Domain,
        
        [Parameter(Mandatory=$true)]
        [string]$GroupName,
        
        [Parameter(Mandatory=$true)]
        [ValidateSet('SUCCESS', 'FAILED', 'SKIPPED')]
        [string]$Status,
        
        [Parameter(Mandatory=$true)]
        [string]$Engineer,
        
        [Parameter(Mandatory=$false)]
        [string]$Notes = "-",
        
        [Parameter(Mandatory=$false)]
        [string]$LogPath = "./logs"
    )
    
    try {
        # Ensure log directory exists
        if (-not (Test-Path $LogPath)) {
            New-Item -ItemType Directory -Path $LogPath -Force | Out-Null
        }
        
        # Generate log filename (one file per month for manageability)
        $timestamp = Get-Date
        $logFileName = "audit_$($timestamp.ToString('yyyy-MM')).log"
        $logFilePath = Join-Path $LogPath $logFileName
        
        # Format log entry: [Timestamp] | TicketID | Action | Domain | GroupName | Status | Engineer | Notes
        $logEntry = "[{0}] | {1} | {2} | {3} | {4} | {5} | {6} | {7}" -f `
            $timestamp.ToString('yyyy-MM-dd HH:mm:ss'),
            $TicketId,
            $Action,
            $Domain,
            $GroupName,
            $Status,
            $Engineer,
            $Notes
        
        # Append to log file
        Add-Content -Path $logFilePath -Value $logEntry
        
        Write-Verbose "Audit log entry written: $logEntry"
        
    } catch {
        Write-Error "Failed to write audit log: $($_.Exception.Message)"
        # Non-fatal: continue operation even if logging fails
    }
}

<#
.SYNOPSIS
    Retrieves audit log entries based on filter criteria
.PARAMETER LogPath
    Path to audit log directory
.PARAMETER TicketId
    Filter by specific ticket ID
.PARAMETER Engineer
    Filter by engineer username
.PARAMETER StartDate
    Filter entries from this date onwards
.PARAMETER EndDate
    Filter entries up to this date
.OUTPUTS
    Array of hashtables containing parsed log entries
#>
function Get-AuditLogs {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$false)]
        [string]$LogPath = "./logs",
        
        [Parameter(Mandatory=$false)]
        [string]$TicketId,
        
        [Parameter(Mandatory=$false)]
        [string]$Engineer,
        
        [Parameter(Mandatory=$false)]
        [datetime]$StartDate,
        
        [Parameter(Mandatory=$false)]
        [datetime]$EndDate
    )
    
    try {
        if (-not (Test-Path $LogPath)) {
            Write-Warning "Audit log directory not found: $LogPath"
            return @()
        }
        
        # Get all log files
        $logFiles = Get-ChildItem -Path $LogPath -Filter "audit_*.log"
        
        $allEntries = @()
        
        foreach ($logFile in $logFiles) {
            $content = Get-Content $logFile.FullName
            
            foreach ($line in $content) {
                # Parse log entry
                if ($line -match '^\[(.+?)\] \| (.+?) \| (.+?) \| (.+?) \| (.+?) \| (.+?) \| (.+?) \| (.+)$') {
                    $entry = @{
                        Timestamp = [datetime]::Parse($Matches[1])
                        TicketId = $Matches[2]
                        Action = $Matches[3]
                        Domain = $Matches[4]
                        GroupName = $Matches[5]
                        Status = $Matches[6]
                        Engineer = $Matches[7]
                        Notes = $Matches[8]
                    }
                    
                    # Apply filters
                    $include = $true
                    
                    if ($TicketId -and $entry.TicketId -ne $TicketId) {
                        $include = $false
                    }
                    
                    if ($Engineer -and $entry.Engineer -ne $Engineer) {
                        $include = $false
                    }
                    
                    if ($StartDate -and $entry.Timestamp -lt $StartDate) {
                        $include = $false
                    }
                    
                    if ($EndDate -and $entry.Timestamp -gt $EndDate) {
                        $include = $false
                    }
                    
                    if ($include) {
                        $allEntries += $entry
                    }
                }
            }
        }
        
        return $allEntries | Sort-Object -Property Timestamp -Descending
        
    } catch {
        Write-Error "Failed to retrieve audit logs: $($_.Exception.Message)"
        return @()
    }
}

<#
.SYNOPSIS
    Cleans up old audit logs beyond retention period
.PARAMETER LogPath
    Path to audit log directory
.PARAMETER RetentionDays
    Number of days to retain logs (default: 365)
#>
function Remove-OldAuditLogs {
    [CmdletBinding(SupportsShouldProcess=$true)]
    param(
        [Parameter(Mandatory=$false)]
        [string]$LogPath = "./logs",
        
        [Parameter(Mandatory=$false)]
        [int]$RetentionDays = 365
    )
    
    try {
        if (-not (Test-Path $LogPath)) {
            Write-Warning "Audit log directory not found: $LogPath"
            return
        }
        
        $cutoffDate = (Get-Date).AddDays(-$RetentionDays)
        $logFiles = Get-ChildItem -Path $LogPath -Filter "audit_*.log"
        
        foreach ($logFile in $logFiles) {
            if ($logFile.LastWriteTime -lt $cutoffDate) {
                if ($PSCmdlet.ShouldProcess($logFile.FullName, "Remove old audit log")) {
                    Remove-Item $logFile.FullName -Force
                    Write-Verbose "Removed old audit log: $($logFile.Name)"
                }
            }
        }
        
    } catch {
        Write-Error "Failed to clean up old audit logs: $($_.Exception.Message)"
    }
}

# Export module functions
Export-ModuleMember -Function @(
    'Write-AuditLog',
    'Get-AuditLogs',
    'Remove-OldAuditLogs'
)
