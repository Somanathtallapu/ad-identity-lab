# Identity Governance (IGA) Lab: SailPoint concepts on Active Directory

A hands-on lab that reproduces the core of an identity governance platform like
**SailPoint** using PowerShell against the `somu.local` domain (DC01). The goal was
to understand what SailPoint actually does under the hood (aggregation, correlation,
joiner/mover/leaver detection and remediation) by building it myself.

Built and verified December 10–11, 2026, alongside the
**SailPoint Identity Security Leader Credential** (passed Dec 10, 2026).

---

## Concepts mapped to the lab

| SailPoint concept | What I built |
|---|---|
| **Source / aggregation** | Pulled every AD account, attribute and group membership into a CSV |
| **Authoritative source** | An HR feed (`hr_feed.csv`) that decides who exists and their status |
| **Correlation** | Matched AD accounts to HR identities: primary by EmployeeID, secondary by name |
| **Identity cube** | One row per person: HR status + department + AD account + groups |
| **Orphan accounts** | AD accounts that correlate to no HR identity |
| **Joiner / Mover / Leaver** | Reports for missing accounts, stale access, and terminated users with access |
| **Remediation** | Created the joiner, stripped the leaver, removed old-role access |

---

## Day 1: Aggregation and governance checks

Seeded the directory with HR attributes and planted realistic problems: a
contractor with no HR record (orphan) and a terminated employee whose account was
disabled but whose group access was never removed (leaver).

![AD user inventory](screenshots/01-ad-user-inventory.png)
![Seeding HR attributes](screenshots/02-seed-hr-attributes.png)

Script: [`scripts/Invoke-ADAggregation.ps1`](scripts/Invoke-ADAggregation.ps1)

![Aggregation output with orphan and leaver checks](screenshots/03-day1-aggregation-findings.png)

### Findings

| # | Account | Issue | Risk |
|---|---|---|---|
| 1 | tom.riley | Disabled, still in `GRP-Finance-Share` and `Helpdesk` | High: re-enable = instant finance access |
| 2 | nina.okafor | No EmployeeID, active, in `HR-Staff` | High: unknown identity with HR data access |
| 3 | aarav.patel | Sales department, member of `Finance-Staff` | Medium: access outlier |
| 4 | marcus.lee | IT department, member of `HR-Staff` | Medium: access from a previous role |
| 5 | test.audit | Disabled, still in `Helpdesk` | Low/medium |
| 6 | Administrator | Domain Admin with no owner or HR identity | High value: PAM candidate |
| 7 | svc-sql | Active service account with no owner | Medium: no accountability |

Guest and krbtgt are built-in accounts and were treated as expected exceptions.

---

## Day 2: Correlation to an authoritative source and JML

HR feed: [`scripts/hr_feed.csv`](scripts/hr_feed.csv) (7 identities, one terminated,
one new hire with no account yet).

Script: [`scripts/Invoke-HRCorrelation.ps1`](scripts/Invoke-HRCorrelation.ps1)

![Correlation before fixes](screenshots/04-day2-correlation-before.png)

- 6 accounts correlated on the **primary rule** (EmployeeID)
- `nina.okafor` correlated only on the **secondary rule** (name), so she was not a
  true orphan but a data-quality gap. Fixed by writing her EmployeeID to AD, after
  which she correlated on the primary rule:

![Secondary match fixed](screenshots/05-day2-secondary-match-fixed.png)

![Movers and true orphans](screenshots/06-day2-movers-orphans.png)

### Remediation (JML actions)

| Type | Account | Action |
|---|---|---|
| Joiner | lisa.wong (E1007) | Account created from the HR record, `HR-Staff` granted, forced password change at first logon |
| Leaver | tom.riley (Terminated) | Removed from `GRP-Finance-Share` and `Helpdesk` |
| Mover | marcus.lee (now IT) | Removed old-role `HR-Staff` access |
| Outlier | nina.okafor (contractor) | Removed `HR-Staff`, no business justification |
| Orphan | svc-sql | Owner recorded (`marcus.lee`, IT) |
| Review | aarav.patel | Left for manager access certification, not removed unilaterally |

![JML remediation](screenshots/07-day2-jml-remediation.png)

### After

Joiner and leaver reports empty, all 7 HR identities correlated on EmployeeID:

![Correlation after remediation](screenshots/08-day2-correlation-after.png)

---

## Bonus: privileged account password policy (PAM)

While recovering the lab, password resets for `Administrator` kept failing despite
meeting the default domain policy. The cause was a **fine-grained password policy**
I had built earlier: 20-character minimum for Domain Admins. A good example of
stricter controls on privileged accounts.

![Admin PSO](screenshots/09-pso-admin-policy.png)

---

## Problems hit and how they were resolved

- **Locked out of the DC** (forgotten admin password): booted the Server ISO into
  WinRE, temporarily swapped `utilman.exe` for `cmd.exe` to get a SYSTEM shell at the
  logon screen, reset the password with `Set-ADAccountPassword -Reset`, then restored
  the original binary and **verified it by SHA-256 hash**. Lesson: console access
  defeats passwords, which is why BitLocker and physical security matter.
- **Half-created joiner:** `New-ADUser` created `lisa.wong` disabled when the
  password step failed. Fixed by resetting the password and enabling the account.
  Real provisioning engines log and retry this exact failure.
- **Hidden-input typing in a VM:** symbols typed into `Read-Host -AsSecureString`
  were mapped differently by the VM keyboard layout, so passwords failed policy.

---

## Next

- Day 3: Roles and access profiles (birthright access by department)
- Day 4: Access requests, approvals and provisioning
- Day 5: Access certifications and separation of duties
