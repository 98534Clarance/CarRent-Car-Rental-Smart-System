export interface CustomerExtraction {
  full_name: string;
  ic_or_passport: string;
  license_number: string;
  license_expiry: string;
  address: string;
  confidence_score: number;
}

export function readImageRequest(body: unknown): string | null {
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    return null;
  }
  const input = body as Record<string, unknown>;
  if (
    input.consent_confirmed !== true ||
    input.mime_type !== "image/jpeg" ||
    typeof input.image_base64 !== "string" ||
    input.image_base64.length === 0 ||
    input.image_base64.length > 4_200_000 ||
    input.image_base64.length % 4 !== 0 ||
    !/^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$/
      .test(input.image_base64)
  ) {
    return null;
  }

  try {
    const bytes = Uint8Array.from(
      atob(input.image_base64),
      (char) => char.charCodeAt(0),
    );
    if (bytes.length < 3 || bytes[0] !== 0xff || bytes[1] !== 0xd8) {
      return null;
    }
  } catch {
    return null;
  }
  return input.image_base64;
}

export function parseCustomerExtraction(
  value: unknown,
): CustomerExtraction | null {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    return null;
  }
  const input = value as Record<string, unknown>;
  const stringField = (key: string) =>
    typeof input[key] === "string" && (input[key] as string).length <= 500
      ? input[key] as string
      : null;
  const optionalStringField = (key: string) =>
    input[key] == null ? "" : stringField(key);
  const fullName = stringField("full_name");
  const icOrPassport = stringField("ic_or_passport");
  const licenseNumber = optionalStringField("license_number");
  const licenseExpiry = optionalStringField("license_expiry");
  const address = optionalStringField("address");
  const confidence = input.confidence_score;
  if (
    fullName === null || icOrPassport === null || licenseNumber === null ||
    licenseExpiry === null || address === null ||
    typeof confidence !== "number" ||
    !Number.isFinite(confidence) || confidence < 0 || confidence > 1
  ) {
    return null;
  }
  return {
    full_name: fullName.trim(),
    ic_or_passport: icOrPassport.trim(),
    license_number: licenseNumber.trim(),
    license_expiry: licenseExpiry.trim(),
    address: address.trim(),
    confidence_score: confidence,
  };
}

export function parseGeminiPayload(
  payload: unknown,
): CustomerExtraction | null {
  if (
    payload === null || typeof payload !== "object" || Array.isArray(payload)
  ) {
    console.warn("OCR response rejected: invalid response structure.");
    return null;
  }
  const candidates = (payload as Record<string, unknown>).candidates;
  if (!Array.isArray(candidates) || candidates.length === 0) {
    console.warn("OCR response rejected: no candidate.");
    return null;
  }
  const candidate = candidates[0];
  if (candidate === null || typeof candidate !== "object") {
    console.warn("OCR response rejected: invalid candidate.");
    return null;
  }
  const content = (candidate as Record<string, unknown>).content;
  if (content === null || typeof content !== "object") {
    console.warn("OCR response rejected: no candidate content.");
    return null;
  }
  const parts = (content as Record<string, unknown>).parts;
  if (!Array.isArray(parts) || parts.length === 0) {
    console.warn("OCR response rejected: no content parts.");
    return null;
  }
  const text = parts
    .filter((part): part is { text: string; thought?: boolean } =>
      part !== null && typeof part === "object" &&
      part.thought !== true && typeof part.text === "string"
    )
    .map((part) => part.text)
    .join("");
  if (!text) {
    console.warn("OCR response rejected: no final text.");
    return null;
  }
  try {
    const extraction = parseCustomerExtraction(JSON.parse(text));
    if (!extraction) {
      console.warn("OCR response rejected: invalid fields or confidence.");
    }
    return extraction;
  } catch {
    console.warn("OCR response rejected: invalid JSON.");
    return null;
  }
}
