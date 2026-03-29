<#
.SYNOPSIS
    Device Data API Module - Integrates N-Central and Dell TechDirect warranty data
    
.DESCRIPTION
    This module provides functions to retrieve device information from N-Central
    and warranty information from Dell TechDirect API, with local caching for performance.
#>

# Module variables
$script:ModuleRoot = Split-Path -Parent $PSScriptRoot
$script:ConfigPath = Join-Path $script:ModuleRoot "Config\device-data-config.json"
$script:CachePath = Join-Path $script:ModuleRoot "Cache\device-data-cache.csv"
$script:Config = $null
$script:DellTokenCache = $null
$script:DellTokenExpiry = $null

#region Configuration Management

function Get-DeviceDataConfig {
    <#
    .SYNOPSIS
        Reads the device data configuration file.
    #>
    [CmdletBinding()]
    param()
    
    if (-not (Test-Path $script:ConfigPath)) {
        return $null
    }
    
    try {
        $config = Get-Content $script:ConfigPath -Raw | ConvertFrom-Json
        $script:Config = $config
        return $config
    } catch {
        Write-Warning "Failed to read config: $($_.Exception.Message)"
        return $null
    }
}

function Set-DeviceDataConfig {
    <#
    .SYNOPSIS
        Saves the device data configuration file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable]$Configuration
    )
    
    try {
        $Configuration | ConvertTo-Json -Depth 10 | Out-File $script:ConfigPath -Encoding UTF8 -Force
        $script:Config = $Configuration
        Write-Verbose "Configuration saved to $script:ConfigPath"
        return $true
    } catch {
        Write-Error "Failed to save config: $($_.Exception.Message)"
        return $false
    }
}

function Initialize-DeviceDataConfig {
    <#
    .SYNOPSIS
        Interactive setup for N-Central and Dell API credentials.
    #>
    [CmdletBinding()]
    param(
        [string]$NCentralServer,
        [string]$NCentralJWT,
        [string]$DellClientID,
        [string]$DellClientSecret,
        [string]$NCentralCustomerName = "Your Customer Name",
        [int]$CacheMaxAgeHours = 24
    )
    
    Write-Host "🔧 Device Data API Configuration" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    
    # Prompt for N-Central details if not provided
    if (-not $NCentralServer) {
        $NCentralServer = Read-Host "Enter N-Central server FQDN (e.g., n-central.example.com)"
    }
    
    if (-not $NCentralJWT) {
        $NCentralJWT = Read-Host "Enter N-Central JWT token"
    }
    
    # Prompt for Dell API credentials if not provided
    if (-not $DellClientID) {
        $DellClientID = Read-Host "Enter Dell TechDirect Client ID (API Key)"
    }
    
    if (-not $DellClientSecret) {
        $DellClientSecret = Read-Host "Enter Dell TechDirect Client Secret"
    }
    
    # Create configuration object
    $config = @{
        NCentral = @{
            ServerFQDN = $NCentralServer
            JWT = $NCentralJWT
            CustomerName = $NCentralCustomerName
        }
        Dell = @{
            ClientID = $DellClientID
            ClientSecret = $DellClientSecret
            TokenEndpoint = "https://apigtwb2c.us.dell.com/auth/oauth/v2/token"
            WarrantyEndpoint = "https://apigtwb2c.us.dell.com/PROD/sbil/eapi/v5/asset-entitlements"
        }
        Cache = @{
            MaxAgeHours = $CacheMaxAgeHours
            LastUpdate = $null
        }
    }
    
    # Test N-Central connection
    Write-Host "`n🔍 Testing N-Central connection..." -ForegroundColor Cyan
    try {
        Import-Module PS-NCentral -ErrorAction Stop
        $connection = New-NCentralConnection -ServerFQDN $NCentralServer -JWT $NCentralJWT -ErrorAction Stop
        
        if ($connection.IsConnected) {
            Write-Host "✅ N-Central connection successful (Version: $($connection.NCVersion))" -ForegroundColor Green
        } else {
            throw "Connection failed"
        }
    } catch {
        Write-Error "❌ N-Central connection failed: $($_.Exception.Message)"
        return $false
    }
    
    # Test Dell API connection
    Write-Host "`n🔍 Testing Dell TechDirect API connection..." -ForegroundColor Cyan
    try {
        $token = Get-DellOAuthToken -ClientID $DellClientID -ClientSecret $DellClientSecret
        if ($token) {
            Write-Host "✅ Dell API connection successful" -ForegroundColor Green
        } else {
            throw "Failed to get token"
        }
    } catch {
        Write-Error "❌ Dell API connection failed: $($_.Exception.Message)"
        return $false
    }
    
    # Save configuration
    $saved = Set-DeviceDataConfig -Configuration $config
    
    if ($saved) {
        Write-Host "`n✅ Configuration saved successfully!" -ForegroundColor Green
        Write-Host "📁 Config file: $script:ConfigPath" -ForegroundColor Yellow
        return $true
    } else {
        return $false
    }
}

