#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Interactive CLI GUI script to select applications from all PDQ Inventory machines and prepare script blocks.

.DESCRIPTION
    This script provides a ConsoleGuiTools interface to:
    - Select applications from ALL applications in PDQ Inventory using Out-ConsoleGridView
    - Select specific version(s) of the application using Out-ConsoleGridView
    - Enter a custom PowerShell script block to review
    - Display target computers and prepared script block

.NOTES
    Author: Generated for application script execution automation
    Date: 2025-11-10
    
    Required modules:
    - Microsoft.PowerShell.ConsoleGuiTools (install with: Install-Module Microsoft.PowerShell.ConsoleGuiTools)
    - PdqStuff (for PDQ Inventory access)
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
        @{ Name = "PdqStuff"; Description = "PDQ Inventory access" }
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

# Load shared version normalization helper
. (Join-Path $PSScriptRoot "Helpers\VersionHelpers.ps1")

# Function to discover all applications from PDQ
function Get-AllApplications {
    Write-Host "`n🔍 Discovering ALL applications from PDQ Inventory..." -ForegroundColor Cyan
    Write-Host "   This may take a moment..." -ForegroundColor Yellow
    
    try {
        Import-Module PdqStuff -Force
        
        # Get applications from PDQ Inventory
        $applications = Get-PdqDatabaseData -Product 'Inventory' -Table 'Applications'
        Write-Host "✅ Retrieved $($applications.Count) applications from PDQ Inventory" -ForegroundColor Green
        
        # Group all applications by name
        $allApps = $applications | Group-Object Name | ForEach-Object {
            # Calculate unique versions using normalization to avoid false uniqueness
            $appInstallations = $_.Group
            $normalizedVersions = @()
            
            foreach ($install in $appInstallations) {
                $normalizedVersion = Get-NormalizedVersion -Version $install.Version
                if ($normalizedVersion) {
                    $normalizedVersions += $normalizedVersion
                }
            }
            
            $uniqueVersionCount = ($normalizedVersions | Select-Object -Unique).Count
            
            [PSCustomObject]@{
                ApplicationName = $_.Name
                Publisher = ($_.Group | Select-Object -First 1).Publisher
                InstallCount = $_.Count
                UniqueVersions = $uniqueVersionCount
            }
        } | Sort-Object InstallCount -Descending
        
        Write-Host "✅ Found $($allApps.Count) unique applications" -ForegroundColor Green
        
        return $allApps
        
    } catch {
        Write-Error "❌ Failed to retrieve applications from PDQ Inventory: $($_.Exception.Message)"
        throw
    }
}

# Function to get versions for a specific application
function Get-ApplicationVersions {
    param(
        [string]$ApplicationName
    )
    
    Write-Host "`n🔍 Retrieving versions for: $ApplicationName..." -ForegroundColor Cyan
    
    try {
        Import-Module PdqStuff -Force
        
        # Get all installations of this application
        $applications = Get-PdqDatabaseData -Product 'Inventory' -Table 'Applications'
        $appInstallations = $applications | Where-Object { $_.Name -eq $ApplicationName }
        
        Write-Host "✅ Found $($appInstallations.Count) installations of $ApplicationName" -ForegroundColor Green
        
        # Group by normalized version and get computer counts
        $versionGroups = $appInstallations | Group-Object { Get-NormalizedVersion -Version $_.Version } | 
            Where-Object { $_.Name -ne $null -and $_.Name -ne "" } |
            ForEach-Object {
                $normalizedVersion = $_.Name
                $installations = $_.Group
                $computerIds = $installations.ComputerId | Select-Object -Unique
                
                [PSCustomObject]@{
                    Version = $normalizedVersion
                    ComputerCount = $computerIds.Count
                    ComputerIds = $computerIds
                    InstallationCount = $installations.Count
                }
            } | Sort-Object ComputerCount -Descending
        
        Write-Host "✅ Found $($versionGroups.Count) unique versions" -ForegroundColor Green
        
        return $versionGroups
        
    } catch {
        Write-Error "❌ Failed to retrieve versions: $($_.Exception.Message)"
        throw
    }
}

