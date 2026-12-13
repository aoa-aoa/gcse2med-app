/**
 * Revision content, copied from the website by scripts/extract-content.mjs.
 * Card ids match the website exactly, so progress syncs between the two.
 */
import type { Profile, SubjectId } from "./types";

export type CardSubject = "biology" | "chemistry" | "physics";
export type Board = "aqa" | "edexcel" | "ocr";

type RawCard = {
  id: string; b: Board; t: string; k: "flip" | "gap" | "mcq" | "match"; ti: string; co: string; hy?: 1;
  f?: string; a?: string; x?: string; ans?: (string | string[])[]; q?: string; o?: string[]; r?: number; w?: string; p?: string; pr?: [string, string][];
};

export type Card =
  | { id: string; topic: string; kind: "flip"; front: string; back: string; highYield: boolean }
  | { id: string; topic: string; kind: "gap"; text: string; answers: (string | string[])[]; highYield: boolean }
  | { id: string; topic: string; kind: "mcq"; question: string; options: string[]; correct: number; why: string; highYield: boolean }
  | { id: string; topic: string; kind: "match"; prompt: string; pairs: [string, string][]; highYield: boolean };

export type Topic = { key: string; title: string; section: string; spec: string };

export type Question = {
  id: string;
  topic: string;
  level: "Easy" | "Medium" | "Hard";
  tier: "Foundation" | "Higher";
  skill: string;
  kind: "mcq" | "multi" | "numeric";
  question: string;
  options?: string[];
  answer: number | number[];
  tolerance?: number;
  unit?: string;
  prefix?: string;
  answerDisplay?: string;
  fractions?: boolean;
  diagram?: string;
  explanation: string;
  sep?: boolean;
};

// Static requires so the bundler includes them; parsed lazily on first use.
const cardFiles: Record<CardSubject, () => RawCard[]> = {
  biology: () => require("../content/flashcards-biology.json"),
  chemistry: () => require("../content/flashcards-chemistry.json"),
  physics: () => require("../content/flashcards-physics.json"),
};
const questionFiles: Record<Exclude<SubjectId, "english">, () => { topics: string[]; questions: Question[] }> = {
  maths: () => require("../content/questions-maths.json"),
  biology: () => require("../content/questions-biology.json"),
  chemistry: () => require("../content/questions-chemistry.json"),
  physics: () => require("../content/questions-physics.json"),
};
const topicIndex: Record<CardSubject, Record<Board, Topic[]>> = require("../content/flashcard-topics.json");

export const cardSubjects: CardSubject[] = ["biology", "chemistry", "physics"];
export const questionSubjects = ["maths", "biology", "chemistry", "physics"] as const;
export type QuestionSubject = (typeof questionSubjects)[number];

/** Science tier lives in the onboarding answers; Higher unless they chose Foundation. */
export function scienceTier(profile: Profile | null): "F" | "H" {
  return (profile?.onboarding as { scienceTier?: string } | undefined)?.scienceTier === "F" ? "F" : "H";
}

export function boardOf(profile: Profile | null): Board {
  return profile?.exam_board ?? "aqa";
}

export function flashcardTopics(subject: CardSubject, board: Board): Topic[] {
  return topicIndex[subject]?.[board] ?? topicIndex[subject].aqa;
}

/** Flashcard topics are stored by key ("rate-extent"); show their title instead. */
export function topicTitle(subject: string, topic: string): string {
  const idx = (topicIndex as Record<string, Record<string, Topic[]>>)[subject];
  if (!idx) return topic;
  for (const board of Object.values(idx)) {
    const hit = board.find((t) => t.key === topic);
    if (hit) return hit.title;
  }
  return topic;
}

const cache = new Map<string, Card[]>();
export function cardsFor(subject: CardSubject, profile: Profile | null, topic?: string): Card[] {
  const board = boardOf(profile);
  const course = profile?.science_route === "triple" ? "t" : "c";
  const tier = scienceTier(profile);
  const k = `${subject}:${board}:${course}:${tier}`;
  if (!cache.has(k)) {
    const list = cardFiles[subject]()
      .filter((c) => c.b === board && c.co.includes(course) && c.ti.includes(tier))
      .map(toCard);
    cache.set(k, list);
  }
  const all = cache.get(k)!;
  return topic ? all.filter((c) => c.topic === topic) : all;
}

