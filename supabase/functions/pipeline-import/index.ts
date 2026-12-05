// Import stories that were already extracted ON THE OWNER'S MAC (the Eenadu
// legacy-font converter reads the PDF's own text). No PDF, OCR or model call
// for the text. Sarvam OCR is used only as a backup for graphic headlines
// (a headline printed as a picture): the Mac sends a JPEG crop and this
// function reads it with the same OCR helper the page pipeline uses.
//
// Gated by its own IMPORT_SECRET (header x-import-secret), separate from CRON_SECRET. Writes the same
// newspapers/articles rows pipeline-page does, so the Paper tab shows them
// with no app change.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";
import { estimateDurationSeconds, normalizeToPdf, ocrPageToHtml } from "../_shared/edition.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-import-secret",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

const MAX_GRAPHICS = 12; // Sarvam OCR calls per request

interface InStory {
  title?: string;
  content: string;
  section?: string;
  page: number;
  graphicJpegB64?: string; // JPEG of the picture headline, when `title` is empty
}

function b64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

/** First readable line of Sarvam's HTML, tags stripped. */
function headlineFromHtml(html: string): string {
  const text = html.replace(/<[^>]+>/g, "\n").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&");
  const line = text.split("\n").map((l) => l.trim()).filter((l) => l.length > 2)[0] ?? "";
  return line.slice(0, 200);
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const secret = Deno.env.get("IMPORT_SECRET") ?? "";
  if (!secret || req.headers.get("x-import-secret") !== secret) return json({ error: "forbidden" }, 403);

  const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
  const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const SARVAM = Deno.env.get("SARVAM_API_KEY") ?? "";
  const supabase = createClient(SUPABASE_URL, SERVICE_KEY);

  const body = await req.json().catch(() => null) as
    { title?: string; publicationDate?: string; replace?: boolean; stories?: InStory[] } | null;
  const title = (body?.title ?? "").trim();
  const pubDate = body?.publicationDate ?? "";
  const stories = body?.stories ?? [];
  if (!title || !/^\d{4}-\d{2}-\d{2}$/.test(pubDate) || !stories.length) {
    return json({ error: "bad_request", message: "title, publicationDate (yyyy-mm-dd) and stories are required" }, 400);
  }

  try {
    // Same title+date reuses the newspaper row; `replace` (first chunk) clears
    // its articles so a re-import never doubles them.
    let newspaperId: string;
    const { data: existing } = await supabase.from("newspapers").select("id")
      .eq("title", title).eq("publication_date", pubDate).limit(1).maybeSingle();
    if (existing?.id) {
      newspaperId = existing.id as string;
      if (body?.replace) await supabase.from("articles").delete().eq("newspaper_id", newspaperId);
    } else {
      const { data: created, error } = await supabase.from("newspapers")
        .insert({ title, publication_date: pubDate, language: "te" }).select("id").single();
      if (error || !created) throw new Error(`newspaper insert: ${error?.message}`);
      newspaperId = created.id as string;
    }

    // Backup OCR for picture headlines, in parallel, bounded.
    const flags = new Map<number, string>();
    const titles = stories.map((s) => (s.title ?? "").trim());
    const todo = stories.map((s, i) => ({ s, i })).filter((x) => !titles[x.i] && x.s.graphicJpegB64)
      .slice(0, MAX_GRAPHICS);
    let ocred = 0;
    await Promise.all(todo.map(async ({ s, i }) => {
      if (!SARVAM) { flags.set(i, "graphic_headline_no_ocr_key"); return; }
      try {
        const pdf = await normalizeToPdf(b64ToBytes(s.graphicJpegB64!));
        const h = headlineFromHtml(await ocrPageToHtml(pdf, SARVAM));
        if (h) { titles[i] = h; ocred++; } else flags.set(i, "graphic_headline_ocr_empty");
      } catch (e) {
        flags.set(i, `graphic_headline_ocr_failed: ${(e as Error).message.slice(0, 80)}`);
      }
    }));

    const rows = stories.flatMap((s, i) => {
      const content = (s.content ?? "").trim();
      if (!content) return [];
      let t = titles[i];
      if (!t) { // last resort: the story's first words
        t = content.split(/\s+/).slice(0, 8).join(" ");
        if (!flags.has(i)) flags.set(i, "headline_from_body");
      }
      const flag = flags.get(i);
      return [{
        newspaper_id: newspaperId,
        title: t,
        content_preview: content.replace(/\n/g, " ").slice(0, 200),
        full_content: content,
        section: s.section || "News",
        page_number: s.page,
        processing_status: "ready",
        quality_score: flag ? 0.8 : 0.9,
        position_json: {
          article_index: i + 1,
          page: s.page,
          review_flags: flag ? [flag] : undefined,
          estimated_duration_seconds: estimateDurationSeconds(content),
          extraction_engine: "converter-v1",
        },
      }];
    });
    if (rows.length) {
      const { error } = await supabase.from("articles").insert(rows);
      if (error) throw new Error(`articles insert: ${error.message}`);
    }
    return json({ ok: true, newspaperId, inserted: rows.length, sarvamHeadlines: ocred, flagged: flags.size });
  } catch (e) {
    console.error("[pipeline-import]", e);
    return json({ error: "import_failed", message: (e as Error).message }, 500);
  }
});
