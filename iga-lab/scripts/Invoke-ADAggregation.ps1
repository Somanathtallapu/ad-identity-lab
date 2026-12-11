<#
.SYNOPSIS
  Simulates a SailPoint-style aggregation of Active Directory.
.DESCRIPTION
  Pulls every AD account with its department, title, EmployeeID, enabled state
  and group memberships, exports it to CSV, and runs two governance checks:
    - Orphans: accounts with no HR identity (no EmployeeID)
    - Leavers: disabled accounts that still hold group access
.NOTES
  Lab: somu.local (DC01). Run in an elevated PowerShell session on the DC.
#>
param(
    [string]$OutputPath = "C:\IGA\ad_aggregation.csv"
)

Import-Module ActiveDirectory
New-Item -ItemType Directory -Path (Split-Path $OutputPath) -Force | Out-Null

$users = Get-ADUser -Filter * -Properties MemberOf, Department, Title, EmployeeID, Enabled

$report = foreach ($u in $users) {
    $groups = $u.MemberOf | ForEach-Object { (Get-ADGroup $_).Name }
    [PSCustomObject]@{
        Username   = $u.SamAccountName
        Department = $u.Department
        Title      = $u.Title
        EmployeeID = $u.EmployeeID
        Enabled    = $u.Enabled
        Groups     = ($groups -join "; ")
    }
}

$report | Export-Csv $OutputPath -NoTypeInformation
$report | Format-Table -AutoSize

"=== ORPHANS: accounts with no HR record ==="
$report | Where-Object { -not $_.EmployeeID } | Format-Table Username, Department, Enabled

"=== LEAVERS: disabled but still holding access ==="
$report | Where-Object { $_.Enabled -eq $false -and $_.Groups } | Format-Table Username, Groups
