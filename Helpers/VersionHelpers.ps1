# Function to normalize version strings to reduce false uniqueness
function Get-NormalizedVersion {
    param([string]$Version)

    if (-not $Version -or $Version.Trim() -eq "" -or $Version.Trim() -eq "Unknown") {
        return $null
    }

    $normalized = $Version.Trim()

    # Common normalizations to reduce false version variations
    $normalized = $normalized -replace '^v\.?', ''  # Remove "v" or "v." prefix
    $normalized = $normalized -replace '\s+', ' '   # Normalize whitespace
    $normalized = $normalized -replace '\.$', ''    # Remove trailing periods

    # Handle common build number patterns that might be inconsistent
    if ($normalized -match '^(\d+\.\d+\.\d+)\.\d{4,}$') {
        # If it's X.Y.Z.BUILDNUMBER (where build is 4+ digits), keep just X.Y.Z
        $normalized = $matches[1]
    }

    return $normalized
}
