// Copies the revision content from the GCSE2MED website repo into Supabase,
// so the app and the website use the same flashcards (same card ids, so
// progress syncs) and the same question banks.
//
//   node scripts/import-content.mjs ../gcse2med-web --sql
//       writes apps/api/seed/*.sql (commit these; run them in the SQL editor)
//
//   SUPABASE_URL=https://xyz.supabase.co SUPABASE_SERVICE_ROLE_KEY=... \
//   node scripts/import-content.mjs ../gcse2med-web --upload
//       writes the rows straight into Supabase
//
// Re-run whenever the website's flashcards or assessments change. The app
// notices the change (content_version()) and downloads the new content.
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import crypto from "node:crypto";
import { contentRows, upload, writeSeed } from "./lib/content-rows.mjs";

const args = process.argv.slice(2);
const site = path.resolve(args.find((a) => !a.startsWith("--")) ?? "../gcse2med-web");
const mode = args.includes("--upload") ? "upload" : "sql";
if (!fs.existsSync(site)) {
  console.error(`Can't find the website repo at ${site}. Pass its path: node scripts/import-content.mjs ../gcse2med-web`);
  process.exit(1);
}
console.log(`Reading content from ${site}`);

const lastScript = (file) => [...fs.readFileSync(path.join(site, file), "utf8").matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].at(-1)[1];

// ---------- Flashcards ----------
const topicIndex = {};
const cardsBySubject = {};
for (const subject of ["biology", "chemistry", "physics"]) {
  const js = lastScript(`public/resources/flashcards/${subject}.html`);
  const ctx = {};
  vm.createContext(ctx);
  vm.runInContext(js.slice(js.indexOf("const ALL="), js.indexOf("const TYPE_LABEL")) + "\n;globalThis.__R={TOPICS_BY_BOARD,CARDS};", ctx);
  const { TOPICS_BY_BOARD, CARDS } = ctx.__R;
  topicIndex[subject] = Object.fromEntries(
    Object.entries(TOPICS_BY_BOARD).map(([board, list]) => [board, list.map((t) => ({ key: t.key, title: t.title, section: t.section, spec: t.spec }))]),
  );
  const cards = CARDS.filter((c) => !c.user).map((c) => {
    const base = { id: c.id, b: c.board ?? "aqa", t: c.topic, k: c.type, ti: c.tiers.join(""), co: c.courses.map((x) => (x === "combined" ? "c" : "t")).join("") };
    if (c.hy) base.hy = 1;
    if (c.type === "flip") return { ...base, f: c.front, a: c.back };
    if (c.type === "gap") return { ...base, x: c.text, ans: c.answers };
    if (c.type === "mcq") return { ...base, q: c.question, o: c.options, r: c.correct, w: c.why || "" };
    if (c.type === "match") return { ...base, p: c.prompt, pr: c.pairs };
    return base;
  });
  cardsBySubject[subject] = cards;
  console.log(`  flashcards ${subject}: ${cards.length}`);
}

// ---------- Questions ----------
const SUB = { 0: "₀", 1: "₁", 2: "₂", 3: "₃", 4: "₄", 5: "₅", 6: "₆", 7: "₇", 8: "₈", 9: "₉", "+": "₊", "-": "₋", "−": "₋" };
const SUP = { 0: "⁰", 1: "¹", 2: "²", 3: "³", 4: "⁴", 5: "⁵", 6: "⁶", 7: "⁷", 8: "⁸", 9: "⁹", "+": "⁺", "-": "⁻", "−": "⁻", n: "ⁿ" };
const ENT = { "&lt;": "<", "&gt;": ">", "&amp;": "&", "&frasl;": "⁄", "&nbsp;": " ", "&quot;": '"', "&#39;": "'", "&minus;": "−", "&times;": "×", "&divide;": "÷" };
function clean(s) {
  if (s == null) return s;
  let t = String(s)
    .replace(/<sub>([^<]*)<\/sub>/g, (_, x) => [...x].map((ch) => SUB[ch] ?? ch).join(""))
    .replace(/<sup>([^<]*)<\/sup>/g, (_, x) => [...x].every((ch) => SUP[ch]) ? [...x].map((ch) => SUP[ch]).join("") : `^${x}`)
    .replace(/<br\s*\/?>/g, "\n")
    .replace(/<\/?(i|b|em|strong|span)[^>]*>/g, "");
  for (const [k, v] of Object.entries(ENT)) t = t.split(k).join(v);
  return t.trim();
}
const hasUnrenderable = (s) => /<(svg|table|img)\b/i.test(String(s ?? ""));

const allQuestions = {};
for (const subject of ["maths", "biology", "chemistry", "physics"]) {
  const js = lastScript(`public/assessments/${subject}.html`);
  const ctx = {};
  vm.createContext(ctx);
  vm.runInContext(js.slice(0, js.indexOf("const CFG")) + ";globalThis.R={QUESTIONS,TOPIC_ORDER};", ctx);
  const { QUESTIONS, TOPIC_ORDER } = ctx.R;
  let skipped = 0;
  const qs = [];
  for (const q of QUESTIONS) {
    // Diagrams are SVG (the app draws them); HTML tables are not supported.
    if (hasUnrenderable(q.question) || (q.options ?? []).some(hasUnrenderable) || (q.diagram && !/^\s*<svg\b/i.test(q.diagram))) { skipped++; continue; }
    const kind = q.type === "numeric" ? "numeric" : q.type === "multiselect" ? "multi" : "mcq";
    const answer = q.answer ?? q.correctIndex;
    if (answer === undefined) { skipped++; continue; }
    const id = `${subject}-${crypto.createHash("sha1").update(q.question).digest("hex").slice(0, 10)}`;
    qs.push({
      id,
      topic: q.topic,
      level: q.level,
      tier: q.tier ?? "Foundation",
      skill: q.skill ?? q.type,
      kind,
      question: clean(q.question),
      ...(q.options ? { options: q.options.map(clean) } : {}),
      answer,
      ...(kind === "numeric" ? { tolerance: q.tolerance ?? 0, unit: q.unit ?? "", prefix: q.prefix ?? "", ...(q.answerDisplay ? { answerDisplay: q.answerDisplay } : {}), ...(q.keyboard === "text" ? { fractions: true } : {}) } : {}),
      ...(q.diagram ? { diagram: q.diagram } : {}),
      explanation: clean(q.explanation ?? ""),
      ...(q.sep ? { sep: true } : {}),
    });
  }
  allQuestions[subject] = { topics: TOPIC_ORDER, questions: qs };
  console.log(`  questions ${subject}: ${qs.length} (left out ${skipped} with tables)`);
}

const rows = contentRows({ topicIndex, cards: cardsBySubject, questions: allQuestions });
if (mode === "upload") {
  const url = process.env.SUPABASE_URL;
  const serviceKey = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !serviceKey) {
    console.error("Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY to upload.");
    process.exit(1);
  }
  console.log("Uploading to Supabase");
  await upload(rows, { url, serviceKey });
} else {
  const dir = path.resolve(path.dirname(new URL(import.meta.url).pathname), "../apps/api/seed");
  console.log(`Writing ${dir}`);
  writeSeed(rows, dir);
}
