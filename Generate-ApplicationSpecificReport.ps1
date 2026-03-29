#Requires -Modules PdqStuff, PSWriteHTML

<#
.SYNOPSIS
    Generates a detailed application-specific report from PDQ Inventory data.

.DESCRIPTION
    Creates a comprehensive HTML report focused on a single application with detailed analysis including:
    - Installation timeline and trends
    - Version distribution analysis
    - Computer deployment status
    - Recent installation activity
    - Most common versions among recently scanned devices

.PARAMETER ApplicationName
    The specific application name to generate a report for. Supports wildcards.

.PARAMETER OutputPath
    Path where the HTML report will be saved. Defaults to current directory.

.PARAMETER ShowInBrowser
    Switch to automatically open the report in the default browser.

.PARAMETER NCDeviceDetailsPath
    [DEPRECATED] Use Setup-DeviceData.ps1 to configure N-Central and Dell API integration.
    Path to a CSV file containing device details including purchase dates.

.PARAMETER RefreshDeviceData
    Force refresh of device data cache from N-Central and Dell APIs.

.PARAMETER SkipDeviceData
    Skip device data enhancement (no warranty/purchase date information).

.PARAMETER RecentDays
    Number of days to consider as "recent" for installation analysis. Default is 90 days.

.EXAMPLE
    .\Generate-ApplicationSpecificReport.ps1 -ApplicationName "Adobe Acrobat*" -ShowInBrowser

.EXAMPLE
    .\Generate-ApplicationSpecificReport.ps1 -ApplicationName "Autodesk Revit*" -RecentDays 60 -ShowInBrowser

.EXAMPLE
    .\Generate-ApplicationSpecificReport.ps1 -ApplicationName "Google Chrome" -NCDeviceDetailsPath ".\device-details.csv" -ShowInBrowser
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ApplicationName,
    [string]$OutputPath = (Get-Location).Path,
    [switch]$ShowInBrowser,
    [string]$NCDeviceDetailsPath = "",
    [switch]$RefreshDeviceData,
    [switch]$SkipDeviceData,
    [int]$RecentDays = 90,
    [switch]$CompareWithAD
)

Import-Module PdqStuff -Force
Import-Module PSWriteHTML -Force

# Import DeviceDataAPI module
$deviceDataModulePath = Join-Path $PSScriptRoot "Modules\DeviceDataAPI.psm1"
if (Test-Path $deviceDataModulePath) {
    Import-Module $deviceDataModulePath -Force
}

# Load shared helper functions
. (Join-Path $PSScriptRoot "Helpers\VersionHelpers.ps1")
. (Join-Path $PSScriptRoot "Helpers\DeviceLookupHelpers.ps1")
. (Join-Path $PSScriptRoot "Helpers\InstallationHelpers.ps1")

# Function to get active directory devices
function Get-ActiveDirectoryDevices {
    $thirtyDaysAgo = (Get-Date).AddDays(-30)
    Get-ADComputer -Filter * -SearchBase "OU=Inventory Workstations,DC=Inventory,DC=local" -SearchScope Subtree -Properties LastLogonDate | Where-Object { $_.LastLogonDate -ge $thirtyDaysAgo } | Select-Object -ExpandProperty Name
}


