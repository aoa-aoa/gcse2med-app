// Turns the revision content (as read from the website) into rows for the
// content_* tables in apps/api/migrations/0001_content.sql, and writes them
// either as SQL seed files or straight into Supabase.
import fs from "node:fs";
import path from "node:path";

/**
 * @param {{
 *   topicIndex: Record<string, Record<string, {key:string,title:string,section:string,spec:string}[]>>,
 *   cards: Record<string, any[]>,      // compact cards: {id,b,t,k,ti,co,hy,f,a,x,ans,q,o,r,w,p,pr}
 *   questions: Record<string, {topics:string[], questions:any[]}>,
 * }} content
 */
export function contentRows({ topicIndex, cards, questions }) {
  const flashcardTopics = [];
  for (const [subject, boards] of Object.entries(topicIndex)) {
    for (const [board, list] of Object.entries(boards)) {
      list.forEach((t, position) => flashcardTopics.push({ subject, board, key: t.key, title: t.title, section: t.section ?? "", spec: t.spec ?? "", position }));
    }
  }

  const flashcards = [];
  for (const [subject, list] of Object.entries(cards)) {
    list.forEach((c, position) => {
      flashcards.push({
        id: c.id,
        subject,
        board: c.b,
        topic: c.t,
        kind: c.k,
        tiers: c.ti,
        courses: c.co,
        high_yield: Boolean(c.hy),
        front: c.k === "flip" ? c.f : null,
        back: c.k === "flip" ? c.a : null,
        gap_text: c.k === "gap" ? c.x : null,
        answers: c.k === "gap" ? c.ans : null,
        question: c.k === "mcq" ? c.q : null,
        options: c.k === "mcq" ? c.o : null,
        correct: c.k === "mcq" ? c.r : null,
        why: c.k === "mcq" ? c.w ?? "" : null,
        prompt: c.k === "match" ? c.p : null,
        pairs: c.k === "match" ? c.pr : null,
        position,
      });
    });
  }

  const questionTopics = [];
  const questionRows = [];
  const seen = new Map();
  for (const [subject, bank] of Object.entries(questions)) {
    bank.topics.forEach((topic, position) => questionTopics.push({ subject, topic, position }));
    bank.questions.forEach((q, position) => {
      // Ids are a hash of the question text, so two questions with the same
      // wording but different diagrams ("Find x") collide. The first keeps the
      // website's id (so existing progress still matches); the rest get -2, -3.
      const n = (seen.get(q.id) ?? 0) + 1;
      seen.set(q.id, n);
      questionRows.push({
        id: n === 1 ? q.id : `${q.id}-${n}`,
        subject,
        topic: q.topic,
        level: q.level,
        tier: q.tier,
        skill: q.skill ?? "",
        kind: q.kind,
        question: q.question,
        options: q.options ?? null,
        answer_indexes: q.kind === "numeric" ? null : Array.isArray(q.answer) ? q.answer : [q.answer],
        answer_value: q.kind === "numeric" ? Number(q.answer) : null,
        tolerance: q.tolerance ?? 0,
        unit: q.unit ?? "",
        prefix: q.prefix ?? "",
        answer_display: q.answerDisplay ?? null,
        fractions: Boolean(q.fractions),
        diagram: q.diagram ?? null,
        explanation: q.explanation ?? "",
        separate_only: Boolean(q.sep),
        position,
      });
    });
  }
  return { flashcardTopics, flashcards, questionTopics, questions: questionRows };
}

export const TABLES = {
  flashcardTopics: { table: "content_flashcard_topics", key: ["subject", "board", "key"] },
  flashcards: { table: "content_flashcards", key: ["id"] },
  questionTopics: { table: "content_question_topics", key: ["subject", "topic"] },
  questions: { table: "content_questions", key: ["id"] },
};

// ---------------------------------------------------------------------------
// SQL
// ---------------------------------------------------------------------------
const JSONB = new Set(["answers", "pairs"]);
const TEXT_ARRAY = new Set(["options"]);
const INT_ARRAY = new Set(["answer_indexes"]);

