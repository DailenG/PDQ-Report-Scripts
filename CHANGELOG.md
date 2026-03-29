# Changelog

All notable changes to this project are documented in this file.

## [2.1.0] - 2026-03-29

### Removed
- **Remote execution capabilities** — WinRM/`Invoke-Command` execution loops removed from `Invoke-AppScript.ps1` and `Invoke-AllApplicationScript.ps1`. Scripts now output target computer lists and prepared script blocks instead of executing remotely. Remote-only files archived to `_Archive/`.

### Added
- **`Helpers/` directory** with four shared helper files extracted from inline script definitions:
  - `Helpers/VersionHelpers.ps1` — `Get-NormalizedVersion`
  - `Helpers/ApplicationHelpers.ps1` — `Get-AvailableApplications`
  - `Helpers/DeviceLookupHelpers.ps1` — `Get-DevicePurchaseDateLookup`
  - `Helpers/InstallationHelpers.ps1` — `Get-InstallationTrends`
- **`Tests/` directory** with Pester v5 unit tests (89 tests, 0 failures):
  - `AvailableApplications.Tests.ps1` (11 tests)
  - `DeviceLookup.Tests.ps1` (14 tests)
  - `InstallationTrends.Tests.ps1` (12 tests)
  - `VersionNormalization.Tests.ps1` (14 tests)
  - `DeviceDataAPI.Tests.ps1` (27 tests)
  - `FilterConfig.Tests.ps1` (11 tests)

### Changed
- `Generate-ApplicationSpecificReport.ps1`, `Generate-OptimizedPDQReport.ps1`, `Invoke-AppScript.ps1`, `Invoke-AllApplicationScript.ps1`, `Run-AppReport.ps1` — replaced inline function definitions with dot-source references to `Helpers/`
- `Modules/DeviceDataAPI.psm1` — re-saved with UTF-8 BOM to fix parse errors from emoji/box-drawing characters; added `Get-DellOAuthToken` and `Export-DeviceDataCache` to `Export-ModuleMember`
- All documentation updated to reflect current script names and project structure

### Archived
- `_Archive/Run-RemoteAppReport.ps1` — remote-only execution wrapper
- `_Archive/RemoteExecution.Tests.ps1` — tests for removed remote functions
- `_Archive/REMOTE-DEPLOYMENT-GUIDE.md` — remote deployment documentation

---

## [2.0.0] - 2026-02-06

### 🎉 Major Release: N-Central & Dell API Integration

Complete overhaul of device data management with automated API integration.

### Added

#### Core Features
- **DeviceDataAPI Module** (`Modules/DeviceDataAPI.psm1`)
  - N-Central API integration for device inventory
  - Dell TechDirect warranty API integration
  - Smart caching system (24-hour default, configurable)
  - OAuth2 token management with 1-hour caching
  - Batch processing for Dell warranty lookups (up to 100 devices per request)

#### User Experience
- **Setup-DeviceData.ps1** - Interactive configuration wizard
  - Step-by-step credential entry
  - Connection testing for both APIs
  - Automatic cache population option
  - Reconfiguration support

- **Automated Cache Management**
  - Auto-refresh when cache is stale (>24 hours)
  - User prompts with clear status indicators
  - Force refresh option available
  - Cache health monitoring

#### Documentation
- **README.md** - Comprehensive user documentation
  - Quick start guides for technical and non-technical users
  - Detailed troubleshooting section with common issues
  - FAQ section with 15+ common questions
  - Advanced usage examples
  - Visual workflow diagrams

- **QUICK-START.md** - Single-page reference card
  - Step-by-step first-time setup
  - Common tasks with timing estimates
  - Quick troubleshooting table
  - Pro tips and shortcuts

- **AGENTS.md** - Enhanced developer documentation
  - Complete API integration details
  - Common development tasks
  - Debugging procedures
  - Error pattern reference

### Changed

#### Script Improvements
- **Run-InventoryReport.ps1**
  - Removed manual CSV file selection
  - Added automatic device data configuration check
  - Added cache age checking with refresh prompts
  - Improved error messages and user feedback

- **Run-InventoryApplicationReport.ps1**
  - Removed manual CSV file selection
  - Added automatic device data configuration check
  - Added cache age checking with refresh prompts
  - Improved error messages and user feedback

