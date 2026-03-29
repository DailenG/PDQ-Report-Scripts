#Requires -Modules PdqStuff, PSWriteHTML

<#
.SYNOPSIS
    Generates an optimized application installation report from PDQ Inventory data.

.DESCRIPTION
    Creates a comprehensive HTML report with proper charts, tables, and statistics
    from PDQ Inventory data using PdqStuff and PSWriteHTML modules.

.PARAMETER OutputPath
    Path where the HTML report will be saved. Defaults to current directory.

.PARAMETER ShowInBrowser
    Switch to automatically open the report in the default browser.

.PARAMETER FilterVendors
    Array of vendor/publisher names to filter by. Only applications from these vendors will be included.
    Supports wildcards: * (multiple characters) and ? (single character).
    Examples: 'Microsoft*', 'Autodesk*', '*Adobe*'

.PARAMETER FilterApplications
    Array of application names to filter by. Only these specific applications will be included.
    Supports wildcards: * (multiple characters) and ? (single character).
    Examples: 'Visual Studio*', '*Office*', 'Adobe ?????'

.PARAMETER FilterConfigFile
    Path to a JSON file containing filter configuration with 'vendors' and/or 'applications' arrays.
    JSON entries also support wildcards in the same way as command-line parameters.

.PARAMETER NCDeviceDetailsPath
    [DEPRECATED] Use Setup-DeviceData.ps1 to configure N-Central and Dell API integration.
    Path to a CSV file containing device details including purchase dates.
    Expected columns: DeviceID, DeviceName, SerialNumber, LastSeen, PurchaseDate, WarrantyExpires

.PARAMETER RefreshDeviceData
    Force refresh of device data cache from N-Central and Dell APIs.

.PARAMETER SkipDeviceData
    Skip device data enhancement (no warranty/purchase date information).

.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -ShowInBrowser
    
.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -FilterVendors @('Microsoft Corporation', 'Adobe Inc.') -ShowInBrowser
    
.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -FilterVendors @('Microsoft*', 'Autodesk*') -ShowInBrowser
    
.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -FilterApplications @('Google Chrome', 'Mozilla Firefox') -ShowInBrowser
    
.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -FilterApplications @('*Office*', 'Visual Studio*') -ShowInBrowser
    
.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -FilterConfigFile '.\filter-config.json' -ShowInBrowser
    
.EXAMPLE
    .\Generate-OptimizedPDQReport.ps1 -NCDeviceDetailsPath '.\NCDeviceDetails-20251001.csv' -ShowInBrowser
#>

