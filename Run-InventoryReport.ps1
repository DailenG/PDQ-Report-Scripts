#Requires -RunAsAdministrator

<#
.SYNOPSIS
    One-click script to generate Inventory PDQ Inventory Report with N-Central and Dell warranty data.

.DESCRIPTION
    This script runs the Generate-OptimizedPDQReport.ps1 with predefined parameters for Inventory:
    - Uses filter-config-Inventory.json for application/vendor filtering
    - Automatically retrieves device data from N-Central and Dell APIs
    - Checks cache age and offers to refresh if stale
    - Automatically opens the report in the browser
    
.NOTES
    Author: Generated for Inventory reporting automation
    Updated: 2026-02-06
    
    Required files in the same directory:
    - Generate-OptimizedPDQReport.ps1 (required)
    - Modules\DeviceDataAPI.psm1 (required for device data)
    - filter-config-Inventory.json (optional)
    
    First time setup:
    - Run .\Setup-DeviceData.ps1 to configure N-Central and Dell APIs
#>

[CmdletBinding()]
param()

# Set error action preference
$ErrorActionPreference = "Stop"

try {
    # Get the script directory
    $scriptDir = $PSScriptRoot
    Write-Host "🚀 Inventory PDQ Inventory Report Generator" -ForegroundColor Green
    Write-Host "📂 Running from: $scriptDir" -ForegroundColor Yellow
    Write-Host ""

    # Define file paths
    $reportScript = Join-Path $scriptDir "Generate-OptimizedPDQReport.ps1"
    $filterConfig = Join-Path $scriptDir "filter-config-Inventory.json"
    $deviceDataModule = Join-Path $scriptDir "Modules\DeviceDataAPI.psm1"

    # Verify required files exist
    Write-Host "🔍 Checking required files..." -ForegroundColor Cyan

    if (-not (Test-Path $reportScript)) {
        Write-Error "❌ Generate-OptimizedPDQReport.ps1 not found in $scriptDir"
        exit 1
    }
    Write-Host "✅ Found: Generate-OptimizedPDQReport.ps1" -ForegroundColor Green

    if (-not (Test-Path $filterConfig)) {
        Write-Warning "⚠️  Filter config not found: $filterConfig"
        Write-Host "   Report will run without application filtering" -ForegroundColor Yellow
        $filterConfig = ""
    } else {
        Write-Host "✅ Found: filter-config-Inventory.json" -ForegroundColor Green
    }

    # Check for device data configuration
    $refreshCache = $false
    if (Test-Path $deviceDataModule) {
        Import-Module $deviceDataModule -Force
        $config = Get-DeviceDataConfig
        
        if ($config) {
            Write-Host "✅ Device data configured (N-Central + Dell warranty)" -ForegroundColor Green
            
            # Check cache age
            $cacheStale = Test-DeviceDataCacheAge
            if ($cacheStale) {
                Write-Host "⚠️  Device data cache is stale or missing" -ForegroundColor Yellow
                $response = Read-Host "Would you like to refresh the cache now? (Y/n)"
                if ($response -notlike "n*") {
                    $refreshCache = $true
                }
            } else {
                Write-Host "ℹ️  Device data cache is fresh" -ForegroundColor Cyan
            }
        } else {
            Write-Host "ℹ️  Device data not configured" -ForegroundColor Yellow
            Write-Host "   Run .\Setup-DeviceData.ps1 to configure N-Central and Dell APIs" -ForegroundColor Gray
        }
    } else {
        Write-Host "ℹ️  DeviceDataAPI module not found - skipping device data enhancement" -ForegroundColor Yellow
    }

    Write-Host ""
    Write-Host "🎯 Report Configuration:" -ForegroundColor Cyan
    Write-Host "   📄 Generator: Generate-OptimizedPDQReport.ps1" -ForegroundColor White
    Write-Host "   📁 Output: $(Split-Path $scriptDir -Parent)" -ForegroundColor White
    if ($filterConfig) {
        Write-Host "   🔧 Filters: filter-config-Inventory.json" -ForegroundColor White
    }
    Write-Host "   🌐 Auto-open: Yes" -ForegroundColor White
    Write-Host "   🖥️  AD Comparison: Yes" -ForegroundColor White
    Write-Host ""

    Write-Host "⏳ Starting report generation..." -ForegroundColor Green
    Write-Host ""

    # Set output path to parent Report directory
    $reportOutputPath = Split-Path $scriptDir -Parent
    
    # Build the parameters dynamically
    $params = @{
        ShowInBrowser = $true
        OutputPath = $reportOutputPath
        CompareWithAD = $true
        RefreshDeviceData = $refreshCache
    }
    
    if ($filterConfig) {
        $params.FilterConfigFile = $filterConfig
    }
    
    # Run the report script with splatting
    & $reportScript @params
    
    Write-Host "`n🎉 Report generation completed successfully!" -ForegroundColor Green
    Write-Host "📊 The report should have opened automatically in your browser." -ForegroundColor Yellow

    Write-Host "`n✨ Script execution completed successfully!" -ForegroundColor Green
    
} catch {
    Write-Host "`n💥 CRITICAL ERROR OCCURRED" -ForegroundColor Red -BackgroundColor White
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Red
    Write-Host "Error Details:" -ForegroundColor Yellow
    Write-Host $_.Exception.Message -ForegroundColor Red
    
    if ($_.ScriptStackTrace) {
        Write-Host "`nStack Trace:" -ForegroundColor Yellow
        Write-Host $_.ScriptStackTrace -ForegroundColor Gray
    }
    
    if ($_.InvocationInfo) {
        Write-Host "`nError Location:" -ForegroundColor Yellow
        Write-Host "Line $($_.InvocationInfo.ScriptLineNumber): $($_.InvocationInfo.Line.Trim())" -ForegroundColor Gray
    }
    
    Write-Host "`n🔧 Common Solutions:" -ForegroundColor Cyan
    Write-Host "   • Ensure you're running as Administrator" -ForegroundColor White
    Write-Host "   • Verify PDQ Inventory is accessible and running" -ForegroundColor White
    Write-Host "   • Check that required PowerShell modules are installed:" -ForegroundColor White
    Write-Host "     - PdqStuff" -ForegroundColor Gray
    Write-Host "     - PSWriteHTML" -ForegroundColor Gray
    Write-Host "   • Ensure network access to PDQ database" -ForegroundColor White
    Write-Host "   • Verify all file paths are accessible" -ForegroundColor White
    
    Write-Host "`n📞 Need Help? Check:" -ForegroundColor Magenta
    Write-Host "   • PDQ Inventory console for connectivity" -ForegroundColor White
    Write-Host "   • Windows Event Viewer for system errors" -ForegroundColor White
    Write-Host "   • PowerShell module installation status" -ForegroundColor White
    
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Red
} finally {
    Write-Host "`n⏸️  Press any key to exit..." -ForegroundColor Yellow -BackgroundColor DarkBlue
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
