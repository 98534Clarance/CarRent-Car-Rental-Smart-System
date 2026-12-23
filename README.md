# CarRent Smart System

## Local configuration

Install dependencies with `flutter pub get`. Obtain the Supabase project URL
and anonymous or publishable client key from the team. In PowerShell, set
`SUPABASE_URL` and `SUPABASE_ANON_KEY` as environment variables, then run:

```powershell
$env:SUPABASE_URL = '<project-url>'
$env:SUPABASE_ANON_KEY = '<anonymous-or-publishable-client-key>'
flutter run --dart-define="SUPABASE_URL=$env:SUPABASE_URL" --dart-define="SUPABASE_ANON_KEY=$env:SUPABASE_ANON_KEY"
```

The URL must use HTTPS, except for a local Supabase endpoint on localhost.
Missing or invalid values stop startup with a configuration message. Flutter
embeds these values in the application: the anonymous/publishable key is public
and must be protected by Supabase RLS. Never use a service-role or secret key
in the app, and never commit credentials or secret-bearing `.env` files.
Key validation checks its format and role, not whether the project accepts it.
Gemini credentials must remain server-side.

`AppStartup` initializes Supabase once and exposes startup state with Provider.
It exposes loading while initialization is pending, the client on success, and
a user-facing error on failure. New application-level state should follow the
same loading/success/error convention and propagate repository failures.
The session repository is a boundary for future authentication work; the
existing login and feature screens remain prototypes and are not connected to
Supabase. Do not query the database directly from widgets.
