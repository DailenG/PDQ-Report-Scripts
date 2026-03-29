#Requires -Modules Pester

<#
.SYNOPSIS
    Pester tests for the Get-NormalizedVersion helper function.

.DESCRIPTION
    Get-NormalizedVersion lives in Helpers\VersionHelpers.ps1 and is shared by
    Invoke-AppScript.ps1 and Invoke-AllApplicationScript.ps1. These tests
    dot-source the helper directly so they run without admin rights or PDQ
    infrastructure.

.NOTES
    Run with: Invoke-Pester .\Tests\VersionNormalization.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $helperPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Helpers\VersionHelpers.ps1'
    . $helperPath
}

Describe 'Get-NormalizedVersion' {
    It 'returns null for an empty string' {
        Get-NormalizedVersion -Version '' | Should -BeNullOrEmpty
    }

    It 'returns null for whitespace-only input' {
        Get-NormalizedVersion -Version '   ' | Should -BeNullOrEmpty
    }

    It 'returns null for the string "Unknown"' {
        Get-NormalizedVersion -Version 'Unknown' | Should -BeNullOrEmpty
    }

    It 'returns null for null input' {
        Get-NormalizedVersion -Version $null | Should -BeNullOrEmpty
    }

    It 'strips a leading "v" prefix' {
        Get-NormalizedVersion -Version 'v1.2.3' | Should -Be '1.2.3'
    }

    It 'strips a leading "v." prefix' {
        Get-NormalizedVersion -Version 'v.1.2.3' | Should -Be '1.2.3'
    }

    It 'returns a plain version string unchanged' {
        Get-NormalizedVersion -Version '1.2.3' | Should -Be '1.2.3'
    }

    It 'trims leading and trailing whitespace' {
        Get-NormalizedVersion -Version '  2.0.0  ' | Should -Be '2.0.0'
    }

    It 'removes a trailing period' {
        Get-NormalizedVersion -Version '3.1.0.' | Should -Be '3.1.0'
    }

    It 'collapses internal whitespace' {
        Get-NormalizedVersion -Version '1.0  SP1' | Should -Be '1.0 SP1'
    }

    It 'truncates a 4-part version where the 4th component is 4+ digits (build number)' {
        Get-NormalizedVersion -Version '2024.1.0.12345' | Should -Be '2024.1.0'
    }

    It 'does NOT truncate a 4-part version where the 4th component is fewer than 4 digits' {
        Get-NormalizedVersion -Version '1.2.3.4' | Should -Be '1.2.3.4'
    }

    It 'does NOT truncate a standard 4-part version like 1.2.3.456' {
        # 456 is only 3 digits, so it is kept
        Get-NormalizedVersion -Version '1.2.3.456' | Should -Be '1.2.3.456'
    }

    It 'handles a realistic Autodesk-style build number' {
        Get-NormalizedVersion -Version '2025.0.0.20241015' | Should -Be '2025.0.0'
    }

    It 'handles a realistic Revit version with build suffix' {
        Get-NormalizedVersion -Version '24.0.20.12' | Should -Be '24.0.20.12'
    }

    It 'handles two-part version strings' {
        Get-NormalizedVersion -Version '11.0' | Should -Be '11.0'
    }

    It 'handles single-component version strings' {
        Get-NormalizedVersion -Version '2024' | Should -Be '2024'
    }
}
