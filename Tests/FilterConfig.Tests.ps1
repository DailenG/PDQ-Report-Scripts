#Requires -Modules Pester

<#
.SYNOPSIS
    Pester tests for filter-config-Inventory.json schema and content.

.DESCRIPTION
    Validates that the shipped filter-config-Inventory.json is well-formed,
    contains the required structure, and does not include known placeholder entries
    that should not appear in a public release.

.NOTES
    Run with: Invoke-Pester .\Tests\FilterConfig.Tests.ps1 -Output Detailed
#>

BeforeAll {
    $configPath = Join-Path (Split-Path $PSScriptRoot -Parent) 'filter-config-Inventory.json'
    $script:ConfigExists = Test-Path $configPath

    if ($script:ConfigExists) {
        $script:RawJson   = Get-Content $configPath -Raw
        $script:Config    = $script:RawJson | ConvertFrom-Json
    }
}

Describe 'filter-config-Inventory.json exists' {
    It 'the file is present in the repository root' {
        $script:ConfigExists | Should -Be $true
    }
}

Describe 'filter-config-Inventory.json is valid JSON' {
    It 'parses without error' {
        { $script:RawJson | ConvertFrom-Json } | Should -Not -Throw
    }
}

Describe 'filter-config-Inventory.json schema' {
    It 'has a top-level "vendors" property' {
        $script:Config.PSObject.Properties.Name | Should -Contain 'vendors'
    }

    It '"vendors" is an array' {
        ($script:Config.vendors -is [array]) | Should -Be $true
    }

    It '"vendors" array is not empty' {
        $script:Config.vendors.Count | Should -BeGreaterThan 0
    }

    It 'every vendor entry is a non-empty string' {
        foreach ($vendor in $script:Config.vendors) {
            $vendor | Should -Not -BeNullOrEmpty
            $vendor | Should -BeOfType [string]
        }
    }
}

Describe 'filter-config-Inventory.json does not contain placeholder entries' {
    It 'does not contain "SampleSecurityVendor*"' {
        $script:Config.vendors | Should -Not -Contain 'SampleSecurityVendor*'
    }

    It 'does not contain "SampleManagementVendor*"' {
        $script:Config.vendors | Should -Not -Contain 'SampleManagementVendor*'
    }
}

Describe 'filter-config-Inventory.json expected vendor entries' {
    # Spot-check that the well-known vendors are present
    It "contains expected vendor '<Vendor>'" -TestCases @(
        @{ Vendor = 'Autodesk*' }
        @{ Vendor = 'Trimble*' }
        @{ Vendor = 'Bluebeam*' }
        @{ Vendor = 'PTC*' }
    ) {
        param($Vendor)
        $script:Config.vendors | Should -Contain $Vendor
    }
}

Describe 'filter-config-Inventory.json wildcard patterns are well-formed' {
    It 'no vendor entry starts with a bare asterisk (over-broad match)' {
        foreach ($vendor in $script:Config.vendors) {
            $vendor | Should -Not -Match '^\*'
        }
    }

    It 'no vendor entry is only an asterisk' {
        $script:Config.vendors | Should -Not -Contain '*'
    }
}
