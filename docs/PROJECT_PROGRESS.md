# CarRent Project Progress

Updated: 24 December 2026

| Item | Details |
|---|---|
| Current stage | Stage 3 – Fleet management |
| Current Issue | #21 – M3: Connect fleet management screens to Supabase persistence |
| Current branch | `feature/21-fleet-persistence` |
| Completed work | Stage 1 authentication and Owner-managed Runner provisioning merged in PR #19; Runner least-privilege RLS and safe schedule views merged in PR #20; Issue #6 closed after eidraky approval and passing CI. |
| Current implementation | Owner fleet reads/writes use `public.vehicles`; Runner fleet reads use `public.runner_vehicles`; fleet UI uses persisted rows and supports retiring vehicles. |
| Pull Request | [#22](https://github.com/98534Clarance/CarRent-Car-Rental-Smart-System/pull/22), open and awaiting review |
| Tests | Full Flutter suite: 60 passed. `flutter analyze --no-fatal-infos` exited 0 with 14 infos (12 Material import deprecations and 2 const suggestions in tests). Four mocked PostgREST repository tests passed. |
| Coverage | Not measured |
| CI/CD | PR #20 runs #27 and #28 passed the 38 pgTAP checks, Deno checks, Flutter analysis/tests, and Android debug build. PR #22 run #31 is in progress. |
| Review | PR #22 review requested from LeGamerr and eidraky. |
| Remaining defects | Booking, customer scan and handover flows still use prototype data or local-only state. Runner schedule integration remains outstanding. |
| Blockers | No production Supabase project is configured in this workspace; the existing RLS suite runs against a fresh local Supabase stack in CI. |
| Next stage | Complete and review Issue #21, then proceed to the next M3 requirement. |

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
