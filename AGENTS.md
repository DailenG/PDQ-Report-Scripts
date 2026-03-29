# AGENTS.md

Guidance for AI agents (Claude Code, Copilot, etc.) and developers working in this repository.

---

## Overview

PowerShell scripts for generating PDQ Inventory reports and preparing script blocks for managed computers. Scripts interact with PDQ Inventory via the `PdqStuff` module and produce HTML reports via `PSWriteHTML`.

**Key technologies:**
- PowerShell 5.1+ / 7+
- PDQ Inventory (`PdqStuff` module)
- PSWriteHTML for HTML report generation
- Microsoft.PowerShell.ConsoleGuiTools for interactive selection
- N-Central API (`PS-NCentral` module) — optional device enrichment
- Dell TechDirect API — optional warranty data
- Pester v5 for unit testing

**Deployment:**
- Production location: `\\Inventory.local\shared\Programs\Report\Script\`
- Reports output to: `\\Inventory.local\shared\Programs\Report\`
- Active Directory OU: `OU=Inventory Workstations,DC=Inventory,DC=local`

---

## Common Commands

### Running Reports

```powershell
# Comprehensive inventory report (checks cache, prompts for refresh if stale)
.\Run-InventoryReport.ps1

# Batch application-specific reports (interactive app selection)
.\Run-AppReport.ps1

# Direct report generation with filters
.\Generate-OptimizedPDQReport.ps1 -FilterConfigFile .\filter-config-Inventory.json -ShowInBrowser

# Single application report
.\Generate-ApplicationSpecificReport.ps1 -ApplicationName "AutoCAD*" -ShowInBrowser -RecentDays 180
```

### Interactive Script Preparation

```powershell
# Select app + version from vendor-filtered list, prepare a script block
.\Invoke-AppScript.ps1

# Same, across all PDQ applications (no vendor filter)
.\Invoke-AllApplicationScript.ps1
```

### Module Installation

Auto-installed by scripts on first run, but for manual installation:

```powershell
Install-Module Microsoft.PowerShell.ConsoleGuiTools -Scope CurrentUser
Install-Module PdqStuff                             -Scope CurrentUser
Install-Module PSWriteHTML                          -Scope CurrentUser
Install-Module PS-NCentral                          -Scope CurrentUser
Install-Module Pester                               -Scope CurrentUser -Force
```

### Running Tests

```powershell
# Full test suite
Invoke-Pester .\Tests -Output Detailed

# Single test file
Invoke-Pester .\Tests\VersionNormalization.Tests.ps1 -Output Detailed
```

---

## Architecture

### Script Categories

**1. Setup**
- `Setup-DeviceData.ps1` — Interactive wizard for N-Central JWT and Dell API credentials

**2. Runner Scripts (user entry points)**
- `Run-InventoryReport.ps1` — One-click inventory report; checks cache age, prompts for refresh
- `Run-AppReport.ps1` — Batch app-specific reports; interactive multi-select via ConsoleGuiTools

**3. Report Generators (called by runners or directly)**
- `Generate-OptimizedPDQReport.ps1` — Multi-application inventory report with vendor/app filtering
- `Generate-ApplicationSpecificReport.ps1` — Single-application deep analysis with trends

**4. Interactive Script Prep**
- `Invoke-AppScript.ps1` — Guides user through: pick app → pick versions → enter script → confirm → output target list + script block
- `Invoke-AllApplicationScript.ps1` — Same workflow, starting from all PDQ applications

**5. Helpers (dot-sourced, never run directly)**
- `Helpers/VersionHelpers.ps1` — `Get-NormalizedVersion`
- `Helpers/ApplicationHelpers.ps1` — `Get-AvailableApplications` (dot-sources VersionHelpers)
- `Helpers/DeviceLookupHelpers.ps1` — `Get-DevicePurchaseDateLookup`
- `Helpers/InstallationHelpers.ps1` — `Get-InstallationTrends`

**6. Module**
- `Modules/DeviceDataAPI.psm1` — N-Central + Dell integration, caching, config management

### Helpers Pattern

Shared logic lives in `Helpers/` so it can be tested independently without PDQ infrastructure. Scripts dot-source helpers at the top level (outside `try` blocks, before any usage):

```powershell
. (Join-Path $PSScriptRoot "Helpers\VersionHelpers.ps1")
. (Join-Path $PSScriptRoot "Helpers\ApplicationHelpers.ps1")
```

`ApplicationHelpers.ps1` itself dot-sources `VersionHelpers.ps1` using `$PSScriptRoot` (which is the `Helpers/` directory when dot-sourced):

```powershell
. (Join-Path $PSScriptRoot "VersionHelpers.ps1")
```

### Data Flow

```
PDQ Inventory DB
  └─ Get-PdqDatabaseData (PdqStuff)
       ├─ Computers table    → device list
       ├─ Applications table → install data
       ├─ DiskDrives         → storage info
       └─ LogicalDisks       → free space

