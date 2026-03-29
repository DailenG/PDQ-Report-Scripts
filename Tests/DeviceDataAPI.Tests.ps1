#Requires -Modules Pester

<#
.SYNOPSIS
    Pester tests for the DeviceDataAPI module.

.DESCRIPTION
    Tests config management, cache management, and Dell OAuth token caching.
    All external dependencies (N-Central, Dell API, file I/O where necessary)
    are mocked so these tests run without live infrastructure.

.NOTES
    Run with: Invoke-Pester .\Tests\DeviceDataAPI.Tests.ps1 -Output Detailed
    Requires Pester v5.x: Install-Module Pester -MinimumVersion 5.0 -Force
#>

BeforeAll {
    $modulePath = Join-Path (Split-Path $PSScriptRoot -Parent) 'Modules\DeviceDataAPI.psm1'
    Import-Module $modulePath -Force
}

Describe 'Get-DeviceDataConfig' {
    Context 'when config file does not exist' {
        BeforeEach {
            # Point the module at a path that does not exist
            InModuleScope DeviceDataAPI {
                $script:ConfigPath = 'C:\DoesNotExist\device-data-config.json'
            }
        }

        It 'returns null' {
            $result = Get-DeviceDataConfig
            $result | Should -BeNullOrEmpty
        }
    }

    Context 'when config file contains valid JSON' {
        BeforeEach {
            $tempFile = [System.IO.Path]::GetTempFileName() + '.json'
            $configContent = @{
                NCentral = @{ ServerFQDN = 'nc.test.local'; JWT = 'test-jwt'; CustomerName = 'Test Co' }
                Dell     = @{ ClientID = 'id123'; ClientSecret = 'secret456'; TokenEndpoint = 'https://dell.test/token'; WarrantyEndpoint = 'https://dell.test/warranty' }
                Cache    = @{ MaxAgeHours = 24; LastUpdate = $null }
            } | ConvertTo-Json -Depth 10
            Set-Content -Path $tempFile -Value $configContent -Encoding UTF8

            InModuleScope DeviceDataAPI {
                param($path)
                $script:ConfigPath = $path
            } -Parameters @{ path = $tempFile }
        }

        AfterEach {
            if (Test-Path $tempFile) { Remove-Item $tempFile -Force }
        }

        It 'returns a config object with NCentral properties' {
            $result = Get-DeviceDataConfig
            $result | Should -Not -BeNullOrEmpty
            $result.NCentral.ServerFQDN | Should -Be 'nc.test.local'
            $result.NCentral.JWT | Should -Be 'test-jwt'
            $result.NCentral.CustomerName | Should -Be 'Test Co'
        }

        It 'returns a config object with Dell properties' {
            $result = Get-DeviceDataConfig
            $result.Dell.ClientID | Should -Be 'id123'
            $result.Dell.ClientSecret | Should -Be 'secret456'
        }
    }

    Context 'when config file contains malformed JSON' {
        BeforeEach {
            $tempFile = [System.IO.Path]::GetTempFileName() + '.json'
            Set-Content -Path $tempFile -Value '{ invalid json {{' -Encoding UTF8

            InModuleScope DeviceDataAPI {
                param($path)
                $script:ConfigPath = $path
            } -Parameters @{ path = $tempFile }
        }

        AfterEach {
            if (Test-Path $tempFile) { Remove-Item $tempFile -Force }
        }

        It 'returns null and emits a warning' {
            $result = Get-DeviceDataConfig -WarningAction SilentlyContinue
            $result | Should -BeNullOrEmpty
        }
    }
}

