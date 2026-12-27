import { isActiveOwner } from "../create-runner/authorization.ts";
import { parseGeminiPayload, readImageRequest } from "./validation.ts";

interface ScanDependencies {
  lookupProfile(userId: string): Promise<unknown>;
  consumeScan(userId: string): Promise<boolean>;
  geminiKey: string | undefined;
  fetchGemini(imageBase64: string, apiKey: string): Promise<unknown>;
}

export async function handleDocumentScan(
  req: Request,
  userId: string | null,
  deps: ScanDependencies,
): Promise<Response> {
  const requestStarted = performance.now();
  if (req.method !== "POST") {
    return Response.json({ error: "Method not allowed." }, { status: 405 });
  }
  if (!userId) {
    return Response.json({ error: "Authentication required." }, {
      status: 401,
    });
  }

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return Response.json({ error: "Invalid request body." }, { status: 400 });
  }
  const imageBase64 = readImageRequest(body);
  if (!imageBase64) {
    return Response.json({ error: "Choose a valid JPEG image." }, {
      status: 400,
    });
  }

  let profile: unknown;
  try {
    profile = await deps.lookupProfile(userId);
  } catch {
    profile = null;
  }
  if (!isActiveOwner(profile as { role: string; is_active: boolean } | null)) {
    return Response.json(
      { error: "Only active Owners can use document scanning." },
      { status: 403 },
    );
  }

  let scanAllowed = false;
  try {
    scanAllowed = await deps.consumeScan(userId);
  } catch {
    return Response.json(
      {
        error: "Document scanning is unavailable. Continue with manual entry.",
      },
      { status: 503 },
    );
  }
  if (!scanAllowed) {
    return Response.json(
      { error: "The daily scan limit has been reached." },
      { status: 429 },
    );
  }
  if (!deps.geminiKey) {
    return Response.json(
      {
        error:
          "Document scanning is not configured. Continue with manual entry.",
      },
      { status: 503 },
    );
  }

  const providerStarted = performance.now();
  console.info("OCR diagnostics: provider request started.", {
    preparation_ms: Math.round(providerStarted - requestStarted),
  });
  try {
    const payload = await deps.fetchGemini(imageBase64, deps.geminiKey);
    console.info("OCR diagnostics: provider responded.", {
      provider_ms: Math.round(performance.now() - providerStarted),
    });
    const extraction = parseGeminiPayload(payload);
    if (!extraction) {
      return Response.json(
        {
          error: "The document could not be read. Continue with manual entry.",
        },
        { status: 422 },
      );
    }
    return Response.json(extraction, { status: 200 });
  } catch (error) {
    const timedOut = error instanceof DOMException &&
      error.name === "TimeoutError";
    console.warn(
      timedOut
        ? "OCR diagnostics: provider timed out."
        : "OCR diagnostics: provider request failed.",
      { provider_ms: Math.round(performance.now() - providerStarted) },
    );
    return Response.json(
      { error: "The scan service is unavailable. Continue with manual entry." },
      { status: 502 },
    );
  }
}