Helpers/
  ├─ Get-AvailableApplications  → grouped, sorted, deduplicated app list
  ├─ Get-NormalizedVersion      → collapse build numbers (2024.1.0.12345 → 2024.1.0)
  ├─ Get-InstallationTrends     → monthly install counts within rolling window
  └─ Get-DevicePurchaseDateLookup → hashtable keyed by DeviceName + SerialNumber

DeviceDataAPI module
  ├─ N-Central API  → device names, serials, models, OS info
  ├─ Dell API       → ship dates, warranty expiration
  └─ Cache          → device-data-cache.csv (24hr TTL)

Report Generators
  └─ PSWriteHTML → HTML report (opened in browser)
```

### Active Directory Integration

`-CompareWithAD` flag in report generators:

```powershell
Get-ADComputer -Filter * -SearchBase "OU=Inventory Workstations,DC=Inventory,DC=local" `
    -Properties LastLogonDate | Where-Object { $_.LastLogonDate -gt (Get-Date).AddDays(-30) }
```

---

## DeviceDataAPI Module

`Modules/DeviceDataAPI.psm1` — full N-Central and Dell integration.

### Functions

**Configuration**

| Function | Purpose |
|----------|---------|
| `Get-DeviceDataConfig` | Read `Config/device-data-config.json`; returns `$null` if absent |
| `Set-DeviceDataConfig` | Write config and update in-memory cache |
| `Initialize-DeviceDataConfig` | Interactive setup wizard (called by `Setup-DeviceData.ps1`) |

**Dell TechDirect API**

| Function | Purpose |
|----------|---------|
| `Get-DellOAuthToken` | Get OAuth token; caches for 1 hour, auto-refreshes |
| `Get-DellWarrantyInfo` | Lookup warranties; batches 100 service tags per request |

**N-Central**

| Function | Purpose |
|----------|---------|
| `Get-NCentralDeviceData` | Retrieve Windows device inventory from N-Central via `PS-NCentral` |

**Cache**

| Function | Purpose |
|----------|---------|
| `Export-DeviceDataCache` | Save device data to `Cache/device-data-cache.csv` |
| `Import-DeviceDataCache` | Load cache CSV; returns `$null` if absent |
| `Test-DeviceDataCacheAge` | Returns `$true` if cache is stale or missing |
| `Update-DeviceDataCache` | Full refresh from N-Central + Dell; saves to cache |
| `Get-DeviceDataLookup` | Returns hashtable keyed by DeviceName and SerialNumber |

**Exported members** (must be listed in `Export-ModuleMember` at bottom of module):