Describe 'Set-DeviceDataConfig' {
    BeforeEach {
        $tempFile = [System.IO.Path]::GetTempFileName() + '.json'
        InModuleScope DeviceDataAPI {
            param($path)
            $script:ConfigPath = $path
        } -Parameters @{ path = $tempFile }
    }

    AfterEach {
        if (Test-Path $tempFile) { Remove-Item $tempFile -Force }
    }

    It 'writes configuration as valid JSON and returns true' {
        $config = @{
            NCentral = @{ ServerFQDN = 'nc.example.com'; JWT = 'jwt-value'; CustomerName = 'Acme' }
            Dell     = @{ ClientID = 'cid'; ClientSecret = 'csecret'; TokenEndpoint = 'https://t'; WarrantyEndpoint = 'https://w' }
            Cache    = @{ MaxAgeHours = 48; LastUpdate = $null }
        }

        $result = Set-DeviceDataConfig -Configuration $config
        $result | Should -Be $true
        Test-Path $tempFile | Should -Be $true

        $saved = Get-Content $tempFile -Raw | ConvertFrom-Json
        $saved.NCentral.ServerFQDN | Should -Be 'nc.example.com'
        $saved.Dell.ClientID | Should -Be 'cid'
        $saved.Cache.MaxAgeHours | Should -Be 48
    }

    It 'updates the in-module config cache' {
        $config = @{
            NCentral = @{ ServerFQDN = 'cached.test'; JWT = 'j'; CustomerName = 'C' }
            Dell     = @{ ClientID = 'd'; ClientSecret = 's'; TokenEndpoint = 't'; WarrantyEndpoint = 'w' }
            Cache    = @{ MaxAgeHours = 12; LastUpdate = $null }
        }

        Set-DeviceDataConfig -Configuration $config | Out-Null

        InModuleScope DeviceDataAPI {
            $script:Config.NCentral.ServerFQDN | Should -Be 'cached.test'
        }
    }
}

Describe 'Import-DeviceDataCache / Export-DeviceDataCache' {
    BeforeEach {
        $tempCsvFile = [System.IO.Path]::GetTempFileName() + '.csv'
        InModuleScope DeviceDataAPI {
            param($path)
            $script:CachePath = $path
        } -Parameters @{ path = $tempCsvFile }
    }

    AfterEach {
        if (Test-Path $tempCsvFile) { Remove-Item $tempCsvFile -Force }
    }

    It 'Import-DeviceDataCache returns null when cache file does not exist' {
        InModuleScope DeviceDataAPI {
            $script:CachePath = 'C:\NoSuchDir\cache.csv'
        }
        $result = Import-DeviceDataCache
        $result | Should -BeNullOrEmpty
    }

    It 'Export-DeviceDataCache writes a readable CSV and returns true' {
        $devices = @(
            [PSCustomObject]@{ DeviceName = 'PC-001'; SerialNumber = 'SN001'; Manufacturer = 'Dell'; Model = 'OptiPlex'; ShipDate = '2023-01-15'; WarrantyExpires = '2026-01-15' }
            [PSCustomObject]@{ DeviceName = 'PC-002'; SerialNumber = 'SN002'; Manufacturer = 'Dell'; Model = 'Latitude'; ShipDate = '2022-06-01'; WarrantyExpires = '2025-06-01' }
        )

        # Mock Get-DeviceDataConfig to return minimal config (avoids timestamp write dependency)
        Mock -ModuleName DeviceDataAPI Get-DeviceDataConfig { return $null }

        $result = Export-DeviceDataCache -DeviceData $devices
        $result | Should -Be $true
        Test-Path $tempCsvFile | Should -Be $true
    }

    It 'round-trips device data through export then import' {
        $original = @(
            [PSCustomObject]@{ DeviceID = '1'; DeviceName = 'PC-001'; SerialNumber = 'SN001'; Manufacturer = 'Dell'; Model = 'OptiPlex'; LastLoggedInUser = 'jsmith'; DeviceClass = 'Workstations - Windows'; OSName = 'Windows 11'; ShipDate = '2023-01-15'; WarrantyExpires = '2026-01-15' }
        )

        Mock -ModuleName DeviceDataAPI Get-DeviceDataConfig { return $null }

        Export-DeviceDataCache -DeviceData $original | Out-Null
        $imported = Import-DeviceDataCache

        $imported | Should -Not -BeNullOrEmpty
        @($imported).Count | Should -Be 1
        @($imported)[0].DeviceName | Should -Be 'PC-001'
        @($imported)[0].SerialNumber | Should -Be 'SN001'
    }
}