#endregion

#region Dell TechDirect API

function Get-DellOAuthToken {
    <#
    .SYNOPSIS
        Gets OAuth token for Dell TechDirect API with caching.
    #>
    [CmdletBinding()]
    param(
        [string]$ClientID,
        [string]$ClientSecret
    )
    
    # Check if we have a cached token that's still valid
    if ($script:DellTokenCache -and $script:DellTokenExpiry -and (Get-Date) -lt $script:DellTokenExpiry) {
        Write-Verbose "Using cached Dell OAuth token"
        return $script:DellTokenCache
    }
    
    # Load config if parameters not provided
    if (-not $ClientID -or -not $ClientSecret) {
        $config = Get-DeviceDataConfig
        if (-not $config) {
            throw "No configuration found. Run Initialize-DeviceDataConfig first."
        }
        $ClientID = $config.Dell.ClientID
        $ClientSecret = $config.Dell.ClientSecret
        $tokenEndpoint = $config.Dell.TokenEndpoint
    } else {
        $tokenEndpoint = "https://apigtwb2c.us.dell.com/auth/oauth/v2/token"
    }
    
    try {
        $body = @{
            grant_type = "client_credentials"
            client_id = $ClientID
            client_secret = $ClientSecret
        }
        
        $response = Invoke-RestMethod -Uri $tokenEndpoint -Method Post -Body $body -ContentType "application/x-www-form-urlencoded" -ErrorAction Stop
        
        # Cache the token (expires in 3600 seconds / 1 hour)
        $script:DellTokenCache = $response.access_token
        $script:DellTokenExpiry = (Get-Date).AddSeconds(3600)
        
        Write-Verbose "Dell OAuth token obtained and cached"
        return $response.access_token
        
    } catch {
        Write-Error "Failed to get Dell OAuth token: $($_.Exception.Message)"
        return $null
    }
}

function Get-DellWarrantyInfo {
    <#
    .SYNOPSIS
        Gets warranty information for Dell service tags.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string[]]$ServiceTags
    )
    
    # Get OAuth token
    $token = Get-DellOAuthToken
    if (-not $token) {
        Write-Error "Could not obtain Dell OAuth token"
        return $null
    }
    
    $config = Get-DeviceDataConfig
    $warrantyEndpoint = $config.Dell.WarrantyEndpoint
    
    # Dell API allows up to 100 service tags per request
    $results = @()
    $batches = [System.Collections.ArrayList]::new()
    
    for ($i = 0; $i -lt $ServiceTags.Count; $i += 100) {
        $batch = $ServiceTags[$i..[Math]::Min($i + 99, $ServiceTags.Count - 1)]
        $null = $batches.Add($batch)
    }
    
    foreach ($batch in $batches) {
        $serviceTagsParam = ($batch -join ',').ToLower()
        $uri = "$warrantyEndpoint`?servicetags=$serviceTagsParam"
        
        $headers = @{
            "Authorization" = "Bearer $token"
            "Accept" = "application/json"
        }
        
        try {
            Write-Verbose "Querying Dell API for $($batch.Count) service tags"
            $response = Invoke-RestMethod -Uri $uri -Headers $headers -Method Get -ErrorAction Stop
            
            if ($response) {
                $results += $response
            }
            
            # Rate limiting - brief pause between batches
            if ($batches.Count -gt 1) {
                Start-Sleep -Milliseconds 500
            }
            
        } catch {
            Write-Warning "Failed to get warranty info for batch: $($_.Exception.Message)"
        }
    }
    
    return $results
}

