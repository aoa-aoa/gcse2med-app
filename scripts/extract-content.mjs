// Copies the revision content from the GCSE2MED website repo into the app,
// so both use the same flashcards (same card ids, so progress syncs) and the
// same question banks.
//
//   node scripts/extract-content.mjs ../gcse2med-web
//
// Re-run whenever the website's flashcards or assessments change.
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import crypto from "node:crypto";

const site = path.resolve(process.argv[2] ?? "../gcse2med-web");
const out = path.resolve("src/content");
fs.mkdirSync(out, { recursive: true });

const lastScript = (file) => [...fs.readFileSync(path.join(site, file), "utf8").matchAll(/<script\b[^>]*>([\s\S]*?)<\/script>/gi)].at(-1)[1];

// ---------- Flashcards ----------
const topicIndex = {};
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
  fs.writeFileSync(path.join(out, `flashcards-${subject}.json`), JSON.stringify(cards));
  console.log(`flashcards-${subject}`, cards.length);
}
fs.writeFileSync(path.join(out, "flashcard-topics.json"), JSON.stringify(topicIndex));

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
    // Diagrams are SVG and drawn with react-native-svg; HTML tables are not supported.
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
  fs.writeFileSync(path.join(out, `questions-${subject}.json`), JSON.stringify({ topics: TOPIC_ORDER, questions: qs }));
  console.log(`questions-${subject}`, qs.length, `(left out ${skipped} with tables)`);
}
