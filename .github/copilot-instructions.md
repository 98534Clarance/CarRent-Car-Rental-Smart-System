
# CarRent Smart System — GitHub Copilot Instructions

## 1. Project Context

Project: CarRent — Car Rental Smart System
Organisation: Black Mamba Enterprise
Repository: CarRent-Car-Rental-Smart-System
Framework: Flutter
Language: Dart
Backend target: Supabase
Database: PostgreSQL
AI service: Google Gemini Flash

This project is being developed for the TMA3084 Software Engineering Lab M3 assessment.

Follow the approved SRS v2.0 and SDS v2.0 as the primary project requirements and design references.

Do not invent requirements or claim that functionality is implemented without verifying the source code.

## 2. Existing Repository Structure

The current Flutter source includes:

- lib/main.dart
- lib/screens/
- lib/services/gemini_ocr_service.dart
- lib/theme/app_theme.dart
- test/gemini_ocr_service_test.dart
- test/widget_test.dart
- supabase/migrations/001_init_tables.sql
- supabase/migrations/002_rls_policies.sql

The existing screens include authentication UI, dashboard, vehicle management, booking calendar, customer scanning and handover logging.

The current application contains prototype and simulated functionality.

Do not assume that a screen is connected to Supabase merely because its UI exists.

## 3. Architecture and Implementation

- Follow the approved SDS architecture.
- Separate presentation, business logic, data access and external service responsibilities.
- Use repositories for database operations.
- Avoid placing database queries directly inside presentation widgets.
- Keep services responsible for external integrations.
- Avoid unnecessary duplication of existing classes and functionality.
- Preserve existing UI behaviour unless the requested change requires modification.
- Keep implementation modular and maintainable.

### State Management

Use the Flutter `provider` package for application state management.

New application state management must follow Provider conventions.

Riverpod and GetX were considered as alternatives but were not selected.

## 4. Supabase Integration

The database migrations already define:

- users
- customers
- vehicles
- bookings
- handovers

Use the existing database schema as the starting point.

Before changing SQL migrations:

- Inspect the existing table definitions.
- Preserve existing relationships and constraints.
- Check foreign keys and data types.
- Consider existing RLS policies.
- Avoid destructive schema changes.

Implement Supabase authentication and database access through appropriate application services and repositories.

Do not rely on UI visibility as a security mechanism.

Owner and Runner permissions must be enforced by the backend using authenticated identity and RLS.

Never expose the Supabase service-role key in Flutter.

## 5. Gemini OCR Integration

The existing GeminiOcrService contains image compression, timeout, JSON parsing and manual fallback logic.

Preserve useful existing functionality when integrating OCR.

However, the current direct Gemini API request from Flutter must be replaced with the approved Supabase Edge Function proxy architecture.

Requirements:

- Gemini API credentials must remain server-side.
- Flutter must call the Supabase Edge Function.
- Maintain the twenty-second timeout requirement.
- Maintain the minimum confidence threshold of 0.75 unless the approved requirements specify otherwise.
- Preserve manual fallback for timeout, errors and low-confidence results.
- Require explicit PDPA consent before processing identification documents.
- Do not assume consent is granted by default.
- Allow users to review and correct extracted information before saving.
- Do not log identification numbers, document images, API keys or other sensitive customer information.

Do not invent a Gemini API key or place credentials in source code.

## 6. Customer Data

Customer information must be validated before saving.

Respect the existing database fields and constraints, including:

- full_name
- ic_or_passport
- license_number
- license_expiry
- phone
- email
- address
- ocr_verified
- entry_method
- pdpa_consent
- pdpa_consent_at
- created_by

Use `ocr` or `manual_fallback` consistently for entry_method.

Do not save placeholder customer information as real records.

## 7. Booking and Vehicle Management

Use the existing PostgreSQL schema as the reference for vehicle and booking data.

Preserve:

- Vehicle status constraints.
- Booking status constraints.
- Customer and vehicle foreign-key relationships.
- Booking date validation.
- Existing Owner and Runner access restrictions.

Check for overlapping bookings using reliable backend/database logic rather than relying exclusively on UI validation.

Do not assume that an in-memory list is persistent data.

## 8. Testing

Add or update tests whenever functionality changes.

Cover relevant cases including:

- Successful authentication.
- Invalid credentials.
- Owner and Runner permissions.
- Database operations.
- Booking validation and conflicts.
- OCR consent rejection.
- Image compression.
- OCR successful response.
- OCR timeout.
- OCR low-confidence response.
- OCR manual fallback.
- Customer data validation.

Do not remove existing tests simply to make the test suite pass.

Run:

```bash
flutter pub get
flutter analyze
flutter test
```

Report existing warnings and failures accurately.

## 9. Code Quality

- Use null safety.
- Follow Dart and Flutter conventions.
- Prefer readable, maintainable code.
- Handle asynchronous operations and exceptions properly.
- Dispose of controllers and other resources.
- Avoid hardcoded credentials.
- Avoid unnecessary dependencies.
- Do not introduce unrelated changes.

## 10. Git and Collaboration Rules

- Preserve existing teammate contributions.
- Inspect the current branch and working tree before editing.
- Do not overwrite unrelated work.
- Do not revert files without understanding their changes.
- Do not create commits, push changes or merge branches unless explicitly requested.
- Keep changes focused on the requested issue.
- Explain modified files and the reason for each modification.

## 11. Implementation Reporting

For every requested feature, distinguish between:

1. Implemented.
2. Partially implemented.
3. Not implemented.
4. Not tested.
5. Verified by automated tests.

Never describe simulated UI behaviour as a completed backend integration.

If the SRS and SDS conflict, identify the exact conflict and request clarification instead of silently choosing an interpretation.
