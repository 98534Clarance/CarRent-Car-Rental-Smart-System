import {
  parseCustomerExtraction,
  parseGeminiPayload,
  readImageRequest,
} from "./validation.ts";

Deno.test("requires confirmed consent and a valid JPEG image", () => {
  const accepted = {
    consent_confirmed: true,
    mime_type: "image/jpeg",
    image_base64: "/9j/",
  };
  if (readImageRequest(accepted) !== "/9j/") {
    throw new Error("Expected a valid JPEG request to be accepted.");
  }
  if (readImageRequest({ ...accepted, consent_confirmed: false }) !== null) {
    throw new Error("Expected unconfirmed consent to be rejected.");
  }
  if (
    readImageRequest({ ...accepted, image_base64: "bm90LWpwZWc=" }) !== null
  ) {
    throw new Error("Expected non-JPEG bytes to be rejected.");
  }
});

Deno.test("rejects oversized and malformed image requests", () => {
  if (
    readImageRequest({
      consent_confirmed: true,
      mime_type: "image/jpeg",
      image_base64: "a".repeat(4_200_004),
    }) !== null
  ) {
    throw new Error("Expected oversized image to be rejected.");
  }
  if (
    readImageRequest({
      consent_confirmed: true,
      mime_type: "image/jpeg",
      image_base64: "invalid",
    }) !== null
  ) {
    throw new Error("Expected malformed base64 to be rejected.");
  }
});

Deno.test("validates extracted customer fields and confidence", () => {
  const result = parseCustomerExtraction({
    full_name: "Test Customer",
    ic_or_passport: "900101-13-1234",
    license_number: "900101-13-1234",
    license_expiry: "2030-01-01",
    address: "Test address",
    confidence_score: 0.9,
    unexpected: "not returned",
  });
  if (!result || result.confidence_score !== 0.9) {
    throw new Error("Expected a valid extraction to be accepted.");
  }
  if (
    parseCustomerExtraction({
      ...result,
      confidence_score: 3,
    }) !== null
  ) {
    throw new Error("Expected an invalid confidence score to be rejected.");
  }
});

Deno.test("extracts only validated JSON from a Gemini response", () => {
  const result = parseGeminiPayload({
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
  });
  if (!result || result.full_name !== "Test Customer") {
    throw new Error("Expected the Gemini response to be parsed.");
  }
  if (parseGeminiPayload({ candidates: [] }) !== null) {
    throw new Error("Expected missing Gemini output to be rejected.");
  }
});

Deno.test("accepts final JSON after a thought and across text parts", () => {
  const json = JSON.stringify({
    full_name: "Test Customer",
    ic_or_passport: "TEST-ID",
    license_number: "",
    license_expiry: "",
    address: "",
    confidence_score: 0.9,
  });
  const result = parseGeminiPayload({
    candidates: [{
      content: {
        parts: [
          { thought: true, text: "not the answer" },
          { text: json.slice(0, 20) },
          { text: json.slice(20) },
        ],
      },
    }],
  });
  if (!result || result.full_name !== "Test Customer") {
    throw new Error("Expected the final response parts to be parsed.");
  }
});

Deno.test("normalizes omitted optional fields but rejects invalid types", () => {
  const minimal = {
    full_name: "Test Customer",
    ic_or_passport: "TEST-ID",
    confidence_score: 0.9,
  };
  const result = parseCustomerExtraction({ ...minimal, address: null });
  if (!result || result.license_number !== "" || result.address !== "") {
    throw new Error("Expected missing optional fields to be empty strings.");
  }
  if (
    parseCustomerExtraction({ ...minimal, license_number: 123 }) !== null ||
    parseCustomerExtraction({ ...minimal, full_name: null }) !== null ||
    parseCustomerExtraction({ ...minimal, confidence_score: null }) !== null
  ) {
    throw new Error("Expected invalid extraction fields to be rejected.");
  }
});
