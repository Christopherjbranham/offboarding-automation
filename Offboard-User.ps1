<#
.SYNOPSIS
    Offboarding Automation Script (Hybrid: On‑Prem AD + Microsoft 365)
    Template version for public use

.DESCRIPTION
    Disables a user in on‑prem Active Directory, moves them to a Disabled OU, hides them
    from the global address list, removes them from AD and Microsoft 365 groups,
    removes Microsoft 365 licenses, blocks sign‑in, and clears any MFA methods. The
    script writes progress messages to a transcript for auditing and troubleshooting.

.NOTES
    Customize the parameter values or pass them in at runtime as needed. This template
    uses placeholder values (e.g. example.com) that should be replaced with
    appropriate values for your environment.
#>

[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)]
    [string]$SamAccountName,                       # e.g. 'jane.doe'

    [Parameter(Mandatory)]
    [string]$UserPrincipalName,                    # e.g. 'jane.doe@example.com'

    [Parameter()]
    [string]$TicketNumber = "TICKET‑000000",       # optional tracking number

    [Parameter()]
    [string]$Initials = "AB",                      # operator initials

    [Parameter()]
    [string]$DisabledOU = "OU=_Disabled,OU=Users,DC=corp,DC=example,DC=com",

    [Parameter()]
    [string]$TranscriptPath = "$env:USERPROFILE\Downloads\$SamAccountName‑termination_transcript.txt"
)

# --- START TRANSCRIPT ---
Start‑Transcript -Path $TranscriptPath -Append

# --- MODULES + CONNECTIONS ---
Import-Module ActiveDirectory -ErrorAction Stop
Import-Module ExchangeOnlineManagement -ErrorAction Stop

# Connect using your admin account or managed identity as appropriate
# Update this to your own admin UPN or remove if using an existing session
$adminUpn = "<admin_upn@example.com>"
Connect-ExchangeOnline -UserPrincipalName $adminUpn
Start-Sleep -Seconds 3

