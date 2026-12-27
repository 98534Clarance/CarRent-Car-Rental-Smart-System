import { withSupabase } from "@supabase/server";
import { handleDocumentScan } from "./handler.ts";

export default {
  fetch: withSupabase({ auth: "user" }, async (req, ctx) => {
    const userId = ctx.userClaims?.id ?? null;
    return await handleDocumentScan(req, userId, {
      lookupProfile: async (callerId) => {
        const { data, error } = await ctx.supabase
          .from("users")
          .select("role, is_active")
          .eq("id", callerId)
          .maybeSingle();
        if (error) throw error;
        return data;
      },
      consumeScan: async (callerId) => {
        const { data, error } = await ctx.supabaseAdmin.rpc(
          "consume_document_scan",
          { p_owner_id: callerId },
        );
        if (error) throw error;
        return data === true;
      },
      geminiKey: Deno.env.get("GEMINI_API_KEY"),
      fetchGemini: async (imageBase64, apiKey) => {
        const endpoint =
          "https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent";
        const response = await fetch(endpoint, {
          method: "POST",
          signal: AbortSignal.timeout(20_000),
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": apiKey,
          },
          body: JSON.stringify({
            contents: [{
              parts: [
                {
                  text:
                    "Read the Malaysian IC, passport, or driving licence image. Return JSON only with full_name, ic_or_passport, license_number, license_expiry (YYYY-MM-DD or empty), address, and confidence_score (0 to 1). Use empty strings for fields that are not visible. Do not infer missing data.",
                },
                { inline_data: { mime_type: "image/jpeg", data: imageBase64 } },
              ],
            }],
            generationConfig: {
              responseMimeType: "application/json",
              temperature: 0.1,
            },
          }),
        });
        if (!response.ok) {
          console.error("Gemini request failed.", { status: response.status });
          throw new Error("Gemini request failed.");
        }
        return await response.json();
      },
    });
  }),
};