Describe 'Test-DeviceDataCacheAge' {
    BeforeEach {
        $tempFile = [System.IO.Path]::GetTempFileName() + '.json'
        InModuleScope DeviceDataAPI {
            param($path)
            $script:ConfigPath = $path
        } -Parameters @{ path = $tempFile }
    }

    AfterEach {
        if (Test-Path $tempFile) { Remove-Item $tempFile -Force }
    }

    It 'returns true (stale) when no config exists' {
        InModuleScope DeviceDataAPI { $script:ConfigPath = 'C:\MissingConfig.json' }
        $result = Test-DeviceDataCacheAge
        $result | Should -Be $true
    }

    It 'returns true (stale) when LastUpdate is null' {
        $config = @{
            NCentral = @{ ServerFQDN = 'x'; JWT = 'y'; CustomerName = 'z' }
            Dell     = @{ ClientID = 'a'; ClientSecret = 'b'; TokenEndpoint = 'c'; WarrantyEndpoint = 'd' }
            Cache    = @{ MaxAgeHours = 24; LastUpdate = $null }
        } | ConvertTo-Json -Depth 10
        Set-Content $tempFile $config -Encoding UTF8

        $result = Test-DeviceDataCacheAge
        $result | Should -Be $true
    }

    It 'returns false (fresh) when LastUpdate is within MaxAgeHours' {
        $recentTimestamp = (Get-Date).AddHours(-1).ToString('o')
        $config = @{
            NCentral = @{ ServerFQDN = 'x'; JWT = 'y'; CustomerName = 'z' }
            Dell     = @{ ClientID = 'a'; ClientSecret = 'b'; TokenEndpoint = 'c'; WarrantyEndpoint = 'd' }
            Cache    = @{ MaxAgeHours = 24; LastUpdate = $recentTimestamp }
        } | ConvertTo-Json -Depth 10
        Set-Content $tempFile $config -Encoding UTF8

        $result = Test-DeviceDataCacheAge
        $result | Should -Be $false
    }

    It 'returns true (stale) when LastUpdate exceeds MaxAgeHours' {
        $oldTimestamp = (Get-Date).AddHours(-25).ToString('o')
        $config = @{
            NCentral = @{ ServerFQDN = 'x'; JWT = 'y'; CustomerName = 'z' }
            Dell     = @{ ClientID = 'a'; ClientSecret = 'b'; TokenEndpoint = 'c'; WarrantyEndpoint = 'd' }
            Cache    = @{ MaxAgeHours = 24; LastUpdate = $oldTimestamp }
        } | ConvertTo-Json -Depth 10
        Set-Content $tempFile $config -Encoding UTF8

        $result = Test-DeviceDataCacheAge
        $result | Should -Be $true
    }

    It 'uses MaxAgeHours from config (e.g. 1 hour)' {
        $slightlyOld = (Get-Date).AddMinutes(-90).ToString('o')
        $config = @{
            NCentral = @{ ServerFQDN = 'x'; JWT = 'y'; CustomerName = 'z' }
            Dell     = @{ ClientID = 'a'; ClientSecret = 'b'; TokenEndpoint = 'c'; WarrantyEndpoint = 'd' }
            Cache    = @{ MaxAgeHours = 1; LastUpdate = $slightlyOld }
        } | ConvertTo-Json -Depth 10
        Set-Content $tempFile $config -Encoding UTF8

        $result = Test-DeviceDataCacheAge
        $result | Should -Be $true
    }
}

