# CarRent Project Progress

Updated: 24 December 2026

| Item | Details |
|---|---|
| Current stage | Stage 2 – Backend security and database |
| Current Issue | #6 – Database Schema and RLS Least-Privilege Compliance (reopened after the M3 audit found BR-05 / NFR-07 gaps) |
| Current branch | `feature/6-rls-least-privilege` |
| Completed work | Stage 1 authentication and Owner-managed Runner provisioning merged in PR #19; active-profile role checks; initial Owner bootstrap instructions |
| Current implementation | Forward-only migration 004 narrows Runner table access and adds safe schedule views; pgTAP authorization suite and local Supabase CI job are in progress |
| Commit | Not committed yet |
| Pull Request | Not created yet |
| Tests | Prior merged baseline: Flutter 53 passed; Deno 12 passed; GitHub Actions run #24 passed Deno, Flutter and Android checks. Database suite run #26 found test harness errors; corrections are prepared but not yet verified. |
| Coverage | Not measured |
| CI/CD | PR #19 run #24 passed. PR #20 run #26: config validation and migration application passed; pgTAP suite failed on test syntax/expectations; Flutter analysis and tests passed; Android build was still running at last check. |
| Review | Issue #6 remains assigned to eidraky, who implemented the original schema and RLS policies; no new PR review requested yet |
| Remaining defects | The current policies allow Runners to read sensitive customer data and broad bookings/users/handovers, and to update vehicle and booking rows beyond BR-05. Fleet, booking and handover screens remain prototype data and are not connected to Supabase. |
| Blockers | Supabase CLI and Docker are not installed in this workspace, so the new pgTAP suite cannot be run locally; CI is configured to run it in an ephemeral local Supabase stack. |
| Next stage | Complete and review Issue #6, then proceed to Stage 3 Fleet Management |

## M3 RLS audit findings

- SRS BR-05 and NFR-07 require backend rejection of Runner access to customer IC/licence details, booking totals and deposits, staff management, and Owner-only vehicle rates.
- Migration 002 grants Runners broad row access to all customer, user, booking and handover records. Row-level policies do not hide sensitive columns.
- Runner vehicle updates are not limited to status and mileage, and Runner booking updates allow assigned and unassigned rows with broad column changes.
- Migration 003 correctly makes `get_my_role()` return null for inactive profiles; migration 004 must preserve that behavior.

This report records observed results only. Issue #6 remains in progress until the SQL authorization suite, Flutter checks and CI pass and the linked PR is reviewed and merged.

## CI failure record

| Item | Details |
|---|---|
| PR | [#20](https://github.com/98534Clarance/CarRent-Car-Rental-Smart-System/pull/20) |
| Failed workflow | CarRent CI/CD, run #26, Supabase RLS Authorization Tests |
| Failure | The test file stopped at a data-modifying CTE nested in a pgTAP argument; pgTAP also interpreted three-argument `throws_ok` calls as expected error-message assertions. |
| Root cause | Test harness syntax and assertion overload usage; the new migration applied successfully and Supabase configuration validated. |
| Fix | Moved update/delete CTEs to top-level test statements and supplied exact SQLSTATE, error text and description to `throws_ok`. |
| Verification | Awaiting a new GitHub Actions run; no database test pass is claimed. |
| Status | Fix prepared, not yet verified |
