#Requires -RunAsAdministrator

<#
.SYNOPSIS
    One-click CLI GUI script to generate Inventory Application-specific Reports.

.DESCRIPTION
    This script provides a ConsoleGuiTools interface to:
    - Select applications from filter-config-Inventory.json using Out-ConsoleGridView
    - Generate separate application-specific reports for each selected application
    - Save reports to the same location as the Optimized PDQ Reports
    - Automatically detect and use CSV files for purchase date enhancement

.NOTES
    Author: Generated for Inventory application reporting automation
    Date: 2025-10-06
    
    Required files in the same directory:
    - Generate-ApplicationSpecificReport.ps1 (required)
    - filter-config-Inventory.json (required for application selection)
    - *.csv files (optional - for purchase date enhancement)
    
    Required modules:
    - Microsoft.PowerShell.ConsoleGuiTools (install with: Install-Module Microsoft.PowerShell.ConsoleGuiTools)
#>

[CmdletBinding()]
param()

# Set error action preference
$ErrorActionPreference = "Stop"

# Function to ensure required modules are installed
function Ensure-RequiredModules {
    Write-Host "🔧 Checking required PowerShell modules..." -ForegroundColor Cyan
    
    $requiredModules = @(
        @{ Name = "Microsoft.PowerShell.ConsoleGuiTools"; Description = "Interactive console grid view" }
    )
    
    foreach ($module in $requiredModules) {
        $moduleInfo = Get-Module -ListAvailable -Name $module.Name -ErrorAction SilentlyContinue
        
        if (-not $moduleInfo) {
            Write-Host "   ⬇️ Installing missing module: $($module.Name)" -ForegroundColor Yellow
            Write-Host "      ($($module.Description))" -ForegroundColor Gray
            
            try {
                # Install module for current user to avoid system-wide changes
                Install-Module -Name $module.Name -Scope CurrentUser -Force -SkipPublisherCheck -ErrorAction Stop
                Write-Host "   ✅ Successfully installed $($module.Name)" -ForegroundColor Green
                
                # Import the module
                Import-Module -Name $module.Name -Force -ErrorAction Stop
                
            } catch {
                Write-Error "❌ Failed to install $($module.Name): $($_.Exception.Message)"
                Write-Host "   💡 Manual installation: Install-Module $($module.Name)" -ForegroundColor Yellow
                throw
            }
        } else {
            Write-Host "   ✅ Found: $($module.Name) v$($moduleInfo[0].Version)" -ForegroundColor Green
            # Import the module to ensure it's available
            Import-Module -Name $module.Name -Force -ErrorAction SilentlyContinue
        }
    }
    
    Write-Host "✅ All required modules are available" -ForegroundColor Green
}

# Load shared helper functions
. (Join-Path $PSScriptRoot "Helpers\ApplicationHelpers.ps1")