[CmdletBinding()]
param(
    [string]$OutputPath = (Get-Location).Path,
    [switch]$ShowInBrowser,
    [string[]]$FilterVendors = @(),
    [string[]]$FilterApplications = @(),
    [string]$FilterConfigFile = "",
    [string]$NCDeviceDetailsPath = "",
    [switch]$RefreshDeviceData,
    [switch]$SkipDeviceData,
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
. (Join-Path $PSScriptRoot "Helpers\DeviceLookupHelpers.ps1")

# Function to get active directory devices
function Get-ActiveDirectoryDevices {
    $thirtyDaysAgo = (Get-Date).AddDays(-30)
    Get-ADComputer -Filter * -SearchBase "OU=Inventory Workstations,DC=Inventory,DC=local" -SearchScope Subtree -Properties LastLogonDate | Where-Object { $_.LastLogonDate -ge $thirtyDaysAgo } | Select-Object -ExpandProperty Name
}

# Process filter configuration
$filterConfig = @{
    Vendors = @()
    Applications = @()
}

# Load from JSON file if specified
if ($FilterConfigFile -and (Test-Path $FilterConfigFile)) {
    try {
        Write-Host "📄 Loading filter configuration from: $FilterConfigFile" -ForegroundColor Yellow
        $jsonConfig = Get-Content $FilterConfigFile -Raw | ConvertFrom-Json
        
        if ($jsonConfig.vendors) {
            $filterConfig.Vendors += $jsonConfig.vendors
        }
        if ($jsonConfig.applications) {
            $filterConfig.Applications += $jsonConfig.applications
        }
        
        Write-Host "✅ Filter config loaded: $($filterConfig.Vendors.Count) vendors, $($filterConfig.Applications.Count) applications" -ForegroundColor Green
    } catch {
        Write-Warning "⚠️ Failed to load filter config file: $($_.Exception.Message)"
    }
}

# Add command-line filters
if ($FilterVendors.Count -gt 0) {
    $filterConfig.Vendors += $FilterVendors
    Write-Host "📝 Added $($FilterVendors.Count) vendor filters from command line" -ForegroundColor Yellow
}

if ($FilterApplications.Count -gt 0) {
    $filterConfig.Applications += $FilterApplications
    Write-Host "📝 Added $($FilterApplications.Count) application filters from command line" -ForegroundColor Yellow
}

# Remove duplicates
$filterConfig.Vendors = $filterConfig.Vendors | Sort-Object -Unique
$filterConfig.Applications = $filterConfig.Applications | Sort-Object -Unique

# Display active filters
if ($filterConfig.Vendors.Count -gt 0 -or $filterConfig.Applications.Count -gt 0) {
    Write-Host "`n🔍 Active Filters:" -ForegroundColor Cyan
    if ($filterConfig.Vendors.Count -gt 0) {
        Write-Host "   📦 Vendors: $($filterConfig.Vendors -join ', ')" -ForegroundColor White
    }
    if ($filterConfig.Applications.Count -gt 0) {
        Write-Host "   🔧 Applications: $($filterConfig.Applications -join ', ')" -ForegroundColor White
    }
    Write-Host ""
}

try {
    Write-Host "🔍 Connecting to PDQ Inventory..." -ForegroundColor Green
    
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
    $diskDrives = Get-PdqDatabaseData -Product 'Inventory' -Table 'DiskDrives'
    
    Write-Host "📊 Processing $($computers.Count) computers and $($applications.Count) applications..." -ForegroundColor Green
    
    # Create lookup table for performance
    $computerLookup = @{}
    $computers | ForEach-Object { $computerLookup[$_.ComputerId] = $_ }
    
    # Create disk lookup table - use physical drives, focusing on PHYSICALDRIVE0 (primary drive)
    $primaryDiskLookup = @{}
    $allDisksLookup = @{}
    
    # Also need LogicalDisks to get free space information
    $logicalDisks = Get-PdqDatabaseData -Product 'Inventory' -Table 'LogicalDisks'
    
    # Create lookup for C: drive free space (in GB for simplicity)
    $cDriveFreeSpace = @{}
    $logicalDisks | Where-Object { $_.Size -gt 0 -and $_.LogicalDeviceId -match '^C:?' } | ForEach-Object {
        if ($_.FreeSpace) {
            $cDriveFreeSpace[$_.ComputerId] = [math]::Round($_.FreeSpace / 1GB, 1)
        }
    }
    
    Write-Host "📊 Found C: drive free space data for $($cDriveFreeSpace.Keys.Count) computers" -ForegroundColor Cyan
    if ($cDriveFreeSpace.Keys.Count -gt 0) {
        $sampleComputers = ($cDriveFreeSpace.Keys | Select-Object -First 3) -join ', '
        Write-Host "   Sample ComputerIds with data: $sampleComputers" -ForegroundColor Gray
    }
    
    $diskDrives | Where-Object { $_.Size -gt 0 } | ForEach-Object {
        $diskInfo = @{
            DeviceId = $_.DiskDeviceId
            SizeGB = [math]::Round($_.Size / 1GB, 1)
            Model = $_.Model
            PhysicalDiskType = $_.PhysicalDiskType
        }
        
        # Store all disks for reference
        if (-not $allDisksLookup.ContainsKey($_.ComputerId)) {
            $allDisksLookup[$_.ComputerId] = @()
        }
        $allDisksLookup[$_.ComputerId] += $diskInfo
        
        # Store only PHYSICALDRIVE0 as the primary drive
        if ($_.DiskDeviceId -like '*PHYSICALDRIVE0*') {
            $primaryDiskLookup[$_.ComputerId] = $diskInfo
        }
    }
    
    Write-Host "📊 Found $($primaryDiskLookup.Keys.Count) computers with primary drive data" -ForegroundColor Cyan
    
    # Filter to active computers
    $activeComputers = $computers | Where-Object { $_.Name -and $_.Name.Trim() -ne "" }
    
    # Create enhanced application data with filtering
    $enhancedApps = $applications | ForEach-Object {
        $computer = $computerLookup[$_.ComputerId]
        $computerName = if ($computer -and $computer.Name) { $computer.Name } else { "Unknown" }
        
        # Create the application object
        $appObject = [PSCustomObject]@{
            ComputerName = $computerName
            ApplicationName = $_.Name
            Version = $_.Version
            Publisher = $_.Publisher
            InstallDate = $_.InstallDate
            DaysOld = if($_.InstallDate){try{((Get-Date) - [datetime]$_.InstallDate).Days}catch{"Unknown"}}else{"Unknown"}
        }
        
        # Apply filters if specified
        $includeApp = $true
        
        # Filter by vendors if specified
        if ($filterConfig.Vendors.Count -gt 0) {
            $vendorMatch = $false
            foreach ($vendor in $filterConfig.Vendors) {
                if ($appObject.Publisher) {
                    # If vendor filter already contains wildcards, use as-is
                    # Otherwise, wrap with wildcards for partial matching
                    $vendorPattern = if ($vendor -match '[*?]') { $vendor } else { "*$vendor*" }
                    
                    if ($appObject.Publisher -like $vendorPattern) {
                        $vendorMatch = $true
                        break
                    }
                }
            }
            if (-not $vendorMatch) {
                $includeApp = $false
            }
        }
        
        # Filter by applications if specified
        if ($includeApp -and $filterConfig.Applications.Count -gt 0) {
            $appMatch = $false
            foreach ($app in $filterConfig.Applications) {
                if ($appObject.ApplicationName) {
                    # If application filter already contains wildcards, use as-is
                    # Otherwise, wrap with wildcards for partial matching
                    $appPattern = if ($app -match '[*?]') { $app } else { "*$app*" }
                    
                    if ($appObject.ApplicationName -like $appPattern) {
                        $appMatch = $true
                        break
                    }
                }
            }
            if (-not $appMatch) {
                $includeApp = $false
            }
        }
        
        # Return the object only if it passes filters
        if ($includeApp) {
            $appObject
        }
    }
    
    # Calculate key statistics
    $totalComputers = $activeComputers.Count
    $onlineComputers = ($activeComputers | Where-Object { $_.IsOnline -eq 1 }).Count
    $totalApplications = $enhancedApps.Count
    $uniqueApplications = ($enhancedApps | Group-Object ApplicationName).Count
    $recentCount = ($enhancedApps | Where-Object { 
        try { $_.InstallDate -and [datetime]$_.InstallDate -gt (Get-Date).AddDays(-30) } catch { $false }
    }).Count
    
    # Prepare chart data properly
    $topApps = $enhancedApps | Group-Object ApplicationName | 
        Sort-Object Count -Descending | 
        Select-Object -First 10 @{n="Application";e={$_.Name}}, @{n="Count";e={$_.Count}}
    
    $osDistribution = $activeComputers | Where-Object { $_.OSName } | 
        Group-Object OSName | Sort-Object Count -Descending | 
        Select-Object @{n="OS";e={$_.Name}}, @{n="Count";e={$_.Count}}
    
    $publisherStats = $enhancedApps | Where-Object { $_.Publisher -and $_.Publisher.Trim() -ne "" } | 
        Group-Object Publisher | Sort-Object Count -Descending | Select-Object -First 10 @{n="Publisher";e={$_.Name}}, @{n="Count";e={$_.Count}}
    
    $recentInstalls = $enhancedApps | Where-Object { 
        try { $_.InstallDate -and [datetime]$_.InstallDate -gt (Get-Date).AddDays(-30) } catch { $false }
    } | Sort-Object InstallDate -Descending | Select-Object -First 50
    
    # Drive size distribution by ranges
    $driveSizeRanges = @{
        '1-300 GB' = 0
        '301-600 GB' = 0
        '601-1100 GB' = 0
        'Above 1101 GB' = 0
        'Unknown' = 0
    }
    
    # Count only PHYSICALDRIVE0 (primary system drives) for distribution
    $computersWithPrimaryDrive = 0
    
    foreach ($computerId in $primaryDiskLookup.Keys) {
        $primaryDrive = $primaryDiskLookup[$computerId]
        
        if ($primaryDrive) {
            $computersWithPrimaryDrive++
            $sizeGB = $primaryDrive.SizeGB
            if ($sizeGB -ge 1 -and $sizeGB -le 300) {
                $driveSizeRanges['1-300 GB']++
            } elseif ($sizeGB -ge 301 -and $sizeGB -le 600) {
                $driveSizeRanges['301-600 GB']++
            } elseif ($sizeGB -ge 601 -and $sizeGB -le 1100) {
                $driveSizeRanges['601-1100 GB']++
            } elseif ($sizeGB -gt 1100) {
                $driveSizeRanges['Above 1101 GB']++
            }
        }
    }
    
    # Unknown = computers without primary drive data
    $driveSizeRanges['Unknown'] = $activeComputers.Count - $computersWithPrimaryDrive
    
    $driveSizeDistribution = @(
        [PSCustomObject]@{Range='1-300 GB'; Count=$driveSizeRanges['1-300 GB']}
        [PSCustomObject]@{Range='301-600 GB'; Count=$driveSizeRanges['301-600 GB']}
        [PSCustomObject]@{Range='601-1100 GB'; Count=$driveSizeRanges['601-1100 GB']}
        [PSCustomObject]@{Range='Above 1101 GB'; Count=$driveSizeRanges['Above 1101 GB']}
        [PSCustomObject]@{Range='Unknown'; Count=$driveSizeRanges['Unknown']}
    )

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
    
    Write-Host "🎨 Creating optimized HTML report..." -ForegroundColor Green
    
    # Create report filename with filter indication
    $reportSuffix = if ($filterConfig.Vendors.Count -gt 0 -or $filterConfig.Applications.Count -gt 0) { "-Filtered" } else { "" }
    $reportPath = Join-Path $OutputPath "PDQ-Optimized-Report$reportSuffix-$(Get-Date -Format 'yyyy-MM-dd-HHmm').html"
    
    $reportTitle = if ($filterConfig.Vendors.Count -gt 0 -or $filterConfig.Applications.Count -gt 0) { 
        "PDQ Inventory Application Report (Filtered)" 
    } else { 
        "PDQ Inventory Application Report" 
    }
    
    New-HTML -TitleText $reportTitle -Online -FilePath $reportPath {
        
        New-HTMLHeader {
            $headerTitle = if ($filterConfig.Vendors.Count -gt 0 -or $filterConfig.Applications.Count -gt 0) { 
                "🏢 PDQ Inventory Application Installation Report (Filtered)" 
            } else { 
                "🏢 PDQ Inventory Application Installation Report" 
            }
            
            New-HTMLText -Text $headerTitle -FontSize 32 -FontWeight bold -Color "#2c3e50"
            New-HTMLText -Text "Comprehensive Application Analysis" -FontSize 18 -Color "#34495e"
            New-HTMLText -Text "Generated: $(Get-Date -Format 'dddd, MMMM dd, yyyy at h:mm tt')" -FontSize 14 -Color "#7f8c8d"
            
            # Show active filters in header
            if ($filterConfig.Vendors.Count -gt 0 -or $filterConfig.Applications.Count -gt 0) {
                New-HTMLText -Text "🔍 Active Filters Applied" -FontSize 16 -FontWeight bold -Color "#e74c3c"
                if ($filterConfig.Vendors.Count -gt 0) {
                    New-HTMLText -Text "📦 Filtered Vendors: $($filterConfig.Vendors -join ', ')" -FontSize 12 -Color "#8e44ad"
                }
                if ($filterConfig.Applications.Count -gt 0) {
                    New-HTMLText -Text "🔧 Filtered Applications: $($filterConfig.Applications -join ', ')" -FontSize 12 -Color "#8e44ad"
                }
            }
        }
        
        # Executive Dashboard
        New-HTMLSection -HeaderText "📊 Executive Dashboard" -HeaderBackGroundColor "#2c3e50" -HeaderTextColor White {
            New-HTMLPanel {
                New-HTMLText -Text "$totalComputers" -FontSize 40 -FontWeight bold -Color "#3498db" -Alignment center
                New-HTMLText -Text "Total Computers" -FontSize 14 -Color "#7f8c8d" -Alignment center
            }
            New-HTMLPanel {
                New-HTMLText -Text "$onlineComputers" -FontSize 40 -FontWeight bold -Color "#27ae60" -Alignment center
                New-HTMLText -Text "Online Now" -FontSize 14 -Color "#7f8c8d" -Alignment center
            }
            New-HTMLPanel {
                New-HTMLText -Text "$totalApplications" -FontSize 40 -FontWeight bold -Color "#e67e22" -Alignment center
                New-HTMLText -Text "Total Installs" -FontSize 14 -Color "#7f8c8d" -Alignment center
            }
            New-HTMLPanel {
                New-HTMLText -Text "$uniqueApplications" -FontSize 40 -FontWeight bold -Color "#9b59b6" -Alignment center
                New-HTMLText -Text "Unique Apps" -FontSize 14 -Color "#7f8c8d" -Alignment center
            }
            New-HTMLPanel {
                New-HTMLText -Text "$recentCount" -FontSize 40 -FontWeight bold -Color "#e74c3c" -Alignment center
                New-HTMLText -Text "Recent (30d)" -FontSize 14 -Color "#7f8c8d" -Alignment center
            }
        }
        
        # Top Applications
        if ($topApps.Count -gt 0) {
            New-HTMLSection -HeaderText "🏆 Most Installed Applications" -HeaderBackGroundColor "#27ae60" -HeaderTextColor White {
                New-HTMLChart -Title "Top 10 Applications by Installation Count" {
                    New-ChartBarOptions -Type bar
                    foreach ($app in $topApps) {
                        New-ChartBar -Name $app.Application -Value $app.Count
                    }
                }
                
                New-HTMLTable -DataTable $topApps -Title "Application Deployment Statistics"
            }
        }
        
        # Operating System Distribution
        if ($osDistribution.Count -gt 0) {
            New-HTMLSection -HeaderText "🖥️ Operating System Distribution" -HeaderBackGroundColor "#3498db" -HeaderTextColor White {
                New-HTMLChart -Title "Operating System Distribution" {
                    foreach ($os in $osDistribution) {
                        New-ChartPie -Name $os.OS -Value $os.Count
                    }
                }
                
                New-HTMLTable -DataTable $osDistribution -Title "OS Statistics"
            }
        }
        
        # Drive Size Distribution
        if ($driveSizeDistribution.Count -gt 0 -and ($driveSizeDistribution | Measure-Object -Property Count -Sum).Sum -gt 0) {
            New-HTMLSection -HeaderText "💾 Primary Drive (C:) Size Distribution" -HeaderBackGroundColor "#16a085" -HeaderTextColor White {
                New-HTMLChart -Title "Primary Drive (C:) Size Distribution by Range" {
                    New-ChartBarOptions -Type bar
                    foreach ($range in $driveSizeDistribution) {
                        New-ChartBar -Name $range.Range -Value $range.Count
                    }
                }
                
                New-HTMLTable -DataTable $driveSizeDistribution -Title "Drive Size Statistics"
            }
        }
        
        # Publisher Analysis
        if ($publisherStats.Count -gt 0) {
            New-HTMLSection -HeaderText "🏢 Top Software Publishers" -HeaderBackGroundColor "#9b59b6" -HeaderTextColor White {
                New-HTMLChart -Title "Top 10 Publishers by Application Count" {
                    New-ChartBarOptions -Type bar
                    foreach ($pub in $publisherStats) {
                        New-ChartBar -Name $pub.Publisher -Value $pub.Count
                    }
                }
                
                New-HTMLTable -DataTable $publisherStats -Title "Publisher Statistics"
            }
        }
        
        # Recent Installations
        if ($recentInstalls.Count -gt 0) {
            New-HTMLSection -HeaderText "🕐 Recent Installations (Last 30 Days)" -HeaderBackGroundColor "#e67e22" -HeaderTextColor White {
                New-HTMLText -Text "📈 $($recentInstalls.Count) applications installed in the last 30 days" -FontSize 18 -FontWeight bold -Color "#2c3e50"
                
                New-HTMLTable -DataTable $recentInstalls -Title "Recently Installed Applications"
            }
        } else {
            New-HTMLSection -HeaderText "🕐 Recent Installations (Last 30 Days)" -HeaderBackGroundColor "#95a5a6" -HeaderTextColor White {
                New-HTMLText -Text "ℹ️ No applications installed in the last 30 days" -FontSize 16 -Color "#7f8c8d"
            }
        }
        
        # Computer Summary Table
        New-HTMLSection -HeaderText "💻 Computer Inventory Summary" -HeaderBackGroundColor "#34495e" -HeaderTextColor White {
            $computerSummary = $activeComputers | Select-Object @{n="Computer";e={$_.Name}},
                @{n="Status";e={if($_.IsOnline -eq 1){"🟢 Online"}else{"🔴 Offline"}}},
                @{n="Operating_System";e={$_.OSName}},
                @{n="Purchase_Date";e={
                    $purchaseInfo = $null
                    # Try lookup by computer name first, then by serial number
                    if ($purchaseDateLookup[$_.Name]) {
                        $purchaseInfo = $purchaseDateLookup[$_.Name]
                    } elseif ($_.SerialNumber -and $purchaseDateLookup[$_.SerialNumber]) {
                        $purchaseInfo = $purchaseDateLookup[$_.SerialNumber]
                    }
                    
                    if ($purchaseInfo -and $purchaseInfo.PurchaseDate -and $purchaseInfo.PurchaseDate.Trim() -ne "") {
                        try {
                            $purchaseDate = [datetime]::Parse($purchaseInfo.PurchaseDate)
                            $purchaseDate.ToString("yyyy-MM-dd")
                        } catch {
                            $purchaseInfo.PurchaseDate
                        }
                    } else {
                        "Not Available"
                    }
                }},
                @{n="Warranty_Expires";e={
                    $purchaseInfo = $null
                    # Try lookup by computer name first, then by serial number
                    if ($purchaseDateLookup[$_.Name]) {
                        $purchaseInfo = $purchaseDateLookup[$_.Name]
                    } elseif ($_.SerialNumber -and $purchaseDateLookup[$_.SerialNumber]) {
                        $purchaseInfo = $purchaseDateLookup[$_.SerialNumber]
                    }
                    
                    if ($purchaseInfo -and $purchaseInfo.WarrantyExpires -and $purchaseInfo.WarrantyExpires.Trim() -ne "") {
                        try {
                            $warrantyDate = [datetime]::Parse($purchaseInfo.WarrantyExpires)
                            $warrantyDate.ToString("yyyy-MM-dd")
                        } catch {
                            $purchaseInfo.WarrantyExpires
                        }
                    } else {
                        "Not Available"
                    }
                }},
                @{n="Last_Successful_Scan";e={$_.SuccessfulScanDate}},
                @{n="Memory_GB";e={if($_.Memory){[math]::Round($_.Memory / 1GB, 1)}else{"Unknown"}}},
                @{n="Primary_Drive_Size_GB";e={
                    if ($primaryDiskLookup[$_.ComputerId]) {
                        $primaryDiskLookup[$_.ComputerId].SizeGB
                    } else {
                        "No Data"
                    }
                }},
                @{n="C_Drive_Free_GB";e={
                    if ($cDriveFreeSpace.ContainsKey($_.ComputerId)) {
                        $cDriveFreeSpace[$_.ComputerId]
                    } else {
                        "No Data"
                    }
                }},
                @{n="Model";e={$_.Model}},
                @{n="Serial_Number";e={$_.SerialNumber}}
            
            $purchaseDataNote = if ($purchaseDateLookup.Count -gt 0) {
                "Enhanced with purchase date information from NCDeviceDetails"
            } else {
                "Standard inventory (no purchase date enhancement)"
            }
            
            New-HTMLTable -DataTable $computerSummary -Title "Complete Computer Inventory ($($activeComputers.Count) computers) - $purchaseDataNote"
        }
        
        # Complete Application Inventory
        New-HTMLSection -HeaderText "📋 Complete Application Inventory" -HeaderBackGroundColor "#7f8c8d" -HeaderTextColor White {
            New-HTMLText -Text "🔍 Complete searchable inventory of all $($enhancedApps.Count) application installations" -FontSize 16 -Color "#2c3e50"
            
            New-HTMLTable -DataTable $enhancedApps -Title "All Installed Applications"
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
            New-HTMLText -Text "PDQ Inventory Application Installation Report" -FontSize 14 -FontWeight bold -Color "#34495e" -Alignment center
            New-HTMLText -Text "Generated using PdqStuff and PSWriteHTML PowerShell modules" -FontSize 12 -Color "#7f8c8d" -Alignment center
            New-HTMLText -Text "Report created: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -FontSize 10 -Color "#95a5a6" -Alignment center
        }
    }
    
    Write-Host "✅ Optimized report generated successfully!" -ForegroundColor Green
    Write-Host "📄 Location: $reportPath" -ForegroundColor Yellow
    
    Write-Host "`n📊 Final Report Summary:" -ForegroundColor Cyan
    Write-Host "   • Computers: $totalComputers ($onlineComputers online, $($totalComputers - $onlineComputers) offline)" -ForegroundColor White
    Write-Host "   • Applications: $totalApplications installations" -ForegroundColor White
    Write-Host "   • Unique applications: $uniqueApplications" -ForegroundColor White
    Write-Host "   • Recent installations: $recentCount (last 30 days)" -ForegroundColor White
    Write-Host "   • Operating systems: $($osDistribution.Count) different OS versions" -ForegroundColor White
    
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
