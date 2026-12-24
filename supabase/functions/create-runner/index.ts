import { withSupabase } from "@supabase/server";
import { mapCreateUserFailure } from "./auth_error.ts";
import { isActiveOwner } from "./authorization.ts";
import { isValidRunnerEmail, isValidRunnerPhone } from "./input_validation.ts";

function safePostgrestCode(code: string | undefined): string {
  return code && /^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$/.test(code)
    ? code
    : "unavailable";
}

export default {
  fetch: withSupabase({ auth: "user" }, async (req, ctx) => {
    if (req.method !== "POST") {
      return Response.json(
        { error: "Method not allowed." },
        { status: 405 },
      );
    }

    const callerId = ctx.userClaims?.id;

    if (!callerId) {
      return Response.json(
        { error: "Authentication required." },
        { status: 401 },
      );
    }

    let body: unknown;

    try {
      body = await req.json();
    } catch {
      return Response.json(
        { error: "Invalid request body." },
        { status: 400 },
      );
    }

    if (body === null || typeof body !== "object" || Array.isArray(body)) {
      return Response.json(
        { error: "Invalid request body." },
        { status: 400 },
      );
    }

    const input = body as {
      full_name?: string;
      email?: string;
      password?: string;
      phone?: string;
    };

    const fullName = typeof input.full_name === "string"
      ? input.full_name.trim()
      : undefined;
    const email = typeof input.email === "string"
      ? input.email.trim().toLowerCase()
      : undefined;
    const password = input.password;
    const phoneValue = input.phone;
    const phone = typeof input.phone === "string"
      ? input.phone.trim()
      : undefined;

    if (
      !fullName ||
      fullName.length > 200 ||
      !email ||
      !isValidRunnerEmail(email) ||
      !password ||
      typeof password !== "string" ||
      password.length < 8 ||
      (phoneValue !== undefined && phoneValue !== null &&
        typeof phoneValue !== "string") ||
      (phone !== undefined && phone.length > 0 && !isValidRunnerPhone(phone))
    ) {
      return Response.json(
        {
          error:
            "Provide a valid name, email, and password of at least 8 characters.",
        },
        { status: 400 },
      );
    }

    // Verify the caller's own profile using their authenticated session.
    const { data: caller, error: callerError } = await ctx.supabase
      .from("users")
      .select("role, is_active")
      .eq("id", callerId)
      .maybeSingle();

    if (callerError) {
      console.error("Caller profile lookup failed:", {
        code: safePostgrestCode(callerError.code),
      });
    }

    if (callerError || !isActiveOwner(caller)) {
      return Response.json(
        { error: "Only active Owners can create Runner accounts." },
        { status: 403 },
      );
    }

    // Create the Auth account using the server-side admin client.
    let authData: { user: { id: string } | null };
    let authError: { code?: string; status?: number } | null;
    try {
      const result = await ctx.supabaseAdmin.auth.admin.createUser({
        email,
        password,
        email_confirm: true,
      });
      authData = result.data;
      authError = result.error;
    } catch {
      console.error("Auth account creation failed unexpectedly.");
      return Response.json(
        {
          error:
            "Unable to create the account right now. Please try again later.",
        },
        { status: 502 },
      );
    }

    if (authError || !authData.user) {
      const code = authError?.code;
      const status = authError?.status;
      console.error("Auth account creation failed:", {
        code: code && /^[a-z][a-z0-9_]{0,63}$/.test(code)
          ? code
          : "unavailable",
        status: typeof status === "number" &&
            Number.isInteger(status) && status >= 100 && status <= 599
          ? status
          : "unavailable",
      });
      const failure = mapCreateUserFailure(authError);
      return Response.json(
        { error: failure.message },
        { status: failure.status },
      );
    }

    // Create the matching application profile.
    const profile = {
      id: authData.user.id,
      full_name: fullName,
      email,
      role: "runner",
      is_active: true,
      ...(phone ? { phone } : {}),
    };

    let profileInsertFailed = false;
    try {
      const { error: profileError } = await ctx.supabaseAdmin
        .from("users")
        .insert(profile);
      if (profileError) {
        profileInsertFailed = true;
        console.error("Runner profile insertion failed:", {
          code: safePostgrestCode(profileError.code),
        });
      }
    } catch {
      profileInsertFailed = true;
      console.error("Runner profile insertion failed:", {
        code: "unavailable",
      });
    }

    if (profileInsertFailed) {
      // Roll back the Auth account if profile creation fails.
      let cleanupSucceeded = false;
      try {
        const { error: cleanupError } = await ctx.supabaseAdmin.auth.admin
          .deleteUser(authData.user.id);
        cleanupSucceeded = !cleanupError;
      } catch {
        cleanupSucceeded = false;
      }

      if (!cleanupSucceeded) {
        console.error(
          "Failed to delete Auth account after profile creation failure.",
        );
      }

      return Response.json(
        {
          ...(!cleanupSucceeded ? { code: "runner_cleanup_failed" } : {}),
          error: cleanupSucceeded
            ? "Unable to complete account creation. The incomplete account was removed."
            : "Unable to complete account creation. Automatic cleanup failed; contact an administrator before retrying.",
        },
        { status: 500 },
      );
    }

    return Response.json(
      {
        message: "Runner account created successfully.",
        user: {
          id: authData.user.id,
          full_name: fullName,
          email,
          role: "runner",
        },
      },
      { status: 201 },
    );
  }),
};
