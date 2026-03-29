# Ensure version normalization is available
. (Join-Path $PSScriptRoot "VersionHelpers.ps1")

# Queries PDQ Inventory for applications matching the given vendor filter patterns.
# Patterns without wildcards are automatically wrapped in * * for substring matching.
# Deduplicates by ApplicationName, keeping the highest install count.
# Returns an array of [ApplicationName, Publisher, InstallCount, UniqueVersions] objects.
function Get-AvailableApplications {
    param([array]$VendorFilters)

    try {
        Import-Module PdqStuff -Force

        $applications = Get-PdqDatabaseData -Product 'Inventory' -Table 'Applications'

        $filteredApps = @()

        foreach ($vendor in $VendorFilters) {
            $vendorPattern = if ($vendor -match '[*?]') { $vendor } else { "*$vendor*" }

            $matchingApps = $applications | Where-Object {
                $_.Publisher -and $_.Publisher -like $vendorPattern
            } | Group-Object Name | ForEach-Object {
                $normalizedVersions = @()
                foreach ($install in $_.Group) {
                    $nv = Get-NormalizedVersion -Version $install.Version
                    if ($nv) { $normalizedVersions += $nv }
                }

                [PSCustomObject]@{
                    ApplicationName = $_.Name
                    Publisher       = ($_.Group | Select-Object -First 1).Publisher
                    InstallCount    = $_.Count
                    UniqueVersions  = ($normalizedVersions | Select-Object -Unique).Count
                }
            } | Sort-Object InstallCount -Descending

            $filteredApps += $matchingApps
        }

        $uniqueApps = $filteredApps | Group-Object ApplicationName | ForEach-Object {
            $_.Group | Sort-Object InstallCount -Descending | Select-Object -First 1
        } | Sort-Object InstallCount -Descending

        return $uniqueApps

    } catch {
        Write-Error "Failed to retrieve applications from PDQ Inventory: $($_.Exception.Message)"
        throw
    }
}
