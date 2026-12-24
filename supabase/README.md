# Supabase

This directory holds the local configuration for your Supabase project, along with the migrations, functions, and seed data you add over time. Commit it to version control, but leave out local CLI state such as `.temp/` and any file with secrets, like `functions/.env`.

Run `supabase --help` to see what the CLI can do, or read the [local development guide](https://supabase.com/docs/guides/local-development).

[Supabase](https://supabase.com) is an open source Postgres development platform.

## Initial Owner account

Public self-registration is not part of CarRent. Create the first Owner account
manually in the Supabase Dashboard:

1. Create the account under **Authentication → Users** and confirm its email.
2. Copy the Auth user's UUID and insert a matching row in `public.users` with
   that UUID, the user's full name and email, `role = 'owner'`, and
   `is_active = true`.
3. Sign in through the Flutter app. The app loads the role and active status
   from `public.users` before showing protected screens.

After the first Owner is set up, active Owners can provision Runner accounts
through the app. The Edge Function assigns the `runner` role on the server.
Never put a Supabase service-role or secret key in Flutter, app assets, or this
repository; the function uses the server-provided admin client.
