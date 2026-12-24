import { isActiveOwner } from "./authorization.ts";

function assertEquals(actual: boolean, expected: boolean): void {
  if (actual !== expected) {
    throw new Error(`Expected ${expected}, received ${actual}.`);
  }
}

Deno.test("allows an active owner to provision a runner", () => {
  assertEquals(isActiveOwner({ role: "owner", is_active: true }), true);
});

Deno.test("rejects a runner caller", () => {
  assertEquals(isActiveOwner({ role: "runner", is_active: true }), false);
});

Deno.test("rejects an inactive owner caller", () => {
  assertEquals(isActiveOwner({ role: "owner", is_active: false }), false);
});

Deno.test("rejects a caller without a profile", () => {
  assertEquals(isActiveOwner(null), false);
});
