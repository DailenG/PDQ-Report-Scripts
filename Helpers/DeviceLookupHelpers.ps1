# Builds a hashtable lookup from a CSV of device purchase/warranty data.
# Keys are DeviceName and SerialNumber (both populated when available).
# Returns an empty hashtable when the path is absent or invalid.
function Get-DevicePurchaseDateLookup {
    param(
        [string]$CsvPath
    )

    $lookup = @{}

    if (-not $CsvPath -or -not (Test-Path $CsvPath)) {
        return $lookup
    }

    try {
        $deviceDetails = Import-Csv $CsvPath

        foreach ($device in $deviceDetails) {
            $entry = @{
                PurchaseDate    = $device.PurchaseDate
                WarrantyExpires = $device.WarrantyExpires
                DeviceID        = $device.DeviceID
            }

            if ($device.DeviceName -and $device.DeviceName.Trim() -ne "") {
                $lookup[$device.DeviceName.Trim()] = $entry
            }

            if ($device.SerialNumber -and $device.SerialNumber.Trim() -ne "") {
                $lookup[$device.SerialNumber.Trim()] = $entry
            }
        }
    } catch {
        Write-Warning "Failed to load device lookup CSV: $($_.Exception.Message)"
    }

    return $lookup
}
