# CarRent Project Progress

Updated: 24 December 2026

| Item | Details |
|---|---|
| Current stage | Stage 4 – Booking and pricing |
| Current Issue | #23 – M3: Persist Owner bookings, pricing, and conflict prevention |
| Current branch | `feature/23-booking-persistence` |
| Completed work | Stage 1 authentication and Owner-managed Runner provisioning merged in PR #19; Runner least-privilege RLS and safe schedule views merged in PR #20; role-safe Supabase fleet persistence merged in PR #22. Issues #6 and #21 are closed. |
| Current implementation | Owner bookings, customer selection and runner assignment use Supabase persistence; booking totals and vehicle eligibility are enforced by database trigger; an exclusion constraint prevents overlapping active bookings; Runner schedule uses the safe assigned-only view and omits financial data. |
| Pull Request | [#24](https://github.com/98534Clarance/CarRent-Car-Rental-Smart-System/pull/24), open and awaiting CI/review. |
| Tests | Flutter suite: 67 passed. `flutter analyze --no-fatal-infos` exited 0 with 20 infos and no warnings/errors. SQL migration and pgTAP checks have not yet run locally; Supabase CLI and Docker are unavailable in this workspace, so CI verification is still required. |
| Coverage | Not measured |
| CI/CD | PR #20 runs #27 and #28 passed the 38 pgTAP checks, Deno checks, Flutter analysis/tests, and Android debug build. PR #22 run #32 passed the RLS tests, Deno checks, Flutter analysis/tests, and Android debug build after retry. Issue #23 SQL CI verification is pending. |
| Review | PR #24 is open; reviewer requests are pending. |
| Remaining defects | Customer/document capture and handover persistence remain outstanding. |
| Blockers | No production Supabase project is configured in this workspace; local Supabase CLI and Docker are unavailable, so migration verification depends on CI. |
| Next stage | Complete and review Issue #23; then proceed to customer/document capture persistence and the remaining M3 requirements. |

## M3 RLS audit findings (resolved by PR #20)

- SRS BR-05 and NFR-07 require backend rejection of Runner access to customer IC/licence details, booking totals and deposits, staff management, and Owner-only vehicle rates.
- Migration 002 grants Runners broad row access to all customer, user, booking and handover records. Row-level policies do not hide sensitive columns.
- Runner vehicle updates are not limited to status and mileage, and Runner booking updates allow assigned and unassigned rows with broad column changes.
- Migration 003 correctly makes `get_my_role()` return null for inactive profiles; migration 004 must preserve that behavior.

Issue #6 was closed after PR #20 merged on 24 December 2026. eidraky approved the change, and CI runs #27 and #28 passed the SQL authorization suite, Flutter checks and Android debug build.

## CI failure record

| Item | Details |
|---|---|
| PR | [#20](https://github.com/98534Clarance/CarRent-Car-Rental-Smart-System/pull/20) |
| Failed workflow | CarRent CI/CD, run #26, Supabase RLS Authorization Tests |
| Failure | The test file stopped at a data-modifying CTE nested in a pgTAP argument; pgTAP also interpreted three-argument `throws_ok` calls as expected error-message assertions. |
| Root cause | Test harness syntax and assertion overload usage; the new migration applied successfully and Supabase configuration validated. |
| Fix | Moved update/delete CTEs to top-level test statements and supplied exact SQLSTATE, error text and description to `throws_ok`. |
| Verification | GitHub Actions run #27 passed all 38 pgTAP cases, Deno checks, Flutter analysis/tests, and the Android debug build. |
| Status | Fixed and verified |
