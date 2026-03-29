#Requires -Modules Pester

<#
.SYNOPSIS
    Pester tests for Get-AvailableApplications in Helpers\ApplicationHelpers.ps1.

.DESCRIPTION
    All PDQ Inventory calls (Get-PdqDatabaseData, Import-Module PdqStuff) are mocked
    so these tests run without live PDQ infrastructure.

.NOTES
    Run with: Invoke-Pester .\Tests\AvailableApplications.Tests.ps1 -Output Detailed
#>

BeforeAll {
    # Provide a stub so Pester can intercept calls to a command that doesn't exist
    # in a non-PDQ environment. This stub is removed in AfterAll.
    function global:Get-PdqDatabaseData { @() }

    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Helpers\ApplicationHelpers.ps1')
}

AfterAll {
    Remove-Item function:global:Get-PdqDatabaseData -ErrorAction SilentlyContinue
}

Describe 'Get-AvailableApplications' {

    BeforeEach {
        # Prevent real PdqStuff module load; override PDQ data per test
        Mock Import-Module {}
        Mock Get-PdqDatabaseData { @() }
    }

    It 'returns an empty collection when no applications are in PDQ' {
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        @($result).Count | Should -Be 0
    }

    It 'returns an empty collection when no applications match the vendor filter' {
        Mock Get-PdqDatabaseData {
            @([PSCustomObject]@{ Name = 'SomeApp'; Publisher = 'OtherCorp'; Version = '1.0'; ComputerId = '1' })
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        @($result).Count | Should -Be 0
    }

    It 'matches apps whose Publisher contains the filter string (auto-wrapped with wildcards)' {
        Mock Get-PdqDatabaseData {
            @([PSCustomObject]@{ Name = 'Revit 2025'; Publisher = 'Autodesk'; Version = '25.0'; ComputerId = '1' })
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        @($result).Count | Should -Be 1
        $result[0].ApplicationName | Should -Be 'Revit 2025'
    }

    It 'uses the vendor filter as-is when it already contains a wildcard' {
        Mock Get-PdqDatabaseData {
            @([PSCustomObject]@{ Name = 'Revit 2025'; Publisher = 'Autodesk Inc.'; Version = '25.0'; ComputerId = '1' })
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk*')
        @($result).Count | Should -Be 1
    }

    It 'does not match when filter contains wildcard that does not fit the publisher' {
        Mock Get-PdqDatabaseData {
            @([PSCustomObject]@{ Name = 'Revit 2025'; Publisher = 'Autodesk Inc.'; Version = '25.0'; ComputerId = '1' })
        }
        $result = Get-AvailableApplications -VendorFilters @('*Bentley*')
        @($result).Count | Should -Be 0
    }

    It 'sets InstallCount to the number of installations' {
        Mock Get-PdqDatabaseData {
            @(
                [PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024'; ComputerId = '1' }
                [PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024'; ComputerId = '2' }
                [PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024'; ComputerId = '3' }
            )
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        $result[0].InstallCount | Should -Be 3
    }

    It 'counts unique normalized versions correctly' {
        Mock Get-PdqDatabaseData {
            @(
                [PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024.1.0.12345'; ComputerId = '1' }
                [PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024.1.0.99999'; ComputerId = '2' }
                [PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2025.0.0';       ComputerId = '3' }
            )
        }
        # 2024.1.0.12345 and 2024.1.0.99999 both normalize to 2024.1.0 → 2 unique versions
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        $result[0].UniqueVersions | Should -Be 2
    }

    It 'deduplicates the same application appearing under multiple vendor filters' {
        Mock Get-PdqDatabaseData {
            @([PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024'; ComputerId = '1' })
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk', 'Auto')
        @($result).Count | Should -Be 1
    }

    It 'returns multiple distinct applications from the same publisher' {
        Mock Get-PdqDatabaseData {
            @(
                [PSCustomObject]@{ Name = 'AutoCAD';    Publisher = 'Autodesk'; Version = '2024'; ComputerId = '1' }
                [PSCustomObject]@{ Name = 'Revit 2025'; Publisher = 'Autodesk'; Version = '25.0'; ComputerId = '2' }
            )
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        @($result).Count | Should -Be 2
    }

    It 'sorts results by InstallCount descending' {
        Mock Get-PdqDatabaseData {
            @(
                [PSCustomObject]@{ Name = 'Rare App';   Publisher = 'Autodesk'; Version = '1.0'; ComputerId = '1' }
                [PSCustomObject]@{ Name = 'Popular App'; Publisher = 'Autodesk'; Version = '1.0'; ComputerId = '2' }
                [PSCustomObject]@{ Name = 'Popular App'; Publisher = 'Autodesk'; Version = '1.0'; ComputerId = '3' }
            )
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        $result[0].ApplicationName | Should -Be 'Popular App'
        $result[1].ApplicationName | Should -Be 'Rare App'
    }

    It 'populates the Publisher field on each result' {
        Mock Get-PdqDatabaseData {
            @([PSCustomObject]@{ Name = 'AutoCAD'; Publisher = 'Autodesk'; Version = '2024'; ComputerId = '1' })
        }
        $result = Get-AvailableApplications -VendorFilters @('Autodesk')
        $result[0].Publisher | Should -Be 'Autodesk'
    }
}