try {
    # Ensure required modules are installed
    Ensure-RequiredModules
    
    # Get the script directory
    $scriptDir = $PSScriptRoot
    Write-Host "🚀 Inventory Application-Specific Report Generator" -ForegroundColor Green
    Write-Host "📂 Running from: $scriptDir" -ForegroundColor Yellow

    # Define file paths
    $reportScript = Join-Path $scriptDir "Generate-ApplicationSpecificReport.ps1"
    $filterConfig = Join-Path $scriptDir "filter-config-Inventory.json"

    # Verify required files exist
    Write-Host "`n🔍 Checking required files..." -ForegroundColor Cyan

    if (-not (Test-Path $reportScript)) {
        Write-Error "❌ Generate-ApplicationSpecificReport.ps1 not found in $scriptDir"
        exit 1
    }
    Write-Host "✅ Found: Generate-ApplicationSpecificReport.ps1" -ForegroundColor Green

    if (-not (Test-Path $filterConfig)) {
        Write-Error "❌ filter-config-Inventory.json not found in $scriptDir"
        Write-Host "   This file is required to provide application selection options" -ForegroundColor Yellow
        exit 1
    }
    Write-Host "✅ Found: filter-config-Inventory.json" -ForegroundColor Green

    # Load filter configuration to get vendors for application discovery
    $jsonConfig = Get-Content $filterConfig -Raw | ConvertFrom-Json
    
    if (-not $jsonConfig.vendors -or $jsonConfig.vendors.Count -eq 0) {
        Write-Warning "⚠️ No vendors found in filter-config-Inventory.json"
        Write-Host "   The file should contain a 'vendors' array with vendor names/patterns" -ForegroundColor Yellow
        exit 1
    }

    Write-Host "✅ Loaded $($jsonConfig.vendors.Count) vendor filters from configuration" -ForegroundColor Green

    # Check for DeviceDataAPI module and configuration
    $moduleAvailable = $false
    $deviceDataConfigured = $false
    $refreshDeviceData = $false
    $legacyCSVPath = $null
    
    $modulePath = Join-Path $scriptDir "Modules\DeviceDataAPI.psm1"
    $configPath = Join-Path $scriptDir "Config\device-data-config.json"
    
    if (Test-Path $modulePath) {
        Write-Host "`n🔧 Detected DeviceDataAPI module" -ForegroundColor Cyan
        $moduleAvailable = $true
        
        if (Test-Path $configPath) {
            $deviceDataConfigured = $true
            Write-Host "✅ Device data integration is configured" -ForegroundColor Green
            
            # Check cache age
            Import-Module $modulePath -Force
            if (-not (Test-DeviceDataCacheAge)) {
                Write-Host "✅ Device data cache is up-to-date" -ForegroundColor Green
            } else {
                Write-Host "⚠️  Device data cache is stale or missing" -ForegroundColor Yellow
                $refresh = Read-Host "Would you like to refresh device data from N-Central and Dell APIs? (Y/N)"
                if ($refresh -match '^[Yy]') {
                    $refreshDeviceData = $true
                }
            }
        } else {
            Write-Host "⚠️  DeviceDataAPI module found but not configured" -ForegroundColor Yellow
            Write-Host "   Run Setup-DeviceData.ps1 to configure N-Central and Dell API integration" -ForegroundColor Yellow
            
            $setup = Read-Host "Would you like to run setup now? (Y/N)"
            if ($setup -match '^[Yy]') {
                $setupScript = Join-Path $scriptDir "Setup-DeviceData.ps1"
                if (Test-Path $setupScript) {
                    & $setupScript
                    if (Test-Path $configPath) {
                        $deviceDataConfigured = $true
                        Write-Host "✅ Setup completed successfully" -ForegroundColor Green
                    }
                } else {
                    Write-Host "❌ Setup-DeviceData.ps1 not found" -ForegroundColor Red
                }
            }
        }
    }
    
    # Fallback to legacy CSV mode if module not available or not configured
    if (-not $moduleAvailable -or -not $deviceDataConfigured) {
        Write-Host "`n📋 Checking for legacy CSV files..." -ForegroundColor Yellow
        
        $csvFiles = Get-ChildItem -Path $scriptDir -Filter "*.csv" -File
        
        if ($csvFiles.Count -gt 0) {
            Write-Host "⚠️  WARNING: Using legacy CSV mode" -ForegroundColor Yellow
            Write-Host "   Consider setting up DeviceDataAPI for automated device data" -ForegroundColor Yellow
            
            if ($csvFiles.Count -eq 1) {
                $csvFile = $csvFiles[0]
                Write-Host "📊 Found single CSV file: $($csvFile.Name)" -ForegroundColor Green
                $legacyCSVPath = $csvFile.FullName
            } else {
                Write-Host "📋 Found multiple CSV files:" -ForegroundColor Yellow
                for ($i = 0; $i -lt $csvFiles.Count; $i++) {
                    Write-Host "   [$($i + 1)] $($csvFiles[$i].Name)" -ForegroundColor White
                }
                Write-Host "   [0] Skip device data enhancement" -ForegroundColor Gray
                
                do {
                    $choice = Read-Host "Select a CSV file by number (0-$($csvFiles.Count))"
                    $choiceNum = 0
                    $validChoice = [int]::TryParse($choice, [ref]$choiceNum)
                } while (-not $validChoice -or $choiceNum -lt 0 -or $choiceNum -gt $csvFiles.Count)
                
                if ($choiceNum -gt 0) {
                    $selectedFile = $csvFiles[$choiceNum - 1]
                    Write-Host "   Selected: $($selectedFile.Name)" -ForegroundColor Green
                    $legacyCSVPath = $selectedFile.FullName
                }
            }
        } else {
            Write-Host "📋 No CSV files found - device data enhancement will be skipped" -ForegroundColor Yellow
        }
    }

    # Discover available applications
    $availableApps = Get-AvailableApplications -VendorFilters $jsonConfig.vendors

    if ($availableApps.Count -eq 0) {
        Write-Warning "❌ No applications found matching the vendor filters"
        Write-Host "   Check your filter-config-Inventory.json file and ensure vendors match your PDQ data" -ForegroundColor Yellow
        exit 1
    }

    # Display application selection interface using ConsoleGuiTools
    Write-Host "`n🖥️ Opening application selection interface..." -ForegroundColor Green
    Write-Host "   Found $($availableApps.Count) applications matching vendor filters" -ForegroundColor Cyan
    Write-Host "   Use the grid view to select applications (Ctrl+Click for multiple selection)" -ForegroundColor Yellow
    Write-Host "   Press Enter to confirm your selection or Escape to cancel" -ForegroundColor Yellow
    Write-Host ""

    # Create selection data with better formatting for the grid view
    $selectionData = $availableApps | ForEach-Object {
        [PSCustomObject]@{
            ApplicationName = $_.ApplicationName
            Publisher = $_.Publisher
            InstallCount = $_.InstallCount
            UniqueVersions = $_.UniqueVersions
            DisplayText = "$($_.ApplicationName) [$($_.Publisher)] - $($_.InstallCount) installs, $($_.UniqueVersions) versions"
        }
    }

    # Show the ConsoleGuiTools selection interface
    try {
        $selectedApps = $selectionData | Out-ConsoleGridView -Title "Inventory Application Report Generator - Select Applications" -OutputMode Multiple
        
        if (-not $selectedApps -or $selectedApps.Count -eq 0) {
            Write-Host "❌ No applications selected. Exiting." -ForegroundColor Yellow
            exit 0
        }
        
        Write-Host "✅ Selected $($selectedApps.Count) applications for report generation" -ForegroundColor Green
        
        # Show selected applications
        Write-Host "`n📋 Selected Applications:" -ForegroundColor Cyan
        $selectedApps | ForEach-Object { Write-Host "   • $($_.ApplicationName) [$($_.Publisher)]" -ForegroundColor White }
        
        # Confirm generation
        Write-Host ""
        $confirm = Read-Host "Generate reports for these $($selectedApps.Count) applications? This may take several minutes. (Y/N)"
        if ($confirm -notmatch '^[Yy]') {
            Write-Host "❌ Report generation cancelled by user" -ForegroundColor Yellow
            exit 0
        }
        
    } catch {
        Write-Error "❌ Application selection failed: $($_.Exception.Message)"
        Write-Host "   Make sure the Microsoft.PowerShell.ConsoleGuiTools module is installed" -ForegroundColor Yellow
        Write-Host "   Run: Install-Module Microsoft.PowerShell.ConsoleGuiTools" -ForegroundColor Yellow
        exit 1
    }

    # Set output path to parent Report directory
    $reportOutputPath = Split-Path $scriptDir -Parent
    
    Write-Host "`n⏳ Starting batch report generation..." -ForegroundColor Green
    Write-Host "📁 Reports will be saved to: $reportOutputPath" -ForegroundColor Cyan
    
    $successCount = 0
    $errorCount = 0
    $generatedReports = @()

    # Process each selected application
    for ($i = 0; $i -lt $selectedApps.Count; $i++) {
        $selectedApp = $selectedApps[$i]
        
        Write-Host "`n📱 Processing $($i + 1) of $($selectedApps.Count): $($selectedApp.ApplicationName)" -ForegroundColor Green
        Write-Progress -Activity "Generating Application Reports" -Status "Processing: $($selectedApp.ApplicationName)" -PercentComplete (($i / $selectedApps.Count) * 100)

        try {
            # Build parameters for the report script
            $params = @{
                ApplicationName = $selectedApp.ApplicationName
                OutputPath = $reportOutputPath
                ShowInBrowser = $false  # Don't open each report individually
                RecentDays = 90
                CompareWithAD = $true
            }
            
            # Add device data parameters based on mode
            if ($deviceDataConfigured) {
                if ($refreshDeviceData) {
                    $params.RefreshDeviceData = $true
                }
            } elseif ($legacyCSVPath) {
                $params.NCDeviceDetailsPath = $legacyCSVPath
            }
            
            # Run the application-specific report
            $reportPath = & $reportScript @params
            
            if ($reportPath -and (Test-Path $reportPath)) {
                $generatedReports += $reportPath
                $successCount++
                Write-Host "   ✅ Report generated successfully" -ForegroundColor Green
            } else {
                Write-Warning "   ⚠️ Report generation completed but file path not returned"
                $errorCount++
            }
            
        } catch {
            Write-Error "   ❌ Failed to generate report: $($_.Exception.Message)"
            $errorCount++
        }
    }
    
    # Clear progress bar
    Write-Progress -Activity "Generating Application Reports" -Completed

    # Show completion summary
    Write-Host "`n🎉 Batch report generation completed!" -ForegroundColor Green
    Write-Host "═══════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "📊 Generation Summary:" -ForegroundColor Cyan
    Write-Host "   ✅ Successfully generated: $successCount reports" -ForegroundColor Green
    if ($errorCount -gt 0) {
        Write-Host "   ❌ Failed: $errorCount reports" -ForegroundColor Red
    }
    Write-Host "   📁 Reports saved to: $reportOutputPath" -ForegroundColor Yellow
    
    if ($generatedReports.Count -gt 0) {
        Write-Host "`n📄 Generated Report Files:" -ForegroundColor Cyan
        $generatedReports | ForEach-Object { 
            $fileName = Split-Path $_ -Leaf
            Write-Host "   • $fileName" -ForegroundColor White 
        }
    }
    
    # Ask if user wants to open the reports folder
    Write-Host ""
    $openFolder = Read-Host "Would you like to open the reports folder? (Y/N)"
    if ($openFolder -match '^[Yy]') {
        Start-Process "explorer.exe" $reportOutputPath
    }

    Write-Host "`n✨ Application report generation process completed!" -ForegroundColor Green
    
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
    Write-Host "     - Microsoft.PowerShell.ConsoleGuiTools" -ForegroundColor Gray
    Write-Host "   • Ensure network access to PDQ database" -ForegroundColor White
    Write-Host "   • Verify all file paths are accessible" -ForegroundColor White
    Write-Host "   • Check filter-config-Inventory.json exists and has valid vendor entries" -ForegroundColor White
    
    Write-Host "`n📦 Module Installation Commands:" -ForegroundColor Magenta
    Write-Host "   Install-Module PdqStuff" -ForegroundColor Gray
    Write-Host "   Install-Module PSWriteHTML" -ForegroundColor Gray
    Write-Host "   Install-Module Microsoft.PowerShell.ConsoleGuiTools" -ForegroundColor Gray
    
    Write-Host "`n📞 Need Help? Check:" -ForegroundColor Magenta
    Write-Host "   • PDQ Inventory console for connectivity" -ForegroundColor White
    Write-Host "   • Windows Event Viewer for system errors" -ForegroundColor White
    Write-Host "   • PowerShell module installation status" -ForegroundColor White
    
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Red
} finally {
    Write-Host "`n⏸️  Press any key to exit..." -ForegroundColor Yellow -BackgroundColor DarkBlue
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