function toCard(c: RawCard): Card {
  const base = { id: c.id, topic: c.t, highYield: !!c.hy };
  switch (c.k) {
    case "flip": return { ...base, kind: "flip", front: c.f!, back: c.a! };
    case "gap": return { ...base, kind: "gap", text: c.x!, answers: c.ans! };
    case "mcq": return { ...base, kind: "mcq", question: c.q!, options: c.o!, correct: c.r!, why: c.w ?? "" };
    default: return { ...base, kind: "match", prompt: c.p!, pairs: c.pr! };
  }
}

export function questionBank(subject: QuestionSubject) {
  return questionFiles[subject]();
}

export function questionsFor(subject: QuestionSubject, profile: Profile | null, topic?: string): Question[] {
  const higher = subject === "maths" ? profile?.maths_tier !== "foundation" : scienceTier(profile) === "H";
  const separate = profile?.science_route === "triple";
  return questionBank(subject).questions.filter(
    (q) => (higher || q.tier === "Foundation") && (separate || !q.sep) && (!topic || q.topic === topic),
  );
}

// ---------------------------------------------------------------------------
// Marking
// ---------------------------------------------------------------------------
const norm = (s: string) =>
  s.toLowerCase().normalize("NFKD").replace(/[̀-ͯ]/g, "").replace(/[’']/g, "").replace(/[^a-z0-9.+\-−/ ]/g, " ").replace(/\s+/g, " ").trim();

/** A gap answer is right if it matches any accepted spelling (case and punctuation ignored). */
export function gapCorrect(given: string, accepted: string | string[]): boolean {
  const g = norm(given);
  if (!g) return false;
  const list = Array.isArray(accepted) ? accepted : [accepted];
  return list.some((a) => {
    const n = norm(a);
    return g === n || (n.length > 4 && g.replace(/s$/, "") === n.replace(/s$/, ""));
  });
}

/** Numeric answers: tolerance, optional units, commas, and fractions like 3/4. */
export function numericCorrect(given: string, q: Question): boolean {
  let s = given.trim().replace(/,/g, "").replace(/−/g, "-");
  if (q.prefix) s = s.replace(q.prefix, "");
  if (q.unit) s = s.replace(new RegExp(`\\s*${q.unit.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\s*$`, "i"), "");
  s = s.replace(/[£$%a-zA-Zµ°²³ ]+$/g, "").trim();
  let value: number;
  const frac = s.match(/^(-?\d+(?:\.\d+)?)\s*\/\s*(\d+(?:\.\d+)?)$/);
  if (frac) value = Number(frac[1]) / Number(frac[2]);
  else value = Number(s);
  if (!s || !Number.isFinite(value)) return false;
  const target = Number(q.answer);
  const tol = Math.max(q.tolerance ?? 0, 1e-9);
  return Math.abs(value - target) <= tol + Math.abs(target) * 1e-9;
}

export function choiceCorrect(q: Question, picked: number[]): boolean {
  if (q.kind === "multi") {
    const want = [...(q.answer as number[])].sort();
    const got = [...picked].sort();
    return want.length === got.length && want.every((v, i) => v === got[i]);
  }
  return picked.length === 1 && picked[0] === q.answer;
}

export function answerText(q: Question): string {
  if (q.kind === "numeric") return `${q.prefix ?? ""}${q.answerDisplay ?? q.answer}${q.unit ? ` ${q.unit}` : ""}`;
  const idx = Array.isArray(q.answer) ? q.answer : [q.answer];
  return idx.map((i) => q.options?.[i]).filter(Boolean).join(", ");
}

export function shuffle<T>(list: T[], seed = Math.random()): T[] {
  const a = list.slice();
  let s = Math.floor(seed * 2 ** 31) || 1;
  for (let i = a.length - 1; i > 0; i--) {
    s = (s * 16807) % 2147483647;
    const j = s % (i + 1);
    [a[i], a[j]] = [a[j], a[i]];
  }
  return a;
}
