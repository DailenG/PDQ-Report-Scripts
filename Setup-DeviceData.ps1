#Requires -RunAsAdministrator

<#
.SYNOPSIS
    Setup script for Device Data Integration (N-Central + Dell Warranty).

.DESCRIPTION
    Interactive wizard to configure N-Central and Dell TechDirect API access
    for enhanced PDQ reporting with warranty and device information.

.EXAMPLE
    .\Setup-DeviceData.ps1
#>

[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"

try {
    Write-Host ""
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  🔧 Device Data Integration Setup" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "This wizard will configure:" -ForegroundColor White
    Write-Host "  • N-Central API connection for device inventory" -ForegroundColor Gray
    Write-Host "  • Dell TechDirect API for warranty information" -ForegroundColor Gray
    Write-Host ""
    
    # Import the module
    $modulePath = Join-Path $PSScriptRoot "Modules\DeviceDataAPI.psm1"
    if (-not (Test-Path $modulePath)) {
        Write-Error "❌ DeviceDataAPI module not found at: $modulePath"
        exit 1
    }
    
    Import-Module $modulePath -Force
    
    # Check for existing configuration
    $existingConfig = Get-DeviceDataConfig
    if ($existingConfig) {
        Write-Host "⚠️  Existing configuration found!" -ForegroundColor Yellow
        Write-Host ""
        $response = Read-Host "Do you want to reconfigure? This will overwrite existing settings. (y/N)"
        if ($response -notlike "y*") {
            Write-Host "Setup cancelled." -ForegroundColor Yellow
            exit 0
        }
    }
    
    Write-Host ""
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  📋 N-Central Configuration" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
    
    # Get N-Central configuration
    $ncServer = Read-Host "Enter N-Central server FQDN (e.g., n-central.yourdomain.com)"
    Write-Host ""
    Write-Host "💡 To get your JWT token:" -ForegroundColor Yellow
    Write-Host "   1. Log into N-Central web interface" -ForegroundColor Gray
    Write-Host "   2. Go to Administration > User Management > Users" -ForegroundColor Gray
    Write-Host "   3. Edit your user and generate/view JWT token" -ForegroundColor Gray
    Write-Host ""
    $ncJWT = Read-Host "Enter N-Central JWT token"
    
    Write-Host ""
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  🖥️ Dell TechDirect API Configuration" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "💡 To get Dell API credentials:" -ForegroundColor Yellow
    Write-Host "   1. Go to https://techdirect.dell.com/portal.30/Login.aspx" -ForegroundColor Gray
    Write-Host "   2. Navigate to API section" -ForegroundColor Gray
    Write-Host "   3. Generate Client ID and Client Secret" -ForegroundColor Gray
    Write-Host ""
    $dellClientID = Read-Host "Enter Dell TechDirect Client ID (API Key)"
    $dellClientSecret = Read-Host "Enter Dell TechDirect Client Secret"
    
    Write-Host ""
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  ⚙️ Additional Settings" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
    
    $defaultCustomer = "Your Customer Name"
    $customerName = Read-Host "Enter N-Central customer name (default: $defaultCustomer)"
    if ([string]::IsNullOrWhiteSpace($customerName)) {
        $customerName = $defaultCustomer
    }
    
    $defaultCacheAge = 24
    $cacheAgeInput = Read-Host "Cache refresh interval in hours (default: $defaultCacheAge)"
    $cacheAge = if ([string]::IsNullOrWhiteSpace($cacheAgeInput)) { $defaultCacheAge } else { [int]$cacheAgeInput }
    
    Write-Host ""
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host "  🔍 Testing Configuration" -ForegroundColor Cyan
    Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
    Write-Host ""
    
    # Initialize configuration (this will test connections)
    $success = Initialize-DeviceDataConfig `
        -NCentralServer $ncServer `
        -NCentralJWT $ncJWT `
        -DellClientID $dellClientID `
        -DellClientSecret $dellClientSecret `
        -NCentralCustomerName $customerName `
        -CacheMaxAgeHours $cacheAge
    
    if ($success) {
        Write-Host ""
        Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
        Write-Host "  ✅ Setup Complete!" -ForegroundColor Green
        Write-Host "═══════════════════════════════════════════════════════════" -ForegroundColor Cyan
        Write-Host ""
        Write-Host "Next Steps:" -ForegroundColor Yellow
        Write-Host "  1. Run Update-DeviceDataCache to populate initial data" -ForegroundColor White
        Write-Host "  2. Run your PDQ reports as usual (Run-InventoryReport.ps1)" -ForegroundColor White
        Write-Host ""
        Write-Host "To manually update the cache:" -ForegroundColor Yellow
        Write-Host "  Import-Module .\Modules\DeviceDataAPI.psm1" -ForegroundColor Gray
        Write-Host "  Update-DeviceDataCache -Force" -ForegroundColor Gray
        Write-Host ""
        
        # Offer to populate cache now
        $populateNow = Read-Host "Would you like to populate the device cache now? (Y/n)"
        if ($populateNow -notlike "n*") {
            Write-Host ""
            Update-DeviceDataCache -Force
        }
        
        Write-Host ""
        Write-Host "✨ All done! You can now run your reports." -ForegroundColor Green
        Write-Host ""
        
    } else {
        Write-Host ""
        Write-Error "❌ Setup failed. Please check the error messages above and try again."
        exit 1
    }
    
} catch {
    Write-Host ""
    Write-Error "❌ Setup error: $($_.Exception.Message)"
    Write-Host ""
    Write-Host "Stack Trace:" -ForegroundColor Yellow
    Write-Host $_.ScriptStackTrace -ForegroundColor Gray
    Write-Host ""
    exit 1
}
