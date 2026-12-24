import { mapCreateUserFailure } from "./auth_error.ts";

Deno.test("maps duplicate email errors to conflict", () => {
  const failure = mapCreateUserFailure({
    code: "user_already_exists",
    status: 422,
  });
  if (failure.status !== 409) throw new Error("Expected HTTP 409.");
  if (!failure.message.includes("already exists")) {
    throw new Error("Expected a duplicate-account message.");
  }
});

Deno.test("maps Auth validation errors to bad request", () => {
  const failure = mapCreateUserFailure({ code: "weak_password", status: 400 });
  if (failure.status !== 400) throw new Error("Expected HTTP 400.");
});

Deno.test("maps rate limiting to too many requests", () => {
  const failure = mapCreateUserFailure({ status: 429 });
  if (failure.status !== 429) throw new Error("Expected HTTP 429.");
});

Deno.test("does not report Auth server failures as conflicts or leak details", () => {
  const failure = mapCreateUserFailure({
    code: "private_provider_detail",
    status: 500,
  });
  if (failure.status !== 502) throw new Error("Expected HTTP 502.");
  if (failure.message.includes("private_provider_detail")) {
    throw new Error("Auth details leaked in public response.");
  }
});