```powershell
Export-ModuleMember -Function @(
    'Get-DeviceDataConfig', 'Set-DeviceDataConfig', 'Initialize-DeviceDataConfig',
    'Get-NCentralDeviceData', 'Get-DellWarrantyInfo', 'Get-DellOAuthToken',
    'Update-DeviceDataCache', 'Export-DeviceDataCache', 'Get-DeviceDataLookup',
    'Test-DeviceDataCacheAge', 'Import-DeviceDataCache'
)
```

> If you add a new function to the module, add it here or it won't be accessible externally and Pester mocks won't intercept it.

### Config Schema

```json
{
  "NCentral": {
    "ServerFQDN": "n-central.yourdomain.com",
    "JWT": "<token>",
    "CustomerName": "Customer Name"
  },
  "Dell": {
    "ClientID": "<client_id>",
    "ClientSecret": "<secret>",
    "TokenEndpoint": "https://apigtwb2c.us.dell.com/auth/oauth/v2/token",
    "WarrantyEndpoint": "https://apigtwb2c.us.dell.com/PROD/sbil/eapi/v5/asset-entitlements"
  },
  "Cache": {
    "MaxAgeHours": 24,
    "LastUpdate": null
  }
}
```

### Cache Schema (`device-data-cache.csv`)

Columns: `DeviceID`, `DeviceName`, `SerialNumber`, `Manufacturer`, `Model`, `LastLoggedInUser`, `DeviceClass`, `OSName`, `ShipDate`, `WarrantyExpires`

---

## Development Guidelines

### Adding a New Helper Function

1. Decide if the function is a pure transformation (no external I/O) — put it in an existing or new `Helpers/*.ps1` file
2. Write Pester tests in `Tests/<FunctionName>.Tests.ps1`
3. Dot-source the helper from any script that needs it
4. Run `Invoke-Pester .\Tests` to confirm 0 failures

### Adding a New Report Generator

1. Dot-source required helpers at the top (before `try`):
   ```powershell
   . (Join-Path $PSScriptRoot "Helpers\VersionHelpers.ps1")
   . (Join-Path $PSScriptRoot "Helpers\DeviceLookupHelpers.ps1")
   . (Join-Path $PSScriptRoot "Helpers\InstallationHelpers.ps1")
   ```
2. Include `#Requires -RunAsAdministrator` and `#Requires -Modules PdqStuff, PSWriteHTML`
3. Include `.SYNOPSIS`, `.DESCRIPTION`, `.PARAMETER`, `.EXAMPLE` comment blocks
4. Use `Get-DeviceDataLookup` (not raw CSV logic) for device data
5. Use `Get-NormalizedVersion` for all version strings before grouping

### Adding a New Vendor to Reports

Edit `filter-config-Inventory.json` and add the vendor pattern to the `vendors` array. Wildcards (`*`, `?`) are supported. Run `FilterConfig.Tests.ps1` to validate the file structure is still valid.

### Adding a New DeviceDataAPI Function

1. Implement the function in `Modules/DeviceDataAPI.psm1`
2. Add it to the `Export-ModuleMember` list at the bottom of the file
3. Add tests to `Tests/DeviceDataAPI.Tests.ps1`
4. If the file contains emoji or box-drawing characters, save with UTF-8 BOM — PowerShell requires BOM for reliable multi-byte character encoding in `.psm1` files

### Extending Cache with New Fields

1. Add the field to the object created in `Get-NCentralDeviceData` or `Update-DeviceDataCache`
2. Add the field to the `Export-DeviceDataCache` column set (if using explicit headers)
3. Update `Get-DeviceDataLookup` to include the field in the returned hashtable entries
4. Update `DeviceDataAPI.Tests.ps1` round-trip test to assert the new field

---

## Testing

### Test Infrastructure

All tests use **Pester v5**. Run from the repo root:

```powershell
Invoke-Pester .\Tests -Output Detailed
```

Current status: **89 tests, 0 failures**.

### Test Patterns

**Testing helper functions (no external dependencies):**

```powershell
BeforeAll {
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Helpers\VersionHelpers.ps1')
}
```

