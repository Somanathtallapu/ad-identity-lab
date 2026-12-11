<#
.SYNOPSIS
  Correlates AD accounts to an HR feed (the authoritative source) and reports
  Joiner / Mover / Leaver issues - the way SailPoint builds identity cubes.
.DESCRIPTION
  Correlation rules:
    1. Primary   - AD EmployeeID = HR EmployeeID
    2. Secondary - AD Name       = HR FullName   (fallback; flags a data-quality gap)
  Reports:
    - Joiners:  active in HR, no AD account
    - Leavers:  terminated in HR, still enabled or holding groups
    - Movers:   HR department vs current group access (review)
    - Orphans:  AD accounts with no HR identity
.NOTES
  Lab: somu.local (DC01). Run in an elevated PowerShell session on the DC.
#>
param(
    [string]$HRFeed     = "C:\IGA\hr_feed.csv",
    [string]$OutputPath = "C:\IGA\correlation.csv"
)

Import-Module ActiveDirectory
$hr = Import-Csv $HRFeed
$ad = Get-ADUser -Filter * -Properties EmployeeID, Department, Enabled, MemberOf

$results = foreach ($a in $ad) {
    $match = $null; $method = "UNCORRELATED"
    if ($a.EmployeeID) {
        $match = $hr | Where-Object { $_.EmployeeID -eq $a.EmployeeID }
        if ($match) { $method = "Primary (EmployeeID)" }
    }
    if (-not $match) {
        $match = $hr | Where-Object { $_.FullName -eq $a.Name }
        if ($match) { $method = "Secondary (Name)" }
    }
    $groups = $a.MemberOf | ForEach-Object { (Get-ADGroup $_).Name }
    [PSCustomObject]@{
        Account     = $a.SamAccountName
        Correlation = $method
        HR_ID       = $match.EmployeeID
        HR_Status   = $match.Status
        HR_Dept     = $match.Department
        AD_Dept     = $a.Department
        AD_Enabled  = $a.Enabled
        Groups      = ($groups -join "; ")
    }
}

$results | Export-Csv $OutputPath -NoTypeInformation
$results | Format-Table Account, Correlation, HR_ID, HR_Status, AD_Enabled -AutoSize

"=== JOINERS: in HR, no AD account ==="
$hr | Where-Object { $_.Status -eq "Active" -and $_.EmployeeID -notin $results.HR_ID } |
    Format-Table EmployeeID, FullName, Department

"=== LEAVERS: terminated in HR but still enabled or holding groups ==="
$results | Where-Object { $_.HR_Status -eq "Terminated" -and ($_.AD_Enabled -or $_.Groups) } |
    Format-Table Account, AD_Enabled, Groups

"=== SECONDARY MATCHES: fix the missing EmployeeID ==="
$results | Where-Object { $_.Correlation -like "Secondary*" } | Format-Table Account, HR_ID

"=== MOVERS: HR department vs group access (review) ==="
$results | Where-Object { $_.HR_ID } | Format-Table Account, HR_Dept, Groups

"=== ORPHANS: no HR identity at all ==="
$results | Where-Object { $_.Correlation -eq "UNCORRELATED" } | Format-Table Account, AD_Enabled, Groups