# Function to get computer details for selected versions
function Get-TargetComputers {
    param(
        [string]$ApplicationName,
        [array]$SelectedVersions
    )
    
    Write-Host "`n🔍 Retrieving target computers..." -ForegroundColor Cyan
    
    try {
        # Collect all computer IDs from selected versions
        $allComputerIds = @()
        foreach ($version in $SelectedVersions) {
            $allComputerIds += $version.ComputerIds
        }
        
        # Get unique computer IDs
        $uniqueComputerIds = $allComputerIds | Select-Object -Unique
        
        # Get computer details from PDQ
        $computers = Get-PdqDatabaseData -Product 'Inventory' -Table 'Computers'
        $targetComputers = $computers | Where-Object { $uniqueComputerIds -contains $_.ComputerId }
        
        Write-Host "✅ Found $($targetComputers.Count) unique target computers" -ForegroundColor Green
        
        return $targetComputers
        
    } catch {
        Write-Error "❌ Failed to retrieve computer details: $($_.Exception.Message)"
        throw
    }
}

try {
    # Ensure required modules are installed
    Ensure-RequiredModules
    
    # Get the script directory
    $scriptDir = $PSScriptRoot
    Write-Host "🚀 All Applications Script Executor" -ForegroundColor Green
    Write-Host "📂 Running from: $scriptDir" -ForegroundColor Yellow

    # Discover all applications
    $availableApps = Get-AllApplications

    if ($availableApps.Count -eq 0) {
        Write-Warning "❌ No applications found in PDQ Inventory"
        exit 1
    }

    # STEP 1: Display application selection interface
    Write-Host "`n🖥️ STEP 1: Select Application" -ForegroundColor Green
    Write-Host "   Found $($availableApps.Count) applications in PDQ Inventory" -ForegroundColor Cyan
    Write-Host "   Select ONE application to work with" -ForegroundColor Yellow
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

    # Show the ConsoleGuiTools selection interface for application
    try {
        $selectedApp = $selectionData | Out-ConsoleGridView -Title "All Applications Script Executor - Select Application (ONE only)" -OutputMode Single
        
        if (-not $selectedApp) {
            Write-Host "❌ No application selected. Exiting." -ForegroundColor Yellow
            exit 0
        }
        
        Write-Host "✅ Selected: $($selectedApp.ApplicationName)" -ForegroundColor Green
        
    } catch {
        Write-Error "❌ Application selection failed: $($_.Exception.Message)"
        Write-Host "   Make sure the Microsoft.PowerShell.ConsoleGuiTools module is installed" -ForegroundColor Yellow
        exit 1
    }

    # STEP 2: Get and display version selection interface
    Write-Host "`n🖥️ STEP 2: Select Version(s)" -ForegroundColor Green
    
    $versions = Get-ApplicationVersions -ApplicationName $selectedApp.ApplicationName
    
    if ($versions.Count -eq 0) {
        Write-Warning "❌ No versions found for $($selectedApp.ApplicationName)"
        exit 1
    }

    Write-Host "   Found $($versions.Count) unique versions" -ForegroundColor Cyan
    Write-Host "   Use Ctrl+Click for multiple selection or select one" -ForegroundColor Yellow
    Write-Host "   Press Enter to confirm your selection or Escape to cancel" -ForegroundColor Yellow
    Write-Host ""

    # Create version selection data
    $versionSelectionData = $versions | ForEach-Object {
        [PSCustomObject]@{
            Version = $_.Version
            ComputerCount = $_.ComputerCount
            InstallationCount = $_.InstallationCount
            ComputerIds = $_.ComputerIds
            DisplayText = "Version $($_.Version) - $($_.ComputerCount) computers"
        }
    }

    # Show the version selection interface
    try {
        $selectedVersions = $versionSelectionData | Out-ConsoleGridView -Title "All Applications Script Executor - Select Version(s) for $($selectedApp.ApplicationName)" -OutputMode Multiple
        
        if (-not $selectedVersions -or $selectedVersions.Count -eq 0) {
            Write-Host "❌ No versions selected. Exiting." -ForegroundColor Yellow
            exit 0
        }
        
        Write-Host "✅ Selected $($selectedVersions.Count) version(s)" -ForegroundColor Green
        $selectedVersions | ForEach-Object { 
            Write-Host "   • Version $($_.Version) - $($_.ComputerCount) computers" -ForegroundColor White 
        }
        
    } catch {
        Write-Error "❌ Version selection failed: $($_.Exception.Message)"
        exit 1
    }

    # Get target computers
    $targetComputers = Get-TargetComputers -ApplicationName $selectedApp.ApplicationName -SelectedVersions $selectedVersions
    
    if ($targetComputers.Count -eq 0) {
        Write-Warning "❌ No target computers found"
        exit 1
    }

    # STEP 3: Prompt for script block content
    Write-Host "`n🖥️ STEP 3: Enter Script Block" -ForegroundColor Green
    Write-Host "   Enter the PowerShell commands to execute (WITHOUT curly braces)" -ForegroundColor Yellow
    Write-Host "   Press Enter on an empty line to finish" -ForegroundColor Yellow
    Write-Host ""
    
    $scriptLines = @()
    Write-Host "Enter script (press Enter on empty line to finish):" -ForegroundColor Cyan
    
    do {
        $line = Read-Host
        if ($line -ne "") {
            $scriptLines += $line
        }
    } while ($line -ne "")
    
    if ($scriptLines.Count -eq 0) {
        Write-Host "❌ No script content provided. Exiting." -ForegroundColor Yellow
        exit 0
    }
    
    $scriptBlockText = $scriptLines -join "`n"
    
    # Create the script block
    try {
        $scriptBlock = [scriptblock]::Create($scriptBlockText)
        Write-Host "✅ Script block created successfully" -ForegroundColor Green
    } catch {
        Write-Error "❌ Failed to create script block: $($_.Exception.Message)"
        Write-Host "   Check your PowerShell syntax" -ForegroundColor Yellow
        exit 1
    }

    # STEP 4: Display confirmation and execute
    Write-Host "`n🖥️ STEP 4: Confirmation" -ForegroundColor Green
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "📋 Execution Summary:" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "Application: $($selectedApp.ApplicationName)" -ForegroundColor White
    Write-Host "Version(s): $($selectedVersions.Count) selected" -ForegroundColor White
    $selectedVersions | ForEach-Object { 
        Write-Host "   • $($_.Version)" -ForegroundColor Gray 
    }
    Write-Host ""
    Write-Host "Target Computers: $($targetComputers.Count)" -ForegroundColor White
    
    # Show first 10 computers as preview
    $computerPreview = $targetComputers | Select-Object -First 10
    $computerPreview | ForEach-Object { 
        Write-Host "   • $($_.Name)" -ForegroundColor Gray 
    }
    if ($targetComputers.Count -gt 10) {
        Write-Host "   ... and $($targetComputers.Count - 10) more" -ForegroundColor DarkGray
    }
    
    Write-Host ""
    Write-Host "Script Block to Execute:" -ForegroundColor White
    Write-Host "───────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host $scriptBlockText -ForegroundColor Yellow
    Write-Host "───────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host ""
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    
    $confirm = Read-Host "`nConfirm selection for $($targetComputers.Count) computers? (Y/N)"
    if ($confirm -notmatch '^[Yy]') {
        Write-Host "❌ Cancelled by user" -ForegroundColor Yellow
        exit 0
    }

    # Output target computer list and prepared script block
    Write-Host "`n📋 Target Computers ($($targetComputers.Count)):" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Cyan
    $targetComputers | ForEach-Object {
        Write-Host "   • $($_.Name)" -ForegroundColor White
    }

    Write-Host "`n📝 Prepared Script Block:" -ForegroundColor Cyan
    Write-Host "───────────────────────────────────────" -ForegroundColor DarkGray
    Write-Host $scriptBlockText -ForegroundColor Yellow
    Write-Host "───────────────────────────────────────" -ForegroundColor DarkGray

    Write-Host "`n✅ Selection complete. $($targetComputers.Count) computers identified." -ForegroundColor Green
    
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
    Write-Host "     - Microsoft.PowerShell.ConsoleGuiTools" -ForegroundColor Gray
    Write-Host "   • Ensure network access to target computers" -ForegroundColor White
    
    Write-Host "`n📦 Module Installation Commands:" -ForegroundColor Magenta
    Write-Host "   Install-Module PdqStuff" -ForegroundColor Gray
    Write-Host "   Install-Module Microsoft.PowerShell.ConsoleGuiTools" -ForegroundColor Gray
    
    Write-Host "═══════════════════════════════════════════════════════════════" -ForegroundColor Red
} finally {
    Write-Host "`n⏸️  Press any key to exit..." -ForegroundColor Yellow -BackgroundColor DarkBlue
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}