**Testing functions that call `Get-PdqDatabaseData`:**

Pester 5 `Mock` requires the command to be resolvable before the describe block runs. Add a global stub in `BeforeAll` and clean it up in `AfterAll`:

```powershell
BeforeAll {
    function global:Get-PdqDatabaseData { @() }
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Helpers\ApplicationHelpers.ps1')
}
AfterAll {
    Remove-Item function:global:Get-PdqDatabaseData -ErrorAction SilentlyContinue
}
Describe '...' {
    BeforeEach {
        Mock Import-Module {}
        Mock Get-PdqDatabaseData { @() }
    }
}
```

Do **not** use `function global:Import-Module {}` — it persists across test files and breaks module loading in later files. Use `Mock Import-Module {}` inside `BeforeEach` instead.

**Avoiding the Pester 5 `foreach` variable capture bug:**

Variables captured inside a Describe-level `foreach` are `$null` by the time tests execute. Use `-TestCases` instead:

```powershell
It "vendor '<Vendor>' is present" -TestCases @(
    @{ Vendor = 'Autodesk*' }
    @{ Vendor = 'Trimble*' }
) {
    param($Vendor)
    $script:Config.vendors | Should -Contain $Vendor
}
```

**`Import-Csv` single-row behavior:**

`Import-Csv` returns a `PSCustomObject` (not an array) when the file has exactly one data row. Wrap with `@()` before calling `.Count`:

```powershell
@($imported).Count | Should -Be 1
```

---

## Important Notes

### Script Requirements
- `#Requires -RunAsAdministrator` on all runner/generator scripts — dot-sourcing these files outside an admin session throws `ScriptRequiresException` before any function definitions run. Extract testable logic to `Helpers/` instead.
- PDQ access requires PDQ Inventory running on the local machine or accessible database
- Reports default to parent directory of script location

### Configuration
- `Config/device-data-config.json` contains N-Central JWT and Dell API credentials — **never commit**
- N-Central JWTs expire ~90 days after generation
- Dell OAuth tokens expire 1 hour after issuance (cached automatically)

### Version Normalization
- `Get-NormalizedVersion` truncates the 4th component only when it is 4+ digits (build numbers like `.12345`)
- `1.2.3.456` → `1.2.3.456` (kept — 3-digit 4th component is a meaningful version)
- `2024.1.0.12345` → `2024.1.0` (stripped — 5-digit build number)

### Module Encoding
- `DeviceDataAPI.psm1` must be saved as **UTF-8 with BOM** (`EF BB BF` prefix)
- UTF-8 without BOM causes PowerShell to misread emoji and box-drawing characters as ANSI, producing parse errors
- To re-save with BOM: `[System.IO.File]::WriteAllText($path, $content, [System.Text.Encoding]::UTF8)`

---

## Troubleshooting Reference

| Symptom | Root Cause | Fix |
|---------|-----------|-----|
| `CommandNotFoundException: Get-PdqDatabaseData` in tests | No stub before Pester mock | Add `function global:Get-PdqDatabaseData { @() }` in `BeforeAll` |
| `Import-Module` stub persisting across test files | `function global:Import-Module {}` in BeforeAll | Replace with `Mock Import-Module {}` in `BeforeEach` |
| `$vendor` is `$null` in Pester test | Pester 5 `foreach` variable capture | Use `-TestCases` pattern |
| `$imported.Count` is `$null` | `Import-Csv` returns `PSCustomObject` for 1-row CSV | Wrap with `@()` |
| DeviceDataAPI parse errors on specific lines | UTF-8 without BOM; emoji misread as ANSI | Re-save file with UTF-8 BOM |
| Function not intercepted by `Mock` | Function not in `Export-ModuleMember` | Add to export list |
| `ScriptRequiresException` when dot-sourcing a script | `#Requires -RunAsAdministrator` at top of file | Extract function to `Helpers/` and source that instead |
