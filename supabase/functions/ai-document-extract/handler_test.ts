import { handleDocumentScan } from "./handler.ts";

const imageRequest = {
  consent_confirmed: true,
  mime_type: "image/jpeg",
  image_base64: "/9j/",
};

function dependencies(
  overrides: Partial<Parameters<typeof handleDocumentScan>[2]> = {},
) {
  return {
    lookupProfile: async () => ({ role: "owner", is_active: true }),
    consumeScan: async () => true,
    geminiKey: "test-secret",
    fetchGemini: async () => ({
      candidates: [{
        content: {
          parts: [{
            text: JSON.stringify({
              full_name: "Test Customer",
              ic_or_passport: "900101-13-1234",
              license_number: "900101-13-1234",
              license_expiry: "2030-01-01",
              address: "",
              confidence_score: 0.9,
            }),
          }],
        },
      }],
    }),
    ...overrides,
  };
}

function request(body: unknown, method = "POST"): Request {
  return new Request("https://local.test/ai-document-extract", {
    method,
    body: method === "POST" ? JSON.stringify(body) : undefined,
  });
}

Deno.test("requires an authenticated caller", async () => {
  const response = await handleDocumentScan(
    request(imageRequest),
    null,
    dependencies(),
  );
  if (response.status !== 401) throw new Error("Expected 401.");
});

Deno.test("rejects missing, inactive, and Runner profiles", async () => {
  for (
    const profile of [null, { role: "owner", is_active: false }, {
      role: "runner",
      is_active: true,
    }]
  ) {
    const response = await handleDocumentScan(
      request(imageRequest),
      "caller-id",
      dependencies({ lookupProfile: async () => profile }),
    );
    if (response.status !== 403) throw new Error("Expected 403.");
  }
});

Deno.test("rejects unconsented input before lookup or Gemini call", async () => {
  let profileChecked = false;
  const response = await handleDocumentScan(
    request({ ...imageRequest, consent_confirmed: false }),
    "caller-id",
    dependencies({
      lookupProfile: async () => {
        profileChecked = true;
        return { role: "owner", is_active: true };
      },
    }),
  );
  if (response.status !== 400 || profileChecked) {
    throw new Error("Expected consent validation before profile lookup.");
  }
});

Deno.test("enforces the daily scan limit before calling Gemini", async () => {
  let geminiCalled = false;
  const response = await handleDocumentScan(
    request(imageRequest),
    "caller-id",
    dependencies({
      consumeScan: async () => false,
      fetchGemini: async () => {
        geminiCalled = true;
        return {};
      },
    }),
  );
  if (response.status !== 429 || geminiCalled) {
    throw new Error("Expected daily scan limit to block Gemini.");
  }
});

Deno.test("returns structured values for an active Owner", async () => {
  const response = await handleDocumentScan(
    request(imageRequest),
    "caller-id",
    dependencies(),
  );
  const body = await response.json();
  if (response.status !== 200 || body.full_name !== "Test Customer") {
    throw new Error("Expected valid customer extraction.");
  }
});

Deno.test("maps provider failures to a generic response", async () => {
  const response = await handleDocumentScan(
    request(imageRequest),
    "caller-id",
    dependencies({
      fetchGemini: async () => {
        throw new Error("provider error with customer data");
      },
    }),
  );
  const body = await response.json();
  if (
    response.status !== 502 || JSON.stringify(body).includes("customer data")
  ) {
    throw new Error("Expected a generic provider failure response.");
  }
});

Deno.test("reports provider timeouts without logging sensitive details", async () => {
  const warnings: unknown[][] = [];
  const previousWarn = console.warn;
  console.warn = (...args: unknown[]) => warnings.push(args);
  try {
    const response = await handleDocumentScan(
      request(imageRequest),
      "caller-id",
      dependencies({
        fetchGemini: async () => {
          throw new DOMException("private customer data", "TimeoutError");
        },
      }),
    );
    if (
      response.status !== 502 || warnings.length !== 1 ||
      warnings[0][0] !== "OCR diagnostics: provider timed out." ||
      typeof (warnings[0][1] as { provider_ms?: unknown }).provider_ms !==
        "number" ||
      JSON.stringify(warnings).includes("private customer data")
    ) {
      throw new Error("Expected a safe timeout diagnostic and a generic 502.");
    }
  } finally {
    console.warn = previousWarn;
  }
});

Deno.test("reports provider timing without logging extracted fields", async () => {
  const messages: unknown[][] = [];
  const previousInfo = console.info;
  console.info = (...args: unknown[]) => messages.push(args);
  try {
    const response = await handleDocumentScan(
      request(imageRequest),
      "caller-id",
      dependencies(),
    );
    if (
      response.status !== 200 || messages.length !== 2 ||
      messages[0][0] !== "OCR diagnostics: provider request started." ||
      messages[1][0] !== "OCR diagnostics: provider responded." ||
      typeof (messages[0][1] as { preparation_ms?: unknown }).preparation_ms !==
        "number" ||
      typeof (messages[1][1] as { provider_ms?: unknown }).provider_ms !==
        "number" ||
      JSON.stringify(messages).includes("Test Customer") ||
      JSON.stringify(messages).includes("test-secret")
    ) {
      throw new Error(
        "Expected safe timing diagnostics for a successful scan.",
      );
    }
  } finally {
    console.info = previousInfo;
  }
});
