#Requires -Modules Pester

<#
.SYNOPSIS
    Pester tests for Get-InstallationTrends in Helpers\InstallationHelpers.ps1.

.NOTES
    Run with: Invoke-Pester .\Tests\InstallationTrends.Tests.ps1 -Output Detailed
#>

BeforeAll {
    . (Join-Path (Split-Path $PSScriptRoot -Parent) 'Helpers\InstallationHelpers.ps1')
}

Describe 'Get-InstallationTrends' {

    It 'returns an empty array for null input' {
        $result = Get-InstallationTrends -Applications $null
        @($result).Count | Should -Be 0
    }

    It 'returns an empty array for an empty array' {
        $result = Get-InstallationTrends -Applications @()
        @($result).Count | Should -Be 0
    }

    It 'excludes entries with no InstallDate' {
        $apps = @(
            [PSCustomObject]@{ InstallDate = $null }
            [PSCustomObject]@{ InstallDate = '' }
        )
        $result = Get-InstallationTrends -Applications $apps
        @($result).Count | Should -Be 0
    }

    It 'excludes entries older than the Days window' {
        $old = (Get-Date).AddDays(-400).ToString('yyyy-MM-dd')
        $apps = @([PSCustomObject]@{ InstallDate = $old })
        $result = Get-InstallationTrends -Applications $apps -Days 365
        @($result).Count | Should -Be 0
    }

    It 'includes entries within the Days window' {
        $recent = (Get-Date).AddDays(-30).ToString('yyyy-MM-dd')
        $apps = @([PSCustomObject]@{ InstallDate = $recent })
        $result = Get-InstallationTrends -Applications $apps -Days 365
        @($result).Count | Should -Be 1
    }

    It 'groups multiple installations in the same month into one entry' {
        $month = (Get-Date).AddDays(-10)
        $apps = @(
            [PSCustomObject]@{ InstallDate = $month.ToString('yyyy-MM-01') }
            [PSCustomObject]@{ InstallDate = $month.ToString('yyyy-MM-15') }
            [PSCustomObject]@{ InstallDate = $month.ToString('yyyy-MM-20') }
        )
        $result = Get-InstallationTrends -Applications $apps -Days 365
        @($result).Count | Should -Be 1
        $result[0].InstallCount | Should -Be 3
    }

    It 'produces one entry per distinct month' {
        $apps = @(
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-10).ToString('yyyy-MM-dd') }
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-40).ToString('yyyy-MM-dd') }
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-70).ToString('yyyy-MM-dd') }
        )
        $result = Get-InstallationTrends -Applications $apps -Days 365
        @($result).Count | Should -Be 3
    }

    It 'returns entries sorted chronologically by month' {
        $apps = @(
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-70).ToString('yyyy-MM-dd') }
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-10).ToString('yyyy-MM-dd') }
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-40).ToString('yyyy-MM-dd') }
        )
        $result = Get-InstallationTrends -Applications $apps -Days 365
        $months = $result | Select-Object -ExpandProperty Month
        $months | Should -Be ($months | Sort-Object)
    }

    It 'each result entry has Month and InstallCount properties' {
        $apps = @([PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-5).ToString('yyyy-MM-dd') })
        $result = Get-InstallationTrends -Applications $apps -Days 365
        $result[0].PSObject.Properties.Name | Should -Contain 'Month'
        $result[0].PSObject.Properties.Name | Should -Contain 'InstallCount'
    }

    It 'Month property is formatted as yyyy-MM' {
        $apps = @([PSCustomObject]@{ InstallDate = '2025-03-15' })
        $result = Get-InstallationTrends -Applications $apps -Days 9999
        $result[0].Month | Should -Match '^\d{4}-\d{2}$'
    }

    It 'silently skips entries with unparseable dates' {
        $apps = @(
            [PSCustomObject]@{ InstallDate = 'not-a-date' }
            [PSCustomObject]@{ InstallDate = (Get-Date).AddDays(-5).ToString('yyyy-MM-dd') }
        )
        $result = Get-InstallationTrends -Applications $apps -Days 365
        @($result).Count | Should -Be 1
    }

    It 'uses 365 days as the default window' {
        $justInside  = (Get-Date).AddDays(-364).ToString('yyyy-MM-dd')
        $justOutside = (Get-Date).AddDays(-366).ToString('yyyy-MM-dd')
        $apps = @(
            [PSCustomObject]@{ InstallDate = $justInside }
            [PSCustomObject]@{ InstallDate = $justOutside }
        )
        $result = Get-InstallationTrends -Applications $apps
        @($result).Count | Should -Be 1
    }
}