- **Generate-OptimizedPDQReport.ps1**
  - Added `-RefreshDeviceData` parameter
  - Added `-SkipDeviceData` parameter
  - Improved device data lookup integration
  - Maintained backward compatibility with CSV files

- **Generate-ApplicationSpecificReport.ps1**
  - Added `-RefreshDeviceData` parameter
  - Added `-SkipDeviceData` parameter
  - Improved device data lookup integration
  - Maintained backward compatibility with CSV files

#### Project Structure
- Organized codebase with dedicated folders:
  - `Modules/` - PowerShell modules
  - `Config/` - Configuration files (auto-created)
  - `Cache/` - Cached device data (auto-created)

### Technical Details

#### API Integration
- **N-Central API**
  - Server: n-central.yourdomain.com (version 2025.4.0.16)
  - Customer: Inventory Structural Engineers (ID: 102)
  - Authentication: JWT token (expires ~90 days)
  - Data retrieved: Device names, serial numbers, manufacturers, models, last logged-in users, OS info
  - Uses PS-NCentral PowerShell module

- **Dell TechDirect API**
  - OAuth2 authentication (client credentials flow)
  - Token caching (1-hour expiration)
  - Batched requests (up to 100 service tags per request)
  - Rate limiting handled (500ms delays between batches)
  - Data retrieved: Ship dates, warranty expiration dates
  - Endpoints:
    - Auth: https://apigtwb2c.us.dell.com/auth/oauth/v2/token
    - Warranty: https://apigtwb2c.us.dell.com/PROD/sbil/eapi/v5/asset-entitlements

#### Cache System
- **Format**: CSV file (`Cache/device-data-cache.csv`)
- **Columns**: DeviceID, DeviceName, SerialNumber, Manufacturer, Model, LastLoggedInUser, DeviceClass, OSName, ShipDate, WarrantyExpires
- **Size**: ~95 devices = <100 KB (very lightweight)
- **Refresh**: Automatic after 24 hours (configurable)
- **Lookup**: Hashtable with device name and serial number keys

#### Data Flow
```
PDQ Inventory → Report Generator ←→ DeviceDataAPI Module
                       ↓                      ↓
                  HTML Report          N-Central API
                  (Browser)            Dell API (warranty)
                                       Cache (24hr)
```

### Performance

#### Timing Benchmarks
- **First Run** (no cache)
  - Setup: 2-3 minutes
  - Cache population: 2-3 minutes (95 devices)
  - Report generation: 3-5 minutes
  
- **Subsequent Runs** (with cache)
  - Report generation: 30-60 seconds
  - Cache refresh: 2-3 minutes (when needed)

#### Data Statistics
- Total devices: 95 (from N-Central)
- Dell devices: 84 (88%)
- Warranty data: 84/84 (100% success rate)
- Lookup entries: 189 (device names + serial numbers)

### Fixed
- Warranty data not persisting to cache (PSCustomObject property issue)
- Config LastUpdate property assignment error
- CSV export not including dynamically added properties
- Cache columns missing ShipDate/WarrantyExpires fields

### Backward Compatibility
- ✅ All scripts maintain CSV file support
- ✅ Reports work without API configuration
- ✅ Legacy workflows unchanged
- ✅ Existing filter configurations compatible

### Security
- API credentials stored locally in `Config/` folder
- JSON configuration files contain sensitive data (JWT, API keys)
- `.gitignore` recommended for `Config/*.json`
- No credentials hardcoded in scripts

---

## [1.0.0] - 2025-10-06

### Initial Release
- PDQ Inventory report generation scripts
- Application-specific reporting
- Manual CSV-based device data enhancement
- Remote execution capabilities
- Filter configuration support
- Active Directory integration

---

## Future Enhancements (Planned)

### Potential Features
- [ ] HP warranty API integration
- [ ] Lenovo warranty API integration
- [ ] Scheduled auto-refresh via Windows Task Scheduler
- [ ] Export/import configuration backup
- [ ] Email report delivery
- [ ] Report scheduling system
- [ ] Dashboard view for cache statistics
- [ ] JWT expiration warning (before 90 days)
- [ ] Multi-customer support for N-Central
- [ ] Custom report templates

---

**Note:** This project follows [Semantic Versioning](https://semver.org/):
- **MAJOR** version for incompatible API changes
- **MINOR** version for added functionality (backward compatible)
- **PATCH** version for backward compatible bug fixes
