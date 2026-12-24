# CarRent Project Progress

Updated: 24 December 2026

| Item | Details |
|---|---|
| Current stage | Stage 5 – Customer documents and secure OCR |
| Current Issue | #25 – M3: Persist confirmed customers and secure the document scan flow |
| Current branch | `feature/25-customer-document-scan` |
| Completed work | Stage 1 authentication and Owner-managed Runner provisioning merged in PR #19; Runner least-privilege RLS and safe schedule views merged in PR #20; role-safe fleet persistence merged in PR #22; Owner booking persistence, server pricing and overlap prevention merged in PR #24. Issues #6, #21 and #23 are closed. |
| Current implementation | Merged booking persistence calculates pricing server-side, prevents active booking overlaps, and limits Runner calendars to assigned safe rows. Issue #25 adds Owner-only customer creation, consent and review gates, in-memory image preparation/cache, and a JWT-protected Gemini Edge Function with a database-enforced daily scan limit. |
| Pull Request | [#26](https://github.com/98534Clarance/CarRent-Car-Rental-Smart-System/pull/26), open and awaiting CI/review. |
| Tests | Issue #25 local Flutter suite: 75 passed. `flutter analyze --no-fatal-infos` exited 0 with 24 informational notices and no warnings/errors. Deno: 12 existing Runner tests and 10 document-scan tests passed; both Edge Functions type-check. Android debug APK built. PR #26 CI run #39 passed both Supabase RLS/pgTAP and Flutter/Deno/Android jobs. |
| Coverage | Not measured |
| CI/CD | PR #20 runs #27 and #28 passed database authorization, Deno, Flutter and Android checks. PR #22 run #32 passed after retry. PR #24 run #36 passed database authorization and Flutter/Deno/Android checks. PR #26 run #39 passed both workflow jobs, including migration authorization tests. |
| Review | PR #24 merged; PR #26 for Issue #25 is open with checks passing and awaits review. |
| Remaining defects | Customer/document capture and handover persistence remain outstanding; test documentation and User Manual requirements also need M3 review. |
| Blockers | No production Supabase project is configured in this workspace. Local Supabase CLI and Docker are unavailable; database checks run in CI. |
| Next stage | Complete Issue #25, then persist role-safe handover logs and finish M3 test/documentation requirements. |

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
