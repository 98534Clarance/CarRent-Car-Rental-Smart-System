import { withSupabase } from "@supabase/server";
import { isValidImageRequest, readBoundedBody } from "./validation.ts";

const prompt =
  `Extract customer identification details from this Malaysian Driving License or NRIC/Passport. Return only JSON with full_name, ic_or_passport, license_number, license_expiry (YYYY-MM-DD or empty), address, and confidence_score (0.0 to 1.0).`;
const maxBodyBytes = 8 * 1024 * 1024 + 128;
const handlerTimeoutMs = 16_000;

export default {
  fetch: withSupabase({ auth: "user" }, async (req, ctx) => {
    if (req.method !== "POST") {
      return Response.json({ error: "Method not allowed." }, { status: 405 });
    }
    if (!ctx.userClaims?.id) {
      return Response.json({ error: "Authentication required." }, {
        status: 401,
      });
    }
    if (
      !req.headers.get("content-type")?.toLowerCase().startsWith(
        "application/json",
      )
    ) {
      return Response.json({ error: "Invalid request body." }, { status: 400 });
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), handlerTimeoutMs);
    try {
      const body = await readBoundedBody(req, maxBodyBytes, controller.signal);
      if (!isValidImageRequest(body)) {
        return Response.json({ error: "Invalid image payload." }, {
          status: 400,
        });
      }
      const key = Deno.env.get("GEMINI_API_KEY");
      if (!key) {
        return Response.json({ error: "OCR service unavailable." }, {
          status: 503,
        });
      }

      const result = await fetch(
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": key,
          },
          body: JSON.stringify({
            contents: [{
              parts: [{ text: prompt }, {
                inline_data: {
                  mime_type: "image/jpeg",
                  data: body.image_base64,
                },
              }],
            }],
            generationConfig: {
              responseMimeType: "application/json",
              //temperature: 0.1,
            },
          }),
          signal: controller.signal,
        },
      );
      if (!result.ok) {
        console.error("Gemini request failed. HTTP status:", result.status);
        return Response.json({ error: "OCR service unavailable." }, {
          status: 502,
        });
      }
      const response = await result.json();
      const text = response?.candidates?.[0]?.content?.parts?.[0]?.text;
      if (typeof text !== "string" || text.length > 10_000) {
        throw new Error("Invalid response");
      }
      const data: unknown = JSON.parse(text);
      if (!data || typeof data !== "object" || Array.isArray(data)) {
        throw new Error("Invalid response");
      }
      const fields = data as Record<string, unknown>;
      const stringField = (name: string) =>
        typeof fields[name] === "string" ? fields[name].slice(0, 1000) : "";
      const confidence = fields.confidence_score;
      return Response.json({
        full_name: stringField("full_name"),
        ic_or_passport: stringField("ic_or_passport"),
        license_number: stringField("license_number"),
        license_expiry: stringField("license_expiry"),
        address: stringField("address"),
        confidence_score:
          typeof confidence === "number" && Number.isFinite(confidence) &&
            confidence >= 0 && confidence <= 1
            ? confidence
            : 0,
      });
    } catch (error) {
      if (error instanceof SyntaxError || error instanceof RangeError) {
        return Response.json({ error: "Invalid request body." }, {
          status: 400,
        });
      }
      return Response.json({ error: "OCR service unavailable." }, {
        status: 502,
      });
    } finally {
      clearTimeout(timer);
    }
  }),
};