#endregion

#region N-Central Integration

function Get-NCentralDeviceData {
    <#
    .SYNOPSIS
        Gets device data from N-Central including serial numbers.
    #>
    [CmdletBinding()]
    param(
        [string]$CustomerName
    )
    
    $config = Get-DeviceDataConfig
    if (-not $config) {
        throw "No configuration found. Run Initialize-DeviceDataConfig first."
    }
    
    if (-not $CustomerName) {
        $CustomerName = $config.NCentral.CustomerName
    }
    
    try {
        # Import and connect
        Import-Module PS-NCentral -ErrorAction Stop
        $null = New-NCentralConnection -ServerFQDN $config.NCentral.ServerFQDN -JWT $config.NCentral.JWT -ErrorAction Stop
        
        # Get customer
        $customers = Get-NCCustomerList
        $customer = $customers | Where-Object { $_.customername -like "*$CustomerName*" } | Select-Object -First 1
        
        if (-not $customer) {
            throw "Customer '$CustomerName' not found in N-Central"
        }
        
        Write-Verbose "Found customer: $($customer.customername) (ID: $($customer.customerid))"
        
        # Get devices
        $devices = Get-NCDeviceList -CustomerIDs $customer.customerid
        Write-Verbose "Retrieved $($devices.Count) devices from N-Central"
        
        # Get detailed info for Windows devices only (for performance)
        $windowsDevices = $devices | Where-Object { 
            $_.deviceclass -eq 'Workstations - Windows' -or $_.deviceclass -eq 'Laptop - Windows'
        }
        
        Write-Verbose "Processing $($windowsDevices.Count) Windows devices"
        
        $deviceData = @()
        foreach ($device in $windowsDevices) {
            try {
                # Get device object to retrieve serial number
                $deviceObj = Get-NCDeviceObject -DeviceIDs $device.deviceid -ErrorAction Stop
                
                $deviceData += [PSCustomObject]@{
                    DeviceID = $device.deviceid
                    DeviceName = $device.longname
                    SerialNumber = $deviceObj.computersystem.serialnumber
                    Manufacturer = $deviceObj.computersystem.manufacturer
                    Model = $deviceObj.computersystem.model
                    LastLoggedInUser = $device.lastloggedinuser
                    DeviceClass = $device.deviceclass
                    OSName = $device.supportedos
                }
            } catch {
                Write-Warning "Could not get details for device $($device.longname): $($_.Exception.Message)"
            }
        }
        
        return $deviceData
        
    } catch {
        Write-Error "Failed to get N-Central device data: $($_.Exception.Message)"
        return $null
    }
}

#endregion

#region Cache Management

function Export-DeviceDataCache {
    <#
    .SYNOPSIS
        Exports device data to CSV cache.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [array]$DeviceData
    )
    
    try {
        $DeviceData | Export-Csv -Path $script:CachePath -NoTypeInformation -Encoding UTF8 -Force
        
        # Update config with cache timestamp
        $config = Get-DeviceDataConfig
        if ($config) {
            # Convert PSCustomObject to hashtable for modification
            $configHash = @{
                NCentral = @{
                    ServerFQDN = $config.NCentral.ServerFQDN
                    JWT = $config.NCentral.JWT
                    CustomerName = $config.NCentral.CustomerName
                }
                Dell = @{
                    ClientID = $config.Dell.ClientID
                    ClientSecret = $config.Dell.ClientSecret
                    TokenEndpoint = $config.Dell.TokenEndpoint
                    WarrantyEndpoint = $config.Dell.WarrantyEndpoint
                }
                Cache = @{
                    MaxAgeHours = $config.Cache.MaxAgeHours
                    LastUpdate = (Get-Date).ToString("o")
                }
            }
            Set-DeviceDataConfig -Configuration $configHash | Out-Null
        }
        
        Write-Verbose "Cache exported to $script:CachePath"
        return $true
    } catch {
        Write-Error "Failed to export cache: $($_.Exception.Message)"
        return $false
    }
}

