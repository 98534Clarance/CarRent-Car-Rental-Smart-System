# CarRent Smart System

## Local configuration

Install dependencies with `flutter pub get`. Obtain the Supabase project URL
and anonymous or publishable client key from the team. Create
`.env.local.json` in the project root:

```json
{
  "SUPABASE_URL": "https://your-project.supabase.co",
  "SUPABASE_ANON_KEY": "your-anon-or-publishable-key"
}
```

This local file is Git-ignored. Select a device in VS Code, choose
**CarRent (local Supabase)** in Run and Debug, and press **F5**. After changing
the file, fully restart the app; hot reload does not update these values.
Alternatively, run:

```powershell
flutter run --dart-define-from-file=.env.local.json
```

The URL must use HTTPS, except for a local Supabase endpoint on localhost.
Missing or invalid values stop startup with a configuration message. Flutter
embeds these values in the application: the anonymous/publishable key is public
and must be protected by Supabase RLS. Never use a service-role or secret key
in the app, and never commit credentials or secret-bearing `.env` files.
Key validation checks its format and role, not whether the project accepts it.
Gemini credentials must remain server-side. Configure the `GEMINI_API_KEY`
secret for the `ai-document-extract` Supabase Edge Function with the Supabase
Dashboard or `supabase secrets set GEMINI_API_KEY`. Never pass the Gemini key
through `--dart-define` or Flutter configuration.

## Customer ID OCR

The customer scan screen requires explicit PDPA consent before opening the
camera or gallery. Selecting an image starts scanning; review and confirm the
editable results before saving. Low-confidence results and service errors use
manual entry. The selected image is previewed until consent is withdrawn, a
customer is saved, or the screen is closed. Android's system picker does not
require additional app camera or storage permissions; iOS usage messages are
configured for the camera and photo library.

Deploy the `ai-document-extract` Supabase Edge Function and configure
`GEMINI_API_KEY` as a server-side Supabase function secret (for example,
through the Supabase dashboard). Never add it to Flutter configuration or
source control. The caller must be an authenticated active Owner; scans are
subject to a daily limit. Live OCR requires the deployed function, its database
migration, a valid server-side key, and network access. The picker opens the
system camera on Android and iOS; desktop camera capture is not configured.
Unreadable responses fall back to manual entry. Function logs report only
response-validation categories, provider HTTP status, and request timings or
timeout categories, not document contents. Missing required licence details
must be entered before saving.

`AppStartup` initializes Supabase once and exposes startup state with Provider.
It exposes loading while initialization is pending, the client on success, and
a user-facing error on failure. New application-level state should follow the
same loading/success/error convention and propagate repository failures.
The session repository owns session access, while typed feature repositories
own Supabase queries. Do not query the database directly from widgets. Customer
document images are compressed in memory, sent only after Owner action and
consent, and are not stored by CarRent.
