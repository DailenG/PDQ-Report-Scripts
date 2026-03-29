# Groups application installations by month within a rolling window.
# Applications missing or unparseable InstallDate values are silently skipped.
# Returns an array of [Month, InstallCount] objects sorted chronologically.
function Get-InstallationTrends {
    param(
        [array]$Applications,
        [int]$Days = 365
    )

    $cutoffDate = (Get-Date).AddDays(-$Days)
    $trendsData = @()

    $monthlyInstalls = $Applications | Where-Object {
        try {
            $_.InstallDate -and [datetime]$_.InstallDate -gt $cutoffDate
        } catch {
            $false
        }
    } | Group-Object {
        try {
            ([datetime]$_.InstallDate).ToString("yyyy-MM")
        } catch {
            "Unknown"
        }
    } | Sort-Object Name

    foreach ($month in $monthlyInstalls) {
        if ($month.Name -ne "Unknown") {
            $trendsData += [PSCustomObject]@{
                Month        = $month.Name
                InstallCount = $month.Count
            }
        }
    }

    return $trendsData
}
