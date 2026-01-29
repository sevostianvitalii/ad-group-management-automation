# Test script for AD Groups Management Automation
# Run this to validate all components before production use

[CmdletBinding()]
param()

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "AD Groups Automation - Test Suite" -ForegroundColor Cyan
Write-Host "========================================`n" -ForegroundColor Cyan

$testResults = @{
    Passed = 0
    Failed = 0
    Tests  = @()
}

function Test-Component {
    param(
        [string]$Name,
        [scriptblock]$TestScript
    )
    
    Write-Host "Testing: $Name..." -ForegroundColor Yellow
    
    try {
        & $TestScript
        Write-Host "✓ PASSED: $Name`n" -ForegroundColor Green
        $testResults.Passed++
        $testResults.Tests += @{ Name = $Name; Status = "PASSED"; Error = $null }
    }
    catch {
        Write-Host "✗ FAILED: $Name" -ForegroundColor Red
        Write-Host "  Error: $($_.Exception.Message)`n" -ForegroundColor Red
        $testResults.Failed++
        $testResults.Tests += @{ Name = $Name; Status = "FAILED"; Error = $_.Exception.Message }
    }
}

# Test 1: Module Loading
Test-Component -Name "Module Loading" -TestScript {
    Import-Module ./modules/Validator.psm1 -Force
    Import-Module ./modules/AuditLogger.psm1 -Force
    Import-Module ./modules/JiraClient.psm1 -Force
    Import-Module ./modules/ADOperations.psm1 -Force
    Import-Module ./modules/AzureADOperations.psm1 -Force
}

# Test 2: Configuration Files Exist
Test-Component -Name "Configuration Files" -TestScript {
    if (-not (Test-Path ./config/domains.yaml)) { throw "domains.yaml not found" }
    if (-not (Test-Path ./config/naming-rules.yaml)) { throw "naming-rules.yaml not found" }
    if (-not (Test-Path ./config/settings.yaml)) { throw "settings.yaml not found" }
}

# Test 3: Naming Convention Validation (On-Prem)
Test-Component -Name "Naming Validation (On-Prem)" -TestScript {
    $result = Test-NamingConvention -GroupName "TestGroup" -Platform "on_prem"
    if (-not $result.IsValid) { throw $result.ErrorMessage }
}

# Test 4: Naming Convention Validation (Azure)
Test-Component -Name "Naming Validation (Azure)" -TestScript {
    $result = Test-NamingConvention -GroupName "TestGroup" -Platform "azure"
    if (-not $result.IsValid) { throw $result.ErrorMessage }
}

# Test 5: Group Name Generation
Test-Component -Name "Group Name Generation" -TestScript {
    $name = Get-GeneratedGroupName -BaseName "TestGroup" -Platform "on_prem" -GroupType "Security"
    if ($name -ne "APP-TestGroup-SEC") { throw "Expected 'APP-TestGroup-SEC', got '$name'" }
    
    $azureName = Get-GeneratedGroupName -BaseName "TestGroup" -Platform "azure" -GroupType "M365 Group"
    if ($azureName -ne "AZ-TestGroup-M365") { throw "Expected 'AZ-TestGroup-M365', got '$azureName'" }
}

# Test 6: Ticket Data Validation
Test-Component -Name "Ticket Data Validation" -TestScript {
    $ticketData = @{
        Action       = "Create"
        Domain       = "domain1"
        GroupOwner   = "test@test.com"
        Description  = "Test group"
        GroupName    = "TestGroup"
        ADGroupType  = "Security"
        ADGroupScope = "Global"
    }
    
    $result = Test-TicketData -TicketData $ticketData
    if (-not $result.IsValid) { 
        throw "Missing fields: $($result.MissingFields -join ', ')"
    }
}

# Test 7: Audit Log Writing
Test-Component -Name "Audit Log Writing" -TestScript {
    Write-AuditLog -TicketId "TEST-001" `
        -Action "CREATE" `
        -Domain "test" `
        -GroupName "TEST-TestGroup-SEC" `
        -Status "SUCCESS" `
        -Engineer "test-user" `
        -Notes "Test log entry"
    
    $logs = Get-AuditLogs -TicketId "TEST-001"
    if ($logs.Count -eq 0) { throw "Audit log not written" }
}

# Test 8: Batch Data Parsing (JSON)
Test-Component -Name "Batch Data Parsing (JSON)" -TestScript {
    $json = @'
[
    {
        "name": "TestGroup1",
        "description": "Test 1",
        "owner": "test@test.com"
    }
]
'@
    
    $result = ConvertFrom-BatchData -BatchData $json -Format "JSON"
    if ($result.Count -eq 0) { throw "Failed to parse JSON batch data" }
}

# Test 9: Batch Data Parsing (CSV)
Test-Component -Name "Batch Data Parsing (CSV)" -TestScript {
    $csv = @'
GroupName,Description,Owner
TestGroup1,Test 1,test@test.com
TestGroup2,Test 2,test@test.com
'@
    
    $result = ConvertFrom-BatchData -BatchData $csv -Format "CSV"
    if ($result.Count -ne 2) { throw "Expected 2 groups, got $($result.Count)" }
}

# Test 10: Main Script Exists
Test-Component -Name "Main Script Exists" -TestScript {
    if (-not (Test-Path ./ADGroupManager.ps1)) { throw "ADGroupManager.ps1 not found" }
}

# Test 11: README Documentation
Test-Component -Name "Documentation" -TestScript {
    if (-not (Test-Path ./README.md)) { throw "README.md not found" }
    if (-not (Test-Path ./docs/JIRA_CONFIGURATION.md)) { throw "JIRA_CONFIGURATION.md not found" }
    if (-not (Test-Path ./docs/DEPLOYMENT_GUIDE.md)) { throw "DEPLOYMENT_GUIDE.md not found" }
}

# Summary Report
Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "TEST SUMMARY" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "Total Tests: $($testResults.Passed + $testResults.Failed)" -ForegroundColor White
Write-Host "Passed: $($testResults.Passed)" -ForegroundColor Green
Write-Host "Failed: $($testResults.Failed)" -ForegroundColor $(if ($testResults.Failed -gt 0) { 'Red' } else { 'Green' })
Write-Host "========================================`n" -ForegroundColor Cyan

if ($testResults.Failed -gt 0) {
    Write-Host "Failed Tests:" -ForegroundColor Red
    $testResults.Tests | Where-Object { $_.Status -eq "FAILED" } | ForEach-Object {
        Write-Host "  - $($_.Name): $($_.Error)" -ForegroundColor Red
    }
    Write-Host ""
    exit 1
}
else {
    Write-Host "All tests passed! ✓" -ForegroundColor Green
    Write-Host "System is ready for deployment.`n" -ForegroundColor Green
    exit 0
}