const str = (s) => `'${String(s).replace(/'/g, "''")}'`;
function literal(column, value) {
  if (value === null || value === undefined) return "null";
  if (JSONB.has(column)) return `${str(JSON.stringify(value))}::jsonb`;
  if (TEXT_ARRAY.has(column)) return `array[${value.map(str).join(",")}]::text[]`;
  if (INT_ARRAY.has(column)) return `array[${value.map((n) => Number(n)).join(",")}]::int[]`;
  if (typeof value === "boolean") return value ? "true" : "false";
  if (typeof value === "number") return String(value);
  return str(value);
}

export function toSql(name, rows, chunk = 200) {
  const { table, key } = TABLES[name];
  if (!rows.length) return "";
  const columns = Object.keys(rows[0]);
  const update = columns.filter((c) => !key.includes(c)).map((c) => `${c} = excluded.${c}`);
  if (name === "flashcards" || name === "questions") update.push("updated_at = now()");
  const out = [];
  for (let i = 0; i < rows.length; i += chunk) {
    const values = rows.slice(i, i + chunk).map((r) => `(${columns.map((c) => literal(c, r[c])).join(", ")})`);
    out.push(`insert into public.${table} (${columns.join(", ")}) values\n${values.join(",\n")}\non conflict (${key.join(", ")}) do update set ${update.join(", ")};`);
  }
  return out.join("\n\n") + "\n";
}

/** Writes apps/api/seed/*.sql: one file per table, flashcards split by subject so each file stays small. */
export function writeSeed(rows, dir) {
  fs.mkdirSync(dir, { recursive: true });
  for (const f of fs.readdirSync(dir)) if (f.endsWith(".sql")) fs.rmSync(path.join(dir, f));
  const header = "-- Generated by scripts/import-content.mjs. Do not edit by hand.\n-- Run after apps/api/migrations/0001_content.sql.\n\n";
  const files = [
    ["01_flashcard_topics.sql", toSql("flashcardTopics", rows.flashcardTopics)],
    ["02_question_topics.sql", toSql("questionTopics", rows.questionTopics)],
    ["03_questions.sql", toSql("questions", rows.questions)],
  ];
  const subjects = [...new Set(rows.flashcards.map((c) => c.subject))];
  subjects.forEach((s, i) => files.push([`${String(4 + i).padStart(2, "0")}_flashcards_${s}.sql`, toSql("flashcards", rows.flashcards.filter((c) => c.subject === s))]));
  for (const [file, sql] of files) {
    fs.writeFileSync(path.join(dir, file), header + "begin;\n\n" + sql + "\ncommit;\n");
    console.log(`  ${file}  ${(Buffer.byteLength(sql) / 1024).toFixed(0)} KB`);
  }
}

// ---------------------------------------------------------------------------
// Upload through the Supabase REST API (needs the service role key)
// ---------------------------------------------------------------------------
export async function upload(rows, { url, serviceKey }) {
  const base = url.replace(/\/$/, "");
  for (const name of ["flashcardTopics", "questionTopics", "questions", "flashcards"]) {
    const { table, key } = TABLES[name];
    const list = rows[name].map((r) => ({ ...r, ...(name === "flashcards" || name === "questions" ? { updated_at: new Date().toISOString() } : {}) }));
    for (let i = 0; i < list.length; i += 500) {
      const res = await fetch(`${base}/rest/v1/${table}?on_conflict=${key.join(",")}`, {
        method: "POST",
        headers: {
          apikey: serviceKey,
          Authorization: `Bearer ${serviceKey}`,
          "Content-Type": "application/json",
          Prefer: "resolution=merge-duplicates,return=minimal",
        },
        body: JSON.stringify(list.slice(i, i + 500)),
      });
      if (!res.ok) throw new Error(`${table}: ${res.status} ${await res.text()}`);
    }
    console.log(`  ${table}: ${list.length} rows`);
  }
}
