#Requires -Modules Pester

<#
.SYNOPSIS
    Pester tests for Get-DevicePurchaseDateLookup in Helpers\DeviceLookupHelpers.ps1.

.NOTES
    Run with: Invoke-Pester .\Tests\DeviceLookup.Tests.ps1 -Output Detailed
#>

BeforeAll {
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Helpers\DeviceLookupHelpers.ps1')
}

Describe 'Get-DevicePurchaseDateLookup' {

    Context 'when path is absent or invalid' {
        It 'returns an empty hashtable when CsvPath is empty string' {
            $result = Get-DevicePurchaseDateLookup -CsvPath ''
            $result | Should -BeOfType [hashtable]
            $result.Count | Should -Be 0
        }

        It 'returns an empty hashtable when the file does not exist' {
            $result = Get-DevicePurchaseDateLookup -CsvPath 'C:\DoesNotExist\devices.csv'
            $result | Should -BeOfType [hashtable]
            $result.Count | Should -Be 0
        }

        It 'returns an empty hashtable when CsvPath is not provided' {
            $result = Get-DevicePurchaseDateLookup
            $result | Should -BeOfType [hashtable]
            $result.Count | Should -Be 0
        }
    }

    Context 'with a valid CSV' {
        BeforeAll {
            $script:TempCsv = [System.IO.Path]::GetTempFileName() + '.csv'
            @(
                [PSCustomObject]@{ DeviceName = 'PC-001'; SerialNumber = 'SN001'; PurchaseDate = '2023-01-15'; WarrantyExpires = '2026-01-15'; DeviceID = '1' }
                [PSCustomObject]@{ DeviceName = 'PC-002'; SerialNumber = 'SN002'; PurchaseDate = '2022-06-01'; WarrantyExpires = '2025-06-01'; DeviceID = '2' }
                [PSCustomObject]@{ DeviceName = '  PC-003  '; SerialNumber = '  SN003  '; PurchaseDate = '2021-03-10'; WarrantyExpires = '2024-03-10'; DeviceID = '3' }
            ) | Export-Csv -Path $script:TempCsv -NoTypeInformation
        }

        AfterAll {
            if (Test-Path $script:TempCsv) { Remove-Item $script:TempCsv -Force }
        }

        It 'returns a hashtable' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result | Should -BeOfType [hashtable]
        }

        It 'creates entries keyed by DeviceName' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result.ContainsKey('PC-001') | Should -Be $true
            $result.ContainsKey('PC-002') | Should -Be $true
        }

        It 'creates entries keyed by SerialNumber' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result.ContainsKey('SN001') | Should -Be $true
            $result.ContainsKey('SN002') | Should -Be $true
        }

        It 'trims whitespace from DeviceName and SerialNumber keys' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result.ContainsKey('PC-003') | Should -Be $true
            $result.ContainsKey('SN003') | Should -Be $true
        }

        It 'stores PurchaseDate in each entry' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result['PC-001'].PurchaseDate | Should -Be '2023-01-15'
        }

        It 'stores WarrantyExpires in each entry' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result['SN002'].WarrantyExpires | Should -Be '2025-06-01'
        }

        It 'stores DeviceID in each entry' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result['PC-001'].DeviceID | Should -Be '1'
        }

        It 'DeviceName and SerialNumber entries point to the same data' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:TempCsv
            $result['PC-001'].PurchaseDate | Should -Be $result['SN001'].PurchaseDate
        }
    }

    Context 'with a CSV that has blank DeviceName or SerialNumber' {
        BeforeAll {
            $script:SparseCsv = [System.IO.Path]::GetTempFileName() + '.csv'
            @(
                [PSCustomObject]@{ DeviceName = 'PC-ONLY'; SerialNumber = '';      PurchaseDate = '2023-01-01'; WarrantyExpires = '2026-01-01'; DeviceID = '10' }
                [PSCustomObject]@{ DeviceName = '';        SerialNumber = 'SN-ONLY'; PurchaseDate = '2022-05-05'; WarrantyExpires = '2025-05-05'; DeviceID = '11' }
            ) | Export-Csv -Path $script:SparseCsv -NoTypeInformation
        }

        AfterAll {
            if (Test-Path $script:SparseCsv) { Remove-Item $script:SparseCsv -Force }
        }

        It 'adds a DeviceName-only entry when SerialNumber is blank' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:SparseCsv
            $result.ContainsKey('PC-ONLY') | Should -Be $true
        }

        It 'does not add a blank SerialNumber key' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:SparseCsv
            $result.ContainsKey('') | Should -Be $false
        }

        It 'adds a SerialNumber-only entry when DeviceName is blank' {
            $result = Get-DevicePurchaseDateLookup -CsvPath $script:SparseCsv
            $result.ContainsKey('SN-ONLY') | Should -Be $true
        }
    }
}