function Import-DeviceDataCache {
    <#
    .SYNOPSIS
        Imports device data from CSV cache.
    #>
    [CmdletBinding()]
    param()
    
    if (-not (Test-Path $script:CachePath)) {
        Write-Verbose "No cache file found"
        return $null
    }
    
    try {
        $data = Import-Csv -Path $script:CachePath -Encoding UTF8
        Write-Verbose "Loaded $($data.Count) devices from cache"
        return $data
    } catch {
        Write-Warning "Failed to import cache: $($_.Exception.Message)"
        return $null
    }
}

function Test-DeviceDataCacheAge {
    <#
    .SYNOPSIS
        Checks if cache is stale based on MaxAgeHours setting.
    #>
    [CmdletBinding()]
    param()
    
    $config = Get-DeviceDataConfig
    if (-not $config -or -not $config.Cache.LastUpdate) {
        return $true # Cache is stale (doesn't exist)
    }
    
    try {
        $lastUpdate = [datetime]::Parse($config.Cache.LastUpdate)
        $maxAge = [timespan]::FromHours($config.Cache.MaxAgeHours)
        $age = (Get-Date) - $lastUpdate
        
        $isStale = $age -gt $maxAge
        Write-Verbose "Cache age: $($age.TotalHours.ToString('F1')) hours (Max: $($config.Cache.MaxAgeHours) hours) - Stale: $isStale"
        
        return $isStale
    } catch {
        Write-Warning "Failed to check cache age: $($_.Exception.Message)"
        return $true # Assume stale on error
    }
}

function Update-DeviceDataCache {
    <#
    .SYNOPSIS
        Updates the device data cache from N-Central and Dell APIs.
    #>
    [CmdletBinding()]
    param(
        [switch]$Force
    )
    
    Write-Host "🔄 Updating device data cache..." -ForegroundColor Cyan
    
    # Check if update is needed
    if (-not $Force) {
        $isStale = Test-DeviceDataCacheAge
        if (-not $isStale) {
            Write-Host "✅ Cache is fresh, no update needed" -ForegroundColor Green
            return $true
        }
    }
    
    # Get N-Central device data
    Write-Host "📋 Retrieving devices from N-Central..." -ForegroundColor Cyan
    $ncDevices = Get-NCentralDeviceData
    
    if (-not $ncDevices -or $ncDevices.Count -eq 0) {
        Write-Error "❌ No devices retrieved from N-Central"
        return $false
    }
    
    Write-Host "✅ Retrieved $($ncDevices.Count) devices from N-Central" -ForegroundColor Green
    
    # Get Dell service tags (only Dell devices)
    $dellDevices = $ncDevices | Where-Object { $_.Manufacturer -like "*Dell*" -and $_.SerialNumber }
    $serviceTags = $dellDevices | Select-Object -ExpandProperty SerialNumber | Where-Object { $_ }
    
    if ($serviceTags.Count -gt 0) {
        Write-Host "📋 Retrieving warranty info for $($serviceTags.Count) Dell devices..." -ForegroundColor Cyan
        $warrantyData = Get-DellWarrantyInfo -ServiceTags $serviceTags
        
        if ($warrantyData) {
            Write-Host "✅ Retrieved warranty info for $($warrantyData.Count) devices" -ForegroundColor Green
            
            # Create lookup table for warranty data
            $warrantyLookup = @{}
            foreach ($warranty in $warrantyData) {
                $warrantyLookup[$warranty.serviceTag.ToUpper()] = $warranty
            }
            
            # Enhance device data with warranty info - rebuild objects to ensure properties persist
            $enhancedDevices = @()
            foreach ($device in $ncDevices) {
                $shipDate = $null
                $warrantyExpires = $null
                
                if ($device.SerialNumber) {
                    $warranty = $warrantyLookup[$device.SerialNumber.ToUpper()]
                    if ($warranty) {
                        $shipDate = $warranty.shipDate
                        
                        # Get the latest warranty end date
                        if ($warranty.entitlements) {
                            $warrantyExpires = ($warranty.entitlements | Sort-Object endDate -Descending | Select-Object -First 1).endDate
                        }
                    }
                }
                
                # Rebuild object with all properties
                $enhancedDevices += [PSCustomObject]@{
                    DeviceID = $device.DeviceID
                    DeviceName = $device.DeviceName
                    SerialNumber = $device.SerialNumber
                    Manufacturer = $device.Manufacturer
                    Model = $device.Model
                    LastLoggedInUser = $device.LastLoggedInUser
                    DeviceClass = $device.DeviceClass
                    OSName = $device.OSName
                    ShipDate = $shipDate
                    WarrantyExpires = $warrantyExpires
                }
            }
            
            # Replace original array with enhanced one
            $ncDevices = $enhancedDevices
        } else {
            Write-Warning "⚠️  Could not retrieve Dell warranty data"
        }
    } else {
        # No Dell devices - still need to add warranty columns to objects
        $enhancedDevices = @()
        foreach ($device in $ncDevices) {
            $enhancedDevices += [PSCustomObject]@{
                DeviceID = $device.DeviceID
                DeviceName = $device.DeviceName
                SerialNumber = $device.SerialNumber
                Manufacturer = $device.Manufacturer
                Model = $device.Model
                LastLoggedInUser = $device.LastLoggedInUser
                DeviceClass = $device.DeviceClass
                OSName = $device.OSName
                ShipDate = $null
                WarrantyExpires = $null
            }
        }
        $ncDevices = $enhancedDevices
    }
    
    # Export to cache
    Write-Host "💾 Saving cache..." -ForegroundColor Cyan
    $exported = Export-DeviceDataCache -DeviceData $ncDevices
    
    if ($exported) {
        Write-Host "✅ Cache updated successfully!" -ForegroundColor Green
        Write-Host "📁 Cache file: $script:CachePath" -ForegroundColor Yellow
        return $true
    } else {
        return $false
    }
}

