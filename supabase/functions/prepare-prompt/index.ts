import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return Response.json({ error: "Method not allowed" }, { status: 405, headers: cors });
  try {
    const apiKey = Deno.env.get("GEMINI_API_KEY");
    if (!apiKey) return Response.json({ error: "AI_SETUP_REQUIRED" }, { status: 503, headers: cors });

    const body = await req.json();
    const source = String(body?.text ?? "").trim();
    const kind = body?.kind === "dare" ? "dare" : "truth";
    const code = String(body?.code ?? "").trim().toUpperCase();
    const token = String(body?.token ?? "").trim();
    if (!source || source.length > 500) return Response.json({ error: "Write a prompt between 1 and 500 characters." }, { status: 400, headers: cors });
    if (!code || !token) return Response.json({ error: "Room authentication is required." }, { status: 401, headers: cors });

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
    if (!supabaseUrl || !anonKey) throw new Error("Server configuration is incomplete.");
    const roomResponse = await fetch(supabaseUrl + "/rest/v1/rpc/tod_get_room", {
      method: "POST",
      headers: { "Content-Type": "application/json", "apikey": anonKey, "Authorization": "Bearer " + anonKey },
      body: JSON.stringify({ p_code: code, p_token: token })
    });
    const room = await roomResponse.json();
    if (!roomResponse.ok || room?.role !== "host") return Response.json({ error: "Only the host can prepare private prompts." }, { status: 403, headers: cors });

    const instruction = `You are the bilingual editorial writer for Todduo, a polished two-player Truth or Dare game.
Rewrite the user's draft into one clear, natural, engaging prompt suitable for a couple or friends.
The input may be Bangla, English, mixed language, rushed, misspelled, or grammatically incorrect.
Preserve the exact intent and level of intimacy; do not add new actions, demands, sexual content, risk, humiliation, pressure, or assumptions. Keep dares safe, consensual, doable in under 10 minutes, and easy to decline. If the request is unsafe or coercive, return a gentle safe alternative preserving the playful spirit.
Return BOTH languages: English and natural standard conversational Bangla (not literal translation, not stiff/formal, no spelling errors).
English must be concise and idiomatic. Bangla must be fluent, grammatically correct, and sound like a real native speaker.
Do not mention that it is custom, rewritten, translated, or AI-generated. No labels, numbering, quotes, or explanations.
Prompt type: ${kind.toUpperCase()}.
Return JSON only with keys "en" and "bn".`;

    const response = await fetch("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=" + encodeURIComponent(apiKey), {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        systemInstruction: { parts: [{ text: instruction }] },
        contents: [{ role: "user", parts: [{ text: source }] }],
        generationConfig: { temperature: 0.65, responseMimeType: "application/json", responseSchema: {
          type: "OBJECT",
          properties: { en: { type: "STRING" }, bn: { type: "STRING" } },
          required: ["en", "bn"]
        } }
      })
    });
    const payload = await response.json();
    if (!response.ok) throw new Error(payload?.error?.message || "AI request failed");
    const raw = payload?.candidates?.[0]?.content?.parts?.[0]?.text;
    if (!raw) throw new Error("AI returned an empty response");
    const result = JSON.parse(raw);
    const en = String(result.en || "").trim();
    const bn = String(result.bn || "").trim();
    if (!en || !bn || en.length > 500 || bn.length > 500) throw new Error("AI returned an invalid bilingual prompt");
    return Response.json({ en, bn }, { headers: { ...cors, "Cache-Control": "no-store" } });
  } catch (error) {
    return Response.json({ error: error instanceof Error ? error.message : "Could not prepare this prompt." }, { status: 500, headers: cors });
  }
});