# PDQ Inventory Reporting Scripts

[![Ask DeepWiki](https://deepwiki.com/badge.svg)](https://deepwiki.com/DailenG/PDQ-Report-Scripts)

> Automated inventory reporting with N-Central and Dell warranty integration for enhanced device tracking and compliance.

## Quick Start

### For New Users

1. **First time only** — run `Setup-DeviceData.ps1` and follow the prompts (~2 minutes)
2. **Generate a report** — run `Run-InventoryReport.ps1`; the report opens automatically in your browser

### For Technical Users

```powershell
# Initial setup (one time)
.\Setup-DeviceData.ps1

# Comprehensive inventory report
.\Run-InventoryReport.ps1

# Application-specific reports (batch, interactive selection)
.\Run-AppReport.ps1
```

---

## Scripts Reference

### User-Facing Entry Points

| Script | Purpose | When to Use |
|--------|---------|-------------|
| `Setup-DeviceData.ps1` | Configure N-Central and Dell API credentials | First-time setup or when credentials change |
| `Run-InventoryReport.ps1` | Generate comprehensive inventory report | Weekly / monthly compliance reports |
| `Run-AppReport.ps1` | Batch application-specific report generator | Software audits, version tracking |

### Advanced / Direct Invocation

| Script | Purpose | Notes |
|--------|---------|-------|
| `Generate-OptimizedPDQReport.ps1` | Customizable full inventory report | Accepts `-FilterVendors`, `-FilterApplications`, `-FilterConfigFile` |
| `Generate-ApplicationSpecificReport.ps1` | Detailed single-application report | Version distribution, install timeline, AD comparison |
| `Invoke-AppScript.ps1` | Select application and versions, prepare a script block for target computers | Interactive — uses vendor-filtered app list |
| `Invoke-AllApplicationScript.ps1` | Same as above, but across all PDQ applications | No vendor filter |

> All scripts require **Administrator** rights.

---

## Key Features

- **Automated warranty lookup** — Dell devices enriched with ship dates and warranty expiration via the Dell TechDirect API
- **N-Central integration** — Device inventory with serial numbers and last-seen data
- **Smart caching** — Local CSV cache refreshes automatically after 24 hours (configurable)
- **Interactive GUI selection** — `Out-ConsoleGridView` for application and version picking
- **Version normalization** — Build numbers (e.g. `2024.1.0.12345`) are collapsed to `2024.1.0` to reduce false uniqueness
- **Active Directory comparison** — Identifies discrepancies between AD, PDQ, and N-Central
- **Backward compatible** — Falls back to legacy CSV files if APIs are not configured

---

## Folder Structure

```
PDQ-Report-Scripts/
├── Setup-DeviceData.ps1                    # API configuration wizard
├── Run-InventoryReport.ps1                 # Main report launcher
├── Run-AppReport.ps1                       # Application report launcher
├── Generate-OptimizedPDQReport.ps1         # Full inventory report generator
├── Generate-ApplicationSpecificReport.ps1  # Single-app report generator
├── Invoke-AppScript.ps1                    # Script prep (vendor-filtered apps)
├── Invoke-AllApplicationScript.ps1         # Script prep (all apps)
├── filter-config-Inventory.json            # Vendor filter configuration
│
├── Helpers/                                # Shared pure functions
│   ├── ApplicationHelpers.ps1              # Get-AvailableApplications
│   ├── DeviceLookupHelpers.ps1             # Get-DevicePurchaseDateLookup
│   ├── InstallationHelpers.ps1             # Get-InstallationTrends
│   └── VersionHelpers.ps1                  # Get-NormalizedVersion
│
├── Modules/
│   └── DeviceDataAPI.psm1                  # N-Central + Dell API integration
│
├── Config/                                 # Auto-created by Setup-DeviceData.ps1
│   └── device-data-config.json            # API credentials (keep private)
│
├── Cache/                                  # Auto-created on first data fetch
│   └── device-data-cache.csv              # Cached device/warranty data
│
├── Tests/                                  # Pester unit tests
│   ├── Run-AllTests.ps1
│   ├── AvailableApplications.Tests.ps1
│   ├── DeviceDataAPI.Tests.ps1
│   ├── DeviceLookup.Tests.ps1
│   ├── FilterConfig.Tests.ps1
│   ├── InstallationTrends.Tests.ps1
│   └── VersionNormalization.Tests.ps1
│
└── _Archive/                               # Retired scripts (for reference only)
```

---

## Advanced Usage

### Custom Reports

```powershell
# Report filtered to specific vendors
.\Generate-OptimizedPDQReport.ps1 -FilterVendors @("Microsoft*", "Adobe*") -ShowInBrowser

# Application-specific report with a wider date window
.\Generate-ApplicationSpecificReport.ps1 -ApplicationName "AutoCAD*" -RecentDays 180 -ShowInBrowser

# Report from a custom filter config file
.\Generate-OptimizedPDQReport.ps1 -FilterConfigFile ".\filter-config-Inventory.json" -ShowInBrowser

# Skip device data enhancement entirely
.\Generate-OptimizedPDQReport.ps1 -SkipDeviceData -ShowInBrowser
```

### Cache Management

```powershell
Import-Module .\Modules\DeviceDataAPI.psm1

# Force refresh (bypasses the 24-hour timer)
Update-DeviceDataCache -Force

# Check last update time
$config = Get-DeviceDataConfig
Write-Host "Last updated: $($config.Cache.LastUpdate)"

# Check whether cache is stale
if (Test-DeviceDataCacheAge) { Write-Host "Cache needs refresh" }
```

### Change Cache Refresh Interval

```powershell
Import-Module .\Modules\DeviceDataAPI.psm1
$config = Get-DeviceDataConfig
Set-DeviceDataConfig -Configuration @{
    NCentral = @{ ServerFQDN = $config.NCentral.ServerFQDN; JWT = $config.NCentral.JWT; CustomerName = $config.NCentral.CustomerName }
    Dell     = @{ ClientID = $config.Dell.ClientID; ClientSecret = $config.Dell.ClientSecret; TokenEndpoint = $config.Dell.TokenEndpoint; WarrantyEndpoint = $config.Dell.WarrantyEndpoint }
    Cache    = @{ MaxAgeHours = 48; LastUpdate = $config.Cache.LastUpdate }
}
```

### Scheduled Reports (Windows Task Scheduler)

```powershell
$action  = New-ScheduledTaskAction -Execute "pwsh.exe" -Argument "-ExecutionPolicy Bypass -File 'C:\Path\To\Run-InventoryReport.ps1'"
$trigger = New-ScheduledTaskTrigger -Weekly -At 8am -DaysOfWeek Monday
Register-ScheduledTask -TaskName "Weekly PDQ Report" -Action $action -Trigger $trigger
```

---

## Requirements

- PowerShell 5.1+ or PowerShell 7+
- Administrator rights (required for PDQ Inventory access)
- Network access to the PDQ Inventory database
- N-Central server access (optional — for device enrichment)
- Dell TechDirect API credentials (optional — for warranty data)

### PowerShell Modules

Auto-installed when needed:

| Module | Purpose |
|--------|---------|
| `PdqStuff` | PDQ Inventory database queries |
| `PSWriteHTML` | HTML report generation |
| `Microsoft.PowerShell.ConsoleGuiTools` | Interactive grid-view selection |
| `PS-NCentral` | N-Central API integration |
| `Pester` | Unit testing (dev only) |

---

## Troubleshooting

### Common Issues

| Issue | Solution |
|-------|----------|
| "Device data not configured" | Run `Setup-DeviceData.ps1` |
| "Cache is stale or missing" | Script will prompt; or run `Update-DeviceDataCache -Force` |
| "JWT authentication failed" | N-Central JWT expired — regenerate in N-Central and re-run setup |
| "Cannot connect to PDQ" | Ensure PDQ Inventory is running and you have admin rights |
| Scripts won't run | Right-click → "Run with PowerShell as Administrator" |
| Missing modules | Scripts auto-install; requires internet on first run |

### N-Central Connection

```powershell
# Test connectivity
Test-NetConnection -ComputerName "n-central.yourdomain.com" -Port 443

# Reinstall PS-NCentral if needed
Install-Module PS-NCentral -Force -Scope CurrentUser
```

JWT tokens typically expire after 90 days. Regenerate via N-Central web interface under Administration > User Management > Users, then re-run `Setup-DeviceData.ps1`.

### Dell API

```powershell
Import-Module .\Modules\DeviceDataAPI.psm1
$token = Get-DellOAuthToken
if ($token) { Write-Host "Dell API: OK" }
```

If no warranty data is returned, check credentials at the Dell TechDirect portal. The API has rate limits — wait 5–10 minutes between retries.

### PDQ Access

```powershell
Import-Module PdqStuff
$computers = Get-PdqDatabaseData -Product Inventory -Table Computers
Write-Host "PDQ accessible — $($computers.Count) computers"
```

### Full Diagnostic

```powershell
# Check all modules
@('PdqStuff', 'PSWriteHTML', 'Microsoft.PowerShell.ConsoleGuiTools', 'PS-NCentral') | ForEach-Object {
    $m = Get-Module -ListAvailable -Name $_
    if ($m) { Write-Host "OK  $_ v$($m[0].Version)" } else { Write-Host "MISSING  $_" }
}

# Check device data config
Import-Module .\Modules\DeviceDataAPI.psm1
$config = Get-DeviceDataConfig
if ($config) {
    Write-Host "Config: OK"
    Write-Host "N-Central: $($config.NCentral.ServerFQDN)"
    Write-Host "Last cache update: $($config.Cache.LastUpdate)"
} else {
    Write-Host "Config not found — run Setup-DeviceData.ps1"
}

# Check cache
$cache = Import-Csv .\Cache\device-data-cache.csv -ErrorAction SilentlyContinue
if ($cache) { Write-Host "Cache: $(@($cache).Count) devices" } else { Write-Host "Cache: missing" }
```

---

## Report Contents

### Inventory Report (`Run-InventoryReport.ps1`)

- Device inventory (name, manufacturer, model, serial number)
- Warranty data (ship date, expiration — Dell devices)
- Application inventory with version distribution
- Install counts per application
- C: drive free space
- Active Directory comparison (devices in AD vs PDQ vs N-Central)
- Last-seen data from N-Central

### Application-Specific Report (`Run-AppReport.ps1` / `Generate-ApplicationSpecificReport.ps1`)

- Version distribution across all installed computers
- Installation timeline (recent installs within configurable window)
- Monthly installation trends
- Per-computer deployment details (user, purchase date, warranty)
- Devices in AD but not in PDQ (if `-CompareWithAD` enabled)

---

## Configuration Files

| File | Purpose | Sensitive? |
|------|---------|------------|
| `filter-config-Inventory.json` | Vendor filters for application discovery | No |
| `Config/device-data-config.json` | N-Central JWT, Dell API credentials, cache settings | **Yes — do not commit** |

---

## Security

- All credentials stored locally in `Config/` — never hardcoded in scripts
- `Config/*.json` should be excluded from version control (add to `.gitignore`)
- Remote execution capabilities have been removed from this project; scripts are local-only

---

## Technologies

- PowerShell 7
- PDQ Inventory (via `PdqStuff` module)
- N-Central API (via `PS-NCentral` module)
- Dell TechDirect API (OAuth 2.0)
- `PSWriteHTML` for HTML report generation
- Pester v5 for unit testing