try {
    Write-Host "🔍 Connecting to PDQ Inventory for application: $ApplicationName" -ForegroundColor Green
    
    # Load device data (N-Central + Dell warranty or CSV fallback)
    if ($NCDeviceDetailsPath) {
        Write-Host "⚠️ Using CSV file (legacy mode). Consider running Setup-DeviceData.ps1 for automated updates." -ForegroundColor Yellow
        $purchaseDateLookup = Get-DevicePurchaseDateLookup -CsvPath $NCDeviceDetailsPath
    } elseif (-not $SkipDeviceData -and (Get-Command Get-DeviceDataLookup -ErrorAction SilentlyContinue)) {
        $purchaseDateLookup = Get-DeviceDataLookup -RefreshCache:$RefreshDeviceData -SkipCache:$SkipDeviceData
    } else {
        $purchaseDateLookup = @{}
    }
    
    # Get data from PDQ Inventory
    $computers = Get-PdqDatabaseData -Product 'Inventory' -Table 'Computers'
    $applications = Get-PdqDatabaseData -Product 'Inventory' -Table 'Applications'
    
    Write-Host "📊 Processing $($computers.Count) computers and $($applications.Count) applications..." -ForegroundColor Green
    
    # Create lookup table for performance
    $computerLookup = @{}
    $computers | ForEach-Object { $computerLookup[$_.ComputerId] = $_ }
    
    # Filter to active computers
    $activeComputers = $computers | Where-Object { $_.Name -and $_.Name.Trim() -ne "" }
    
    # Filter applications to match the specified application name
    $filteredApps = $applications | Where-Object {
        $_.Name -like $ApplicationName
    }
    
    if ($filteredApps.Count -eq 0) {
        Write-Warning "❌ No applications found matching: $ApplicationName"
        Write-Host "💡 Try using wildcards like 'Adobe*' or '*Chrome*' to broaden your search" -ForegroundColor Yellow
        exit 1
    }
    
    Write-Host "✅ Found $($filteredApps.Count) installations matching: $ApplicationName" -ForegroundColor Green
    
    # Create enhanced application data
    # Filter out applications from defunct/removed computers (where computer lookup fails)
    $enhancedApps = $filteredApps | ForEach-Object {
        $computer = $computerLookup[$_.ComputerId]
        
        # Skip applications from computers that no longer exist in PDQ Inventory
        if (-not $computer -or -not $computer.Name -or $computer.Name.Trim() -eq "") {
            Write-Verbose "Skipping application from defunct computer (ComputerId: $($_.ComputerId))"
            return
        }
        
        $computerName = $computer.Name
        $normalizedVersion = Get-NormalizedVersion -Version $_.Version
        
        [PSCustomObject]@{
            ComputerName = $computerName
            ApplicationName = $_.Name
            Version = $_.Version  # Keep original version for display
            NormalizedVersion = $normalizedVersion  # Add normalized version for grouping
            Publisher = $_.Publisher
            InstallDate = $_.InstallDate
            DaysOld = if($_.InstallDate){try{((Get-Date) - [datetime]$_.InstallDate).Days}catch{"Unknown"}}else{"Unknown"}
            ComputerStatus = if($computer -and $computer.IsOnline -eq 1){"🟢 Online"}else{"🔴 Offline"}
            ComputerOS = if($computer){$computer.OSName}else{"Unknown"}
            InstallSize = $_.EstimatedSize
        }
    }
    
    # Calculate key statistics
    $totalInstallations = $enhancedApps.Count
    # Use normalized versions for counting to avoid false uniqueness
    $versionsWithData = $enhancedApps | Where-Object { $_.NormalizedVersion }
    $uniqueVersions = ($versionsWithData | Group-Object NormalizedVersion).Count
    $uniqueComputers = ($enhancedApps | Group-Object ComputerName).Count
    $onlineInstallations = ($enhancedApps | Where-Object { $_.ComputerStatus -eq "🟢 Online" }).Count
    
    # Debug version analysis
    $allVersions = $enhancedApps | Where-Object { $_.Version } | Select-Object -ExpandProperty Version -Unique | Sort-Object
    $allNormalizedVersions = $enhancedApps | Where-Object { $_.NormalizedVersion } | Select-Object -ExpandProperty NormalizedVersion -Unique | Sort-Object
    $emptyVersionCount = ($enhancedApps | Where-Object { -not $_.NormalizedVersion }).Count
    
    Write-Host "🔍 Version Analysis Debug:" -ForegroundColor Cyan
    Write-Host "   • Total installations: $totalInstallations" -ForegroundColor White
    Write-Host "   • Installations with valid versions: $($versionsWithData.Count)" -ForegroundColor White
    Write-Host "   • Installations with empty/unknown versions: $emptyVersionCount" -ForegroundColor White
    Write-Host "   • Original unique versions: $($allVersions.Count)" -ForegroundColor Gray
    Write-Host "   • Normalized unique versions: $uniqueVersions" -ForegroundColor White
    
    # Show version variations to understand the problem
    Write-Host "   • Original versions: $($allVersions -join ', ')" -ForegroundColor Gray
    Write-Host "   • Normalized versions: $($allNormalizedVersions -join ', ')" -ForegroundColor Cyan
    
    # Show if there are suspicious version patterns 
    if ($allVersions.Count -ne $uniqueVersions -and $allVersions.Count -gt $uniqueVersions) {
        Write-Host "   ✓ Version normalization reduced $($allVersions.Count) versions to $uniqueVersions" -ForegroundColor Green
    }
    
    if ($uniqueVersions -eq $totalInstallations -and $totalInstallations -gt 1) {
        Write-Host "   ⚠️ WARNING: Each installation still has a unique version after normalization" -ForegroundColor Yellow
        # Show a sample of versions to identify patterns
        $sampleVersions = $enhancedApps | Select-Object -First 5 ComputerName, Version, NormalizedVersion
        Write-Host "   • Sample version data:" -ForegroundColor Gray
        $sampleVersions | ForEach-Object { 
            Write-Host "      $($_.ComputerName): '$($_.Version)' -> '$($_.NormalizedVersion)'" -ForegroundColor DarkGray 
        }
    }
    
    $recentCutoff = (Get-Date).AddDays(-$RecentDays)
    $recentInstallations = $enhancedApps | Where-Object { 
        try { $_.InstallDate -and [datetime]$_.InstallDate -gt $recentCutoff } catch { $false }
    }
    $recentCount = $recentInstallations.Count
    
    # Version analysis - group by normalized version but show representative original version
    $versionStats = $versionsWithData | Group-Object NormalizedVersion | Sort-Object Count -Descending |
        Select-Object @{n="Version";e={($_.Group | Select-Object -First 1).Version}}, @{n="NormalizedVersion";e={$_.Name}}, @{n="InstallCount";e={$_.Count}}, @{n="Percentage";e={[math]::Round(($_.Count / $totalInstallations) * 100, 1)}}
    
    # Most common versions on recently scanned devices (devices scanned in last 30 days)
    $recentlyScannedComputers = $activeComputers | Where-Object {
        try {
            $_.SuccessfulScanDate -and [datetime]$_.SuccessfulScanDate -gt (Get-Date).AddDays(-30)
        } catch {
            $false
        }
    }
    
    $recentlyScannedComputerNames = $recentlyScannedComputers | ForEach-Object { $_.Name }
    $versionsOnRecentDevices = $enhancedApps | Where-Object { 
        $_.ComputerName -in $recentlyScannedComputerNames -and $_.NormalizedVersion
    } | Group-Object NormalizedVersion | Sort-Object Count -Descending |
        Select-Object @{n="Version";e={($_.Group | Select-Object -First 1).Version}}, @{n="NormalizedVersion";e={$_.Name}}, @{n="DeviceCount";e={$_.Count}}, @{n="Percentage";e={[math]::Round(($_.Count / $recentlyScannedComputerNames.Count) * 100, 1)}}
    
    # Installation trends
    $installTrends = Get-InstallationTrends -Applications $enhancedApps -Days 365
    
    # Recent installations detailed
    $recentInstallsDetailed = $recentInstallations | Sort-Object InstallDate -Descending | Select-Object -First 50
    
    # Computer deployment analysis
    $deploymentStats = $enhancedApps | Group-Object ComputerName | Sort-Object Count -Descending |
        Select-Object @{n="ComputerName";e={$_.Name}}, @{n="VersionsInstalled";e={$_.Count}}

    if ($CompareWithAD) {
        Write-Host "🔍 Comparing with Active Directory..." -ForegroundColor Green
        
        # Get AD devices with full details
        $thirtyDaysAgo = (Get-Date).AddDays(-30)
        $adDevicesDetailed = Get-ADComputer -Filter * -SearchBase "OU=Inventory Workstations,DC=Inventory,DC=local" -SearchScope Subtree -Properties LastLogonDate, OperatingSystem | Where-Object { $_.LastLogonDate -ge $thirtyDaysAgo }
        
        $adDeviceNames = $adDevicesDetailed | Select-Object -ExpandProperty Name
        $pdqDeviceNames = $activeComputers.Name
        
        # Get devices that haven't been scanned in 14+ days
        $fourteenDaysAgo = (Get-Date).AddDays(-14)
        $staleDevices = $activeComputers | Where-Object {
            try {
                -not $_.SuccessfulScanDate -or [datetime]$_.SuccessfulScanDate -lt $fourteenDaysAgo
            } catch {
                $true  # Include devices with invalid dates
            }
        }
        
        # Create unified comparison table - include ALL devices from comparison + stale scans
        # Use case-insensitive comparison and prefer PDQ casing
        $allDeviceNamesTemp = ($adDeviceNames + $pdqDeviceNames + ($staleDevices | Select-Object -ExpandProperty Name))
        
        # Create a hashtable for case-insensitive lookup, preferring PDQ names
        $deviceNameLookup = @{}
        foreach ($name in $allDeviceNamesTemp) {
            $lowerName = $name.ToLower()
            if (-not $deviceNameLookup.ContainsKey($lowerName)) {
                $deviceNameLookup[$lowerName] = $name
            } elseif ($pdqDeviceNames -contains $name) {
                # Prefer PDQ casing
                $deviceNameLookup[$lowerName] = $name
            }
        }
        
        $allDeviceNames = $deviceNameLookup.Values | Sort-Object
        
        $troublemakerTable = $allDeviceNames | ForEach-Object {
            $deviceName = $_
            $lowerDeviceName = $deviceName.ToLower()
            
            # Case-insensitive comparisons
            $inAD = $adDeviceNames | Where-Object { $_.ToLower() -eq $lowerDeviceName } | Select-Object -First 1
            $inPDQ = $pdqDeviceNames | Where-Object { $_.ToLower() -eq $lowerDeviceName } | Select-Object -First 1
            
            $adDevice = $adDevicesDetailed | Where-Object { $_.Name.ToLower() -eq $lowerDeviceName }
            $pdqDevice = $activeComputers | Where-Object { $_.Name.ToLower() -eq $lowerDeviceName }
            
            # Calculate days since last scan
            $daysSinceScan = "N/A"
            if ($pdqDevice -and $pdqDevice.SuccessfulScanDate) {
                try {
                    $daysSinceScan = ((Get-Date) - [datetime]$pdqDevice.SuccessfulScanDate).Days
                } catch {
                    $daysSinceScan = "Error"
                }
            }
            
            # Determine if this is a troublemaker
            $isTroublemaker = $false
            $issues = @()
            
            if (-not $inAD -and $inPDQ) {
                $isTroublemaker = $true
                $issues += "Not in AD"
            }
            if ($inAD -and -not $inPDQ) {
                $isTroublemaker = $true
                $issues += "Not in PDQ"
            }
            if ($daysSinceScan -ne "N/A" -and $daysSinceScan -ne "Error" -and $daysSinceScan -ge 14) {
                $isTroublemaker = $true
                $issues += "Stale Scan ($daysSinceScan days)"
            }
            if ($daysSinceScan -eq "N/A" -and $inPDQ) {
                $isTroublemaker = $true
                $issues += "Never Scanned"
            }
            
            # Only include troublemakers in the table
            if ($isTroublemaker) {
                [PSCustomObject]@{
                    ComputerName = $deviceName
                    Issues = $issues -join ", "
                    In_PDQ = if($inPDQ){"✅ Yes"}else{"❌ No"}
                    In_AD = if($inAD){"✅ Yes"}else{"❌ No"}
                    PDQ_Status = if($pdqDevice){if($pdqDevice.IsOnline -eq 1){"🟢 Online"}else{"🔴 Offline"}}else{"N/A"}
                    Days_Since_Scan = $daysSinceScan
                    PDQ_Last_Scan = if($pdqDevice){$pdqDevice.SuccessfulScanDate}else{"N/A"}
                    AD_Last_Logon = if($adDevice){$adDevice.LastLogonDate}else{"N/A"}
                    Operating_System = if($pdqDevice){$pdqDevice.OSName}elseif($adDevice){$adDevice.OperatingSystem}else{"Unknown"}
                    Service_Tag = if($pdqDevice){$pdqDevice.SerialNumber}else{"N/A"}
                    Model = if($pdqDevice){$pdqDevice.Model}else{"N/A"}
                }
            }
        }
        
        # Count different tyInventory of issues
        $adOnlyCount = ($troublemakerTable | Where-Object { $_.'In_AD' -eq "✅ Yes" -and $_.'In_PDQ' -eq "❌ No" }).Count
        $pdqOnlyCount = ($troublemakerTable | Where-Object { $_.'In_PDQ' -eq "✅ Yes" -and $_.'In_AD' -eq "❌ No" }).Count
        $staleScansCount = ($troublemakerTable | Where-Object { $_.Issues -like "*Stale Scan*" -or $_.Issues -like "*Never Scanned*" }).Count
        $totalTroublemakers = $troublemakerTable.Count
    }
    
    Write-Host "🎨 Creating application-specific HTML report..." -ForegroundColor Green
    
    # Create report filename
    $appNameSafe = $ApplicationName -replace '[^\w\s-]', '' -replace '\s+', '_'
    $reportPath = Join-Path $OutputPath "Application-Report-$appNameSafe-$(Get-Date -Format 'yyyy-MM-dd-HHmm').html"
    
    $reportTitle = "Application Analysis: $ApplicationName"
    
    New-HTML -TitleText $reportTitle -Online -FilePath $reportPath {
        
        New-HTMLHeader {
            New-HTMLText -Text "📱 Application Analysis Report" -FontSize 32 -FontWeight bold -Color "#2c3e50"
            New-HTMLText -Text "$ApplicationName" -FontSize 24 -FontWeight bold -Color "#e74c3c"
            New-HTMLText -Text "Detailed Installation and Version Analysis" -FontSize 18 -Color "#34495e"
            New-HTMLText -Text "Generated: $(Get-Date -Format 'dddd, MMMM dd, yyyy at h:mm tt')" -FontSize 14 -Color "#7f8c8d"
        }
        
        # Executive Dashboard
        New-HTMLSection -HeaderText "📊 Application Overview" -HeaderBackGroundColor "#2c3e50" -HeaderTextColor White {
            New-HTMLContainer {
                New-HTMLPanel -Width "20%" {
                    New-HTMLText -Text "$totalInstallations" -FontSize 40 -FontWeight bold -Color "#3498db" -Alignment center
                    New-HTMLText -Text "Total Installations" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel -Width "20%" {
                    New-HTMLText -Text "$uniqueVersions" -FontSize 40 -FontWeight bold -Color "#27ae60" -Alignment center
                    New-HTMLText -Text "Unique Versions" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel -Width "20%" {
                    New-HTMLText -Text "$uniqueComputers" -FontSize 40 -FontWeight bold -Color "#e67e22" -Alignment center
                    New-HTMLText -Text "Computers" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel -Width "20%" {
                    New-HTMLText -Text "$onlineInstallations" -FontSize 40 -FontWeight bold -Color "#9b59b6" -Alignment center
                    New-HTMLText -Text "Online Now" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel -Width "20%" {
                    New-HTMLText -Text "$recentCount" -FontSize 40 -FontWeight bold -Color "#e74c3c" -Alignment center
                    New-HTMLText -Text "Recent ($RecentDays days)" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
            }
        }
        
        # Version Distribution
        if ($versionStats.Count -gt 0) {
            New-HTMLSection -HeaderText "📈 Version Distribution Analysis" -HeaderBackGroundColor "#27ae60" -HeaderTextColor White {
                New-HTMLChart -Title "Version Distribution" {
                    foreach ($version in ($versionStats | Select-Object -First 15)) {
                        New-ChartPie -Name "$($version.Version) ($($version.InstallCount))" -Value $version.InstallCount
                    }
                }
                
                New-HTMLTable -DataTable $versionStats -Title "Complete Version Statistics" -ScrollX
            }
        }
        
        # Most Common Versions on Recently Scanned Devices
        if ($versionsOnRecentDevices.Count -gt 0) {
            New-HTMLSection -HeaderText "🕐 Versions on Recently Scanned Devices (Last 30 Days)" -HeaderBackGroundColor "#3498db" -HeaderTextColor White {
                New-HTMLText -Text "📊 Analysis of versions found on devices scanned within the last 30 days" -FontSize 16 -Color "#2c3e50"
                New-HTMLText -Text "🖥️ Based on $($recentlyScannedComputerNames.Count) recently scanned devices" -FontSize 14 -Color "#7f8c8d"
                
                New-HTMLChart -Title "Most Common Versions (Recent Devices)" {
                    New-ChartBarOptions -Type bar
                    foreach ($version in ($versionsOnRecentDevices | Select-Object -First 10)) {
                        New-ChartBar -Name $version.Version -Value $version.DeviceCount
                    }
                }
                
                New-HTMLTable -DataTable $versionsOnRecentDevices -Title "Versions on Recently Scanned Devices" -ScrollX
            }
        }
        
        # Installation Timeline Trends
        if ($installTrends.Count -gt 0) {
            New-HTMLSection -HeaderText "📅 Installation Timeline & Trends" -HeaderBackGroundColor "#9b59b6" -HeaderTextColor White {
                New-HTMLChart -Title "Installation Activity Over Time (Last 12 Months)" {
                    New-ChartLine -Name "Installations" -Value $installTrends.InstallCount
                }
                
                New-HTMLTable -DataTable $installTrends -Title "Monthly Installation Statistics"
            }
        }
        
        # Recent Installations Detail
        if ($recentInstallsDetailed.Count -gt 0) {
            New-HTMLSection -HeaderText "🆕 Recent Installations (Last $RecentDays Days)" -HeaderBackGroundColor "#e67e22" -HeaderTextColor White {
                New-HTMLText -Text "📈 $($recentInstallsDetailed.Count) installations in the last $RecentDays days" -FontSize 18 -FontWeight bold -Color "#2c3e50"
                
                New-HTMLTable -DataTable $recentInstallsDetailed -Title "Recently Installed Applications" -ScrollX
            }
        } else {
            New-HTMLSection -HeaderText "🆕 Recent Installations (Last $RecentDays Days)" -HeaderBackGroundColor "#95a5a6" -HeaderTextColor White {
                New-HTMLText -Text "ℹ️ No installations found in the last $RecentDays days" -FontSize 16 -Color "#7f8c8d"
            }
        }
        
        # Computer Deployment Analysis
        if ($deploymentStats.Count -gt 0) {
            New-HTMLSection -HeaderText "💻 Computer Deployment Analysis" -HeaderBackGroundColor "#34495e" -HeaderTextColor White {
                New-HTMLText -Text "🖥️ Analysis of how the application is deployed across computers" -FontSize 16 -Color "#2c3e50"
                
                # Show computers with multiple versions (potential issues)
                $multiVersionComputers = $deploymentStats | Where-Object { $_.VersionsInstalled -gt 1 } | Select-Object -First 20
                if ($multiVersionComputers.Count -gt 0) {
                    New-HTMLText -Text "⚠️ Computers with Multiple Versions (Potential Issues)" -FontSize 14 -FontWeight bold -Color "#e74c3c"
                    New-HTMLTable -DataTable $multiVersionComputers -Title "Multiple Version Installations"
                }
                
                New-HTMLTable -DataTable ($deploymentStats | Select-Object -First 100) -Title "Deployment by Computer (Top 100)" -ScrollX
            }
        }
        
        # Complete Application Inventory
        New-HTMLSection -HeaderText "📋 Complete Application Inventory" -HeaderBackGroundColor "#7f8c8d" -HeaderTextColor White {
            New-HTMLText -Text "🔍 Complete searchable inventory of all $totalInstallations installations" -FontSize 16 -Color "#2c3e50"
            
            New-HTMLTable -DataTable $enhancedApps -Title "All Application Installations" -ScrollX
        }

        if ($CompareWithAD) {
            New-HTMLSection -HeaderText "🚨 Troublemakers" -HeaderBackGroundColor "#e74c3c" -HeaderTextColor White {
                New-HTMLText -Text "🔧 Devices Requiring Attention" -FontSize 18 -FontWeight bold -Color "#2c3e50"
                New-HTMLText -Text "Devices with sync issues or stale scans (14+ days without successful scan)" -FontSize 14 -Color "#7f8c8d"
            }
            
            New-HTMLSection -Invisible {
                New-HTMLPanel {
                    New-HTMLText -Text "$totalTroublemakers" -FontSize 40 -FontWeight bold -Color "#e74c3c" -Alignment center
                    New-HTMLText -Text "Total Issues" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel {
                    New-HTMLText -Text "$adOnlyCount" -FontSize 40 -FontWeight bold -Color "#e67e22" -Alignment center
                    New-HTMLText -Text "In AD Only" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel {
                    New-HTMLText -Text "$pdqOnlyCount" -FontSize 40 -FontWeight bold -Color "#f39c12" -Alignment center
                    New-HTMLText -Text "In PDQ Only" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
                New-HTMLPanel {
                    New-HTMLText -Text "$staleScansCount" -FontSize 40 -FontWeight bold -Color "#9b59b6" -Alignment center
                    New-HTMLText -Text "Stale/Never Scanned" -FontSize 14 -Color "#7f8c8d" -Alignment center
                }
            }
            
            New-HTMLSection -Invisible {
                if ($troublemakerTable.Count -gt 0) {
                    New-HTMLTable -DataTable $troublemakerTable -Title "Devices Requiring Attention ($totalTroublemakers devices)" -ScrollX
                } else {
                    New-HTMLText -Text "✅ No troublemakers found! All devices are in sync and scanned recently." -FontSize 16 -Color "#27ae60" -Alignment center
                }
            }
        }
        
        # Report Footer
        New-HTMLFooter {
            New-HTMLText -Text "Application Analysis Report: $ApplicationName" -FontSize 14 -FontWeight bold -Color "#34495e" -Alignment center
            New-HTMLText -Text "Generated using PdqStuff and PSWriteHTML PowerShell modules" -FontSize 12 -Color "#7f8c8d" -Alignment center
            New-HTMLText -Text "Report created: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -FontSize 10 -Color "#95a5a6" -Alignment center
        }
    }
    
    Write-Host "✅ Application-specific report generated successfully!" -ForegroundColor Green
    Write-Host "📄 Location: $reportPath" -ForegroundColor Yellow
    
    Write-Host "`n📊 Final Report Summary for '$ApplicationName':" -ForegroundColor Cyan
    Write-Host "   • Total installations: $totalInstallations" -ForegroundColor White
    Write-Host "   • Unique versions: $uniqueVersions" -ForegroundColor White
    Write-Host "   • Deployed on: $uniqueComputers computers" -ForegroundColor White
    Write-Host "   • Online installations: $onlineInstallations" -ForegroundColor White
    Write-Host "   • Recent installations: $recentCount (last $RecentDays days)" -ForegroundColor White
    
    if ($ShowInBrowser) {
        Write-Host "🌐 Opening report in browser..." -ForegroundColor Green
        Start-Process $reportPath
    }
    
    $fileInfo = Get-Item $reportPath
    Write-Host "📊 Report size: $([math]::Round($fileInfo.Length / 1KB, 2)) KB" -ForegroundColor Cyan
    
    return $reportPath
    
} catch {
    Write-Error "❌ Report generation failed: $($_.Exception.Message)"
    Write-Error "Stack trace: $($_.ScriptStackTrace)"
    throw
}
