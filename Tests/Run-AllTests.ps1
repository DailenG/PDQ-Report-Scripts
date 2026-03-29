<#
.SYNOPSIS
    Runs the complete PDQ-Report-Scripts Pester test suite.

.DESCRIPTION
    Entry point for all tests. Requires Pester v5.x.
    Install: Install-Module Pester -MinimumVersion 5.0 -Force -Scope CurrentUser

.EXAMPLE
    .\Tests\Run-AllTests.ps1
    Runs all tests with Detailed output.

.EXAMPLE
    .\Tests\Run-AllTests.ps1 -Tag 'Unit'
    Runs only tests tagged 'Unit'.

.EXAMPLE
    .\Tests\Run-AllTests.ps1 -OutputFormat NUnitXml -OutputFile TestResults.xml
    Runs all tests and writes NUnit-compatible results (for CI integration).
#>
[CmdletBinding()]
param(
    [string[]]$Tag,
    [string]$OutputFormat,
    [string]$OutputFile
)

$requiredPesterVersion = [version]'5.0.0'
$pester = Get-Module -ListAvailable -Name Pester |
    Sort-Object Version -Descending |
    Select-Object -First 1

if (-not $pester -or $pester.Version -lt $requiredPesterVersion) {
    Write-Error "Pester v5.0+ is required. Install with: Install-Module Pester -MinimumVersion 5.0 -Force -Scope CurrentUser"
    exit 1
}

Import-Module Pester -MinimumVersion 5.0 -Force

$config = New-PesterConfiguration

$config.Run.Path              = $PSScriptRoot
$config.Output.Verbosity      = 'Detailed'
$config.Run.PassThru          = $true
$config.TestResult.Enabled    = $false

if ($Tag) {
    $config.Filter.Tag = $Tag
}

if ($OutputFormat -and $OutputFile) {
    $config.TestResult.Enabled      = $true
    $config.TestResult.OutputFormat = $OutputFormat
    $config.TestResult.OutputPath   = $OutputFile
}

$results = Invoke-Pester -Configuration $config

Write-Host ""
Write-Host "═══════════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  Test Results Summary" -ForegroundColor Cyan
Write-Host "═══════════════════════════════════════════════" -ForegroundColor Cyan
Write-Host "  Passed:  $($results.PassedCount)" -ForegroundColor Green
Write-Host "  Failed:  $($results.FailedCount)" -ForegroundColor $(if ($results.FailedCount -gt 0) { 'Red' } else { 'Green' })
Write-Host "  Skipped: $($results.SkippedCount)" -ForegroundColor Yellow
Write-Host "  Total:   $($results.TotalCount)" -ForegroundColor White
Write-Host "═══════════════════════════════════════════════" -ForegroundColor Cyan

if ($results.FailedCount -gt 0) {
    exit 1
}
