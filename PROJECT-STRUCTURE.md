# Project Structure

## Directory Overview

```
PDQ-Report-Scripts/
│
├── User-Facing Scripts
│   ├── Setup-DeviceData.ps1                    # API configuration wizard (run once)
│   ├── Run-InventoryReport.ps1                 # Launches comprehensive inventory report
│   └── Run-AppReport.ps1                       # Batch application-specific report launcher
│
├── Generator Scripts (direct invocation / called by runners)
│   ├── Generate-OptimizedPDQReport.ps1         # Full inventory report with filtering
│   └── Generate-ApplicationSpecificReport.ps1 # Detailed single-application report
│
├── Interactive Script Prep
│   ├── Invoke-AppScript.ps1                    # Select app + versions (vendor-filtered), prepare script block
│   └── Invoke-AllApplicationScript.ps1         # Same, across all PDQ applications
│
├── Helpers/                                    # Shared pure functions (dot-sourced by scripts)
│   ├── ApplicationHelpers.ps1                  # Get-AvailableApplications
│   ├── DeviceLookupHelpers.ps1                 # Get-DevicePurchaseDateLookup
│   ├── InstallationHelpers.ps1                 # Get-InstallationTrends
│   └── VersionHelpers.ps1                      # Get-NormalizedVersion
│
├── Modules/
│   └── DeviceDataAPI.psm1                      # N-Central + Dell TechDirect API integration
│
├── Tests/                                      # Pester v5 unit tests
│   ├── Run-AllTests.ps1                        # Test suite entry point
│   ├── AvailableApplications.Tests.ps1         # Tests for Get-AvailableApplications
│   ├── DeviceDataAPI.Tests.ps1                 # Tests for DeviceDataAPI module
│   ├── DeviceLookup.Tests.ps1                  # Tests for Get-DevicePurchaseDateLookup
│   ├── FilterConfig.Tests.ps1                  # Validates filter-config-Inventory.json
│   ├── InstallationTrends.Tests.ps1            # Tests for Get-InstallationTrends
│   └── VersionNormalization.Tests.ps1          # Tests for Get-NormalizedVersion
│
├── Config/                                     # Auto-created by Setup-DeviceData.ps1
│   └── device-data-config.json                # N-Central JWT + Dell API credentials (SENSITIVE)
│
├── Cache/                                      # Auto-created on first data fetch
│   └── device-data-cache.csv                  # Cached device + warranty data (24 hr TTL)
│
├── filter-config-Inventory.json               # Vendor filter list for application discovery
│
├── Documentation
│   ├── README.md                               # Full project documentation
│   ├── QUICK-START.md                          # One-page reference card
│   ├── AGENTS.md                               # Developer / AI agent guidance
│   ├── CHANGELOG.md                            # Version history
│   └── PROJECT-STRUCTURE.md                   # This file
│
├── _Local/                                     # Local-only utilities (not deployed)
│   └── Invoke-Anonymizer.ps1                  # Anonymizes device/application data for publishing
│
└── _Archive/                                   # Retired scripts (reference only)
    ├── Run-RemoteAppReport.ps1
    ├── RemoteExecution.Tests.ps1
    └── REMOTE-DEPLOYMENT-GUIDE.md
```

---

## File Roles by User Type

### New Users
1. `QUICK-START.md` — start here
2. `Setup-DeviceData.ps1` — one-time configuration
3. `Run-InventoryReport.ps1` — generate reports

### Regular Users
1. `Run-InventoryReport.ps1` — weekly inventory reports
2. `Run-AppReport.ps1` — application audits
3. `filter-config-Inventory.json` — customize vendor list

### Administrators / Power Users
1. `Setup-DeviceData.ps1` — update credentials
2. `Config/device-data-config.json` — manual config edits
3. `Generate-OptimizedPDQReport.ps1` — custom filtered reports
4. `Generate-ApplicationSpecificReport.ps1` — targeted app analysis
5. `Invoke-AppScript.ps1` / `Invoke-AllApplicationScript.ps1` — prepare scripts for target machines

### Developers
1. `AGENTS.md` — architecture and development patterns
2. `Helpers/*.ps1` — shared functions to extend
3. `Tests/*.ps1` — run with `.\Tests\Run-AllTests.ps1`
4. `Modules/DeviceDataAPI.psm1` — API integration module

---

## Sensitive Files (Never Commit)

| File | Why |
|------|-----|
| `Config/device-data-config.json` | Contains N-Central JWT and Dell API credentials |
| `Config/*.backup.json` | Backup of credentials |
| `Cache/device-data-cache.csv` | Contains device names and serial numbers |

Protect with `.gitignore`.

---

## Auto-Generated Directories

### `Config/`
- Created by: `Setup-DeviceData.ps1`
- Contains: `device-data-config.json` with API credentials and cache settings

### `Cache/`
- Created by: `Update-DeviceDataCache` (called by runner scripts)
- Contains: `device-data-cache.csv` — device inventory + warranty data
- TTL: 24 hours (configurable via `MaxAgeHours` in config)

---

## Helper Function Map

| Function | File | Used By |
|----------|------|---------|
| `Get-NormalizedVersion` | `Helpers/VersionHelpers.ps1` | ApplicationHelpers, Generate-ApplicationSpecificReport, Invoke-AppScript, Invoke-AllApplicationScript |
| `Get-AvailableApplications` | `Helpers/ApplicationHelpers.ps1` | Run-AppReport, Invoke-AppScript |
| `Get-DevicePurchaseDateLookup` | `Helpers/DeviceLookupHelpers.ps1` | Generate-ApplicationSpecificReport, Generate-OptimizedPDQReport |
| `Get-InstallationTrends` | `Helpers/InstallationHelpers.ps1` | Generate-ApplicationSpecificReport |

---

## Test Coverage

| Test File | Functions Covered | Tests |
|-----------|-------------------|-------|
| `VersionNormalization.Tests.ps1` | `Get-NormalizedVersion` | 14 |
| `AvailableApplications.Tests.ps1` | `Get-AvailableApplications` | 11 |
| `DeviceLookup.Tests.ps1` | `Get-DevicePurchaseDateLookup` | 14 |
| `InstallationTrends.Tests.ps1` | `Get-InstallationTrends` | 12 |
| `DeviceDataAPI.Tests.ps1` | DeviceDataAPI module | 27 |
| `FilterConfig.Tests.ps1` | `filter-config-Inventory.json` schema | 11 |
| **Total** | | **89** |

Run all tests: `pwsh -Command "Invoke-Pester .\Tests -Output Detailed"`

---

## Safe to Delete

- `_Archive/` — retired scripts, kept for reference
- `Cache/*.csv` — regenerates automatically
- Old HTML reports in the output directory

## Never Delete

- All `*.ps1` scripts in root and `Helpers/`
- `Modules/DeviceDataAPI.psm1`
- `filter-config-Inventory.json`
- `Config/device-data-config.json` (unless reconfiguring from scratch)

---

## Maintenance

### Weekly
- Verify reports are generating correctly
- Check cache is refreshing (runner scripts prompt automatically)

### Monthly / As Needed
- Review whether N-Central JWT is approaching expiration (~90 days)
- Update `filter-config-Inventory.json` if new vendors are added
- Run `.\Tests\Run-AllTests.ps1` after any code changes

---

**Last Updated:** March 2026