# Microsoft Graph scopes may be trimmed or expanded per your policy
Connect-MgGraph -Scopes `
    "User.ReadWrite.All",
    "Directory.ReadWrite.All",
    "DeviceManagementManagedDevices.ReadWrite.All",
    "Group.ReadWrite.All"
Start-Sleep -Seconds 3

$today = Get-Date -Format "MM/dd/yyyy"

# --- DISABLE ON‑PREM AD ACCOUNT ---
if ($PSCmdlet.ShouldProcess($SamAccountName, "Disable‑ADAccount")) {
    Disable-ADAccount -Identity $SamAccountName
    Set-ADUser -Identity $SamAccountName -Description "Disabled $today $Initials Ticket $TicketNumber"
}
Start-Sleep -Seconds 2

# --- VALIDATE DISABLE ---
$adUser = Get-ADUser -Identity $SamAccountName -Properties Enabled, DistinguishedName
if (-not $adUser.Enabled) { Write-Host "✅ AD account is disabled" } else { Write-Host "❌ AD account still ENABLED" }
Start-Sleep -Seconds 2

# --- MOVE TO _Disabled OU ---
try {
    if ($PSCmdlet.ShouldProcess($SamAccountName, "Move‑ADObject to $DisabledOU")) {
        Move-ADObject -Identity $adUser.DistinguishedName -TargetPath $DisabledOU -ErrorAction Stop
    }
    Start-Sleep -Seconds 2
    $adUserPostMove = Get-ADUser -Identity $SamAccountName
    if ($adUserPostMove.DistinguishedName -like "*$($DisabledOU.Replace('\', '\\'))*") {
        Write-Host "✅ User moved to Disabled OU"
    } else {
        Write-Host "❌ User not moved to Disabled OU"
    }
} catch {
    Write-Host "❌ Move to Disabled OU failed: $($_.Exception.Message)"
}
Start-Sleep -Seconds 2

# --- HIDE FROM GAL ---
try {
    if ($PSCmdlet.ShouldProcess($SamAccountName, "Hide from GAL")) {
        Set-ADUser $SamAccountName -Replace @{ msExchHideFromAddressLists = $true }
    }
    Start-Sleep -Seconds 1
    $hidden = (Get-ADUser $SamAccountName -Properties msExchHideFromAddressLists).msExchHideFromAddressLists
    if ($hidden -eq $true) { Write-Host "✅ User hidden from address lists" } else { Write-Host "❌ Failed to hide from GAL" }
} catch {
    Write-Host "❌ Error updating GAL visibility: $($_.Exception.Message)"
}
Start-Sleep -Seconds 1

# --- REMOVE FROM AD GROUPS ---
$adGroups = Get-ADUser $SamAccountName -Properties MemberOf | Select-Object -ExpandProperty MemberOf
foreach ($groupDn in $adGroups) {
    try {
        if ($PSCmdlet.ShouldProcess($SamAccountName, "Remove from AD group $groupDn")) {
            Remove-ADGroupMember -Identity $groupDn -Members $SamAccountName -Confirm:$false
        }
        Write-Host "✅ Removed from AD group: $groupDn"
    } catch {
        Write-Host "❌ Failed to remove from AD group: $groupDn - $($_.Exception.Message)"
    }
    Start-Sleep -Milliseconds 500
}
Start-Sleep -Seconds 1

# --- REMOVE FROM M365 GROUPS ---
$mgUser = Get-MgUser -UserId $UserPrincipalName
$m365Groups = Get-MgUserMemberOf -UserId $mgUser.Id | Where-Object { $_.OdataType -eq "#microsoft.graph.group" }
foreach ($group in $m365Groups) {
    try {
        if ($PSCmdlet.ShouldProcess($UserPrincipalName, "Remove from M365 group $($group.Id)")) {
            Remove-MgGroupMember -GroupId $group.Id -DirectoryObjectId $mgUser.Id -ErrorAction Stop
        }
        Start-Sleep -Milliseconds 500
        $members = Get-MgGroupMember -GroupId $group.Id -All
        if ($members.Id -notcontains $mgUser.Id) {
            $name = $group.AdditionalProperties.displayName
            Write-Host "✅ Removed from M365 group: $name"
        } else {
            Write-Host "❌ Still present in group: $($group.Id)"
        }
    } catch {
        Write-Host "❌ Failed to remove from M365 group: $($group.Id) - $($_.Exception.Message)"
    }
}
Start-Sleep -Seconds 1

# --- REMOVE M365 LICENSES ---
$licenses = Get-MgUserLicenseDetail -UserId $mgUser.Id
if ($licenses.Count -gt 0) {
    $skuIds = $licenses | Select-Object -ExpandProperty SkuId
    foreach ($sku in $skuIds) {
        if ($PSCmdlet.ShouldProcess($UserPrincipalName, "Remove license $sku")) {
            Set-MgUserLicense -UserId $mgUser.Id -RemoveLicenses @($sku) -AddLicenses @{}
        }
        Start-Sleep -Seconds 1
    }
    $recheck = Get-MgUserLicenseDetail -UserId $mgUser.Id
    if (-not $recheck) { Write-Host "✅ Microsoft 365 licenses removed" }
    else {
        $remaining = ($recheck | Select-Object -ExpandProperty SkuPartNumber) -join ", "
        Write-Host "❌ Licenses still assigned: $remaining"
    }
} else {
    Write-Host "ℹ️ No licenses assigned to user"
}
Start-Sleep -Seconds 1

# --- BLOCK SIGN‑IN IN ENTRA ID ---
try {
    if ($PSCmdlet.ShouldProcess($UserPrincipalName, "Block sign‑in")) {
        Update-MgUser -UserId $UserPrincipalName -AccountEnabled:$false
    }
    Write-Host "✅ Microsoft 365 sign‑in blocked"
} catch {
    Write-Host "❌ Failed to block sign‑in: $($_.Exception.Message)"
}
Start-Sleep -Seconds 1

# --- REMOVE MFA METHODS ---
try {
    $authMethods = Get-MgUserAuthenticationMethod -UserId $UserPrincipalName -ErrorAction Stop
    foreach ($method in $authMethods) {
        if ($PSCmdlet.ShouldProcess($UserPrincipalName, "Remove MFA method $($method.Id)")) {
            Remove-MgUserAuthenticationMethod -UserId $UserPrincipalName -AuthenticationMethodId $method.Id
        }
        Write-Host "✅ Removed MFA method: $($method.Id)"
        Start-Sleep -Milliseconds 400
    }
} catch {
    Write-Host "❌ Failed to remove MFA methods - $($_.Exception.Message)"
}

# --- FINAL WRAP‑UP ---
Write-Host "`n--- Offboarding script completed for $UserPrincipalName ---"
Write-Host "Next steps:"
Write-Host "- Collect and RMA any assigned hardware"
Write-Host "- Review access to VPN, SSO, and third‑party SaaS"
Write-Host "- Close or transfer any owned resources and shared mailboxes"
Write-Host "- Attach transcript to the ticket for audit"
Stop-Transcript