#endregion

#region Main Integration Function

function Get-DeviceDataLookup {
    <#
    .SYNOPSIS
        Gets device data lookup table for PDQ reports (replaces Get-DevicePurchaseDateLookup).
    #>
    [CmdletBinding()]
    param(
        [switch]$RefreshCache,
        [switch]$SkipCache
    )
    
    $lookup = @{}
    
    # Skip cache entirely if requested
    if ($SkipCache) {
        Write-Verbose "Skipping device data enhancement"
        return $lookup
    }
    
    # Check if config exists
    $config = Get-DeviceDataConfig
    if (-not $config) {
        Write-Warning "⚠️ Device data not configured. Run Initialize-DeviceDataConfig or use CSV files."
        return $lookup
    }
    
    # Update cache if requested or if stale
    if ($RefreshCache -or (Test-DeviceDataCacheAge)) {
        Write-Verbose "Refreshing device data cache"
        $null = Update-DeviceDataCache
    }
    
    # Load from cache
    $deviceData = Import-DeviceDataCache
    
    if (-not $deviceData) {
        Write-Warning "⚠️ No cached device data available. Run Update-DeviceDataCache."
        return $lookup
    }
    
    # Build lookup table by DeviceName and SerialNumber
    foreach ($device in $deviceData) {
        $info = @{
            DeviceID = $device.DeviceID
            PurchaseDate = $device.ShipDate
            WarrantyExpires = $device.WarrantyExpires
            LastSeen = $device.LastLoggedInUser
            Manufacturer = $device.Manufacturer
            Model = $device.Model
        }
        
        # Lookup by device name
        if ($device.DeviceName) {
            $lookup[$device.DeviceName] = $info
        }
        
        # Lookup by serial number
        if ($device.SerialNumber) {
            $lookup[$device.SerialNumber] = $info
        }
    }
    
    Write-Verbose "Device data lookup table ready with $($deviceData.Count) devices"
    return $lookup
}

#endregion

# Export functions
Export-ModuleMember -Function @(
    'Get-DeviceDataConfig',
    'Set-DeviceDataConfig',
    'Initialize-DeviceDataConfig',
    'Get-NCentralDeviceData',
    'Get-DellWarrantyInfo',
    'Get-DellOAuthToken',
    'Update-DeviceDataCache',
    'Export-DeviceDataCache',
    'Get-DeviceDataLookup',
    'Test-DeviceDataCacheAge',
    'Import-DeviceDataCache'
)