Describe 'Get-DellOAuthToken (caching behaviour)' {
    It 'returns a cached token without calling Invoke-RestMethod when token is still valid' {
        InModuleScope DeviceDataAPI {
            $script:DellTokenCache  = 'cached-token-abc'
            $script:DellTokenExpiry = (Get-Date).AddMinutes(30)
        }

        Mock -ModuleName DeviceDataAPI Invoke-RestMethod { throw 'Should not be called' }

        $result = Get-DellOAuthToken -ClientID 'id' -ClientSecret 'secret'
        $result | Should -Be 'cached-token-abc'
        Should -Not -Invoke Invoke-RestMethod -ModuleName DeviceDataAPI
    }

    It 'calls Invoke-RestMethod to fetch a new token when cache is expired' {
        InModuleScope DeviceDataAPI {
            $script:DellTokenCache  = 'old-token'
            $script:DellTokenExpiry = (Get-Date).AddMinutes(-5)  # expired
        }

        Mock -ModuleName DeviceDataAPI Invoke-RestMethod {
            [PSCustomObject]@{ access_token = 'new-token-xyz' }
        }

        $result = Get-DellOAuthToken -ClientID 'id' -ClientSecret 'secret'
        $result | Should -Be 'new-token-xyz'
        Should -Invoke Invoke-RestMethod -ModuleName DeviceDataAPI -Exactly 1
    }

    It 'caches the new token after a successful fetch' {
        InModuleScope DeviceDataAPI {
            $script:DellTokenCache  = $null
            $script:DellTokenExpiry = $null
        }

        Mock -ModuleName DeviceDataAPI Invoke-RestMethod {
            [PSCustomObject]@{ access_token = 'fresh-token' }
        }

        Get-DellOAuthToken -ClientID 'id' -ClientSecret 'secret' | Out-Null

        InModuleScope DeviceDataAPI {
            $script:DellTokenCache | Should -Be 'fresh-token'
            $script:DellTokenExpiry | Should -BeGreaterThan (Get-Date)
        }
    }

    It 'returns null and emits an error when the API call fails' {
        InModuleScope DeviceDataAPI {
            $script:DellTokenCache  = $null
            $script:DellTokenExpiry = $null
        }

        Mock -ModuleName DeviceDataAPI Invoke-RestMethod { throw 'API unavailable' }

        $result = Get-DellOAuthToken -ClientID 'bad' -ClientSecret 'bad' -ErrorAction SilentlyContinue
        $result | Should -BeNullOrEmpty
    }
}

Describe 'Get-DeviceDataLookup' {
    It 'returns an empty hashtable when no config is present' {
        Mock -ModuleName DeviceDataAPI Get-DeviceDataConfig { return $null }

        $result = Get-DeviceDataLookup -WarningAction SilentlyContinue
        $result | Should -BeOfType [hashtable]
        $result.Count | Should -Be 0
    }

    It 'returns an empty hashtable when -SkipCache is specified' {
        $result = Get-DeviceDataLookup -SkipCache
        $result | Should -BeOfType [hashtable]
        $result.Count | Should -Be 0
    }

    It 'builds a lookup keyed by DeviceName and SerialNumber from cached data' {
        Mock -ModuleName DeviceDataAPI Get-DeviceDataConfig {
            [PSCustomObject]@{
                NCentral = @{ ServerFQDN = 'x'; JWT = 'y'; CustomerName = 'z' }
                Dell     = @{ ClientID = 'a'; ClientSecret = 'b' }
                Cache    = @{ MaxAgeHours = 24; LastUpdate = (Get-Date).ToString('o') }
            }
        }
        Mock -ModuleName DeviceDataAPI Test-DeviceDataCacheAge { return $false }
        Mock -ModuleName DeviceDataAPI Import-DeviceDataCache {
            @(
                [PSCustomObject]@{ DeviceID = '1'; DeviceName = 'PC-001'; SerialNumber = 'SN001'; Manufacturer = 'Dell'; Model = 'OptiPlex'; LastLoggedInUser = 'jdoe'; ShipDate = '2023-01-01'; WarrantyExpires = '2026-01-01' }
                [PSCustomObject]@{ DeviceID = '2'; DeviceName = 'PC-002'; SerialNumber = 'SN002'; Manufacturer = 'Dell'; Model = 'Latitude'; LastLoggedInUser = 'jsmith'; ShipDate = '2022-06-01'; WarrantyExpires = '2025-06-01' }
            )
        }

        $result = Get-DeviceDataLookup
        $result | Should -BeOfType [hashtable]
        $result.ContainsKey('PC-001') | Should -Be $true
        $result.ContainsKey('SN001') | Should -Be $true
        $result.ContainsKey('PC-002') | Should -Be $true
        $result['PC-001'].Manufacturer | Should -Be 'Dell'
        $result['SN002'].Model | Should -Be 'Latitude'
    }
}
