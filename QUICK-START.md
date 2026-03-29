# Quick Start Guide

## First Time Setup

1. Right-click `Setup-DeviceData.ps1` → **Run with PowerShell**
2. Follow the prompts:
   - N-Central server address and JWT token
   - Dell TechDirect Client ID and Secret
3. Wait ~2 minutes for setup to complete

Setup is needed **once** (or when credentials change).

---

## Generate Reports

### Comprehensive Inventory Report
```
Run-InventoryReport.ps1
```
Opens automatically in your browser. Takes 30–60 seconds after first run.

### Application-Specific Reports (batch)
```
Run-AppReport.ps1
```
1. Select one or more applications from the grid (Ctrl+Click for multiple)
2. Press Enter to confirm
3. Wait for reports to generate

---

## Common Tasks

| Task | What to Run |
|------|-------------|
| First-time setup | `Setup-DeviceData.ps1` |
| Weekly inventory report | `Run-InventoryReport.ps1` |
| Application audit | `Run-AppReport.ps1` |
| Update expired credentials | `Setup-DeviceData.ps1` (choose reconfigure) |
| Force cache refresh | See below |

### Force Cache Refresh
```powershell
Import-Module .\Modules\DeviceDataAPI.psm1
Update-DeviceDataCache -Force
```

---

## Timing

| Task | First Run | With Cache |
|------|-----------|------------|
| Setup | ~2 min | N/A |
| Inventory report | 3–5 min | 30–60 sec |
| Application report (per app) | 2–4 min | 30–45 sec |
| Cache refresh | ~2 min | ~2 min |

---

## Quick Troubleshooting

| Problem | Fix |
|---------|-----|
| "Device data not configured" | Run `Setup-DeviceData.ps1` |
| "JWT authentication failed" | JWT expired — run setup again |
| "Cannot connect to PDQ" | Ensure PDQ Inventory is running |
| Scripts won't run | Right-click → Run with PowerShell as Administrator |
| Report opens but looks empty | Check PDQ Inventory has data |

---

## Where Are My Reports?

Reports are saved to the **parent folder** of where the scripts are located (e.g., `\\Inventory.local\shared\Programs\Report\`).

---

## Tips

- First run is always slower — APIs are fetched fresh
- Cache auto-refreshes after 24 hours
- Reports are HTML files — use browser Print to PDF if needed
- Edit `filter-config-Inventory.json` to customize which vendors appear in reports

---

For full documentation, see [README.md](README.md).
