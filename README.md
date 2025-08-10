# Offboarding Automation Script

This repository contains a template PowerShell script, `Offboard‑User.ps1`, designed to streamline
the process of offboarding users from a hybrid environment that uses both on‑prem Active
Directory and Microsoft 365 (Entra ID). The script disables the user in AD, moves the
object to a disabled Organizational Unit, hides the account from the global address
list, removes group memberships and licenses, blocks sign‑in, and clears any multi‑factor
authentication (MFA) methods. It also writes its output to a transcript file for
auditing and troubleshooting purposes.

## Usage

1. Clone this repository or copy `Offboard‑User.ps1` into your own scripts directory.
2. Customize the default parameter values at the top of the script (such as
   `DisabledOU` and `$adminUpn`) to match your environment. Placeholders like
   `example.com` should be replaced with your organization’s domain.
3. Open an elevated PowerShell session on a system with the necessary modules
   installed (`ActiveDirectory`, `ExchangeOnlineManagement`, and the
   `Microsoft.Graph` modules). Connect to your Exchange Online and Graph
   environments with appropriate permissions.
4. Run the script, providing at minimum the `SamAccountName` and
   `UserPrincipalName` parameters:

   ```powershell
   .\Offboard‑User.ps1 \`
     -SamAccountName "jane.doe" \`
     -UserPrincipalName "jane.doe@example.com" \`
     -TicketNumber "INC‑123456" \`
     -Initials "JD" \`
     -WhatIf
   ```

   The `-WhatIf` switch performs a dry run and prints what actions would be
   taken. Remove `-WhatIf` when ready to perform the actual offboarding.
5. Review the transcript file generated in your Downloads folder for a
   record of the operations performed.

## Notes

- **Template scope**: This script is a starting point. You should review the logic
  and modify it to suit your organization’s policies. For example, you may need
  to add additional cleanup steps (closing service accounts, revoking third‑party
  app access) or adjust the Graph scopes.
- **Safety**: The script uses the `ShouldProcess` pattern, so you can specify
  `-WhatIf` or `-Confirm` at runtime to control execution. Always test in a
  non‑production environment before using on live accounts.
- **Modules and scopes**: Ensure the requisite modules are installed and that
  the Graph scopes used (`User.ReadWrite.All`, `Directory.ReadWrite.All`,
  etc.) align with your organization’s least‑privilege guidelines.

## License

This project is licensed under the terms of the MIT License. See
the [LICENSE](LICENSE) file for details.