import { isValidRunnerEmail, isValidRunnerPhone } from "./input_validation.ts";

function assertEquals(actual: boolean, expected: boolean): void {
  if (actual !== expected) {
    throw new Error(`Expected ${expected}, received ${actual}.`);
  }
}

Deno.test("accepts a normal email and plus-address", () => {
  assertEquals(isValidRunnerEmail("runner@example.com"), true);
  assertEquals(isValidRunnerEmail("runner+team@example.co.my"), true);
});

Deno.test("rejects malformed emails", () => {
  for (const email of ["@", "a@b", "a@@example.com", "a@-bad.com"]) {
    assertEquals(isValidRunnerEmail(email), false);
  }
});

Deno.test("accepts an optional Malaysian phone format", () => {
  assertEquals(isValidRunnerPhone("+60 12-345 6789"), true);
});

Deno.test("rejects phone input with invalid characters or digit counts", () => {
  assertEquals(isValidRunnerPhone("012ABC"), false);
  assertEquals(isValidRunnerPhone("123456"), false);
  assertEquals(isValidRunnerPhone("123456789012345678901"), false);
});
