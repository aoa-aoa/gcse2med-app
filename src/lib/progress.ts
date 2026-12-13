/**
 * Recording practice. Flashcards use the same box system as the website
 * (box 1 = new or wrong, up to box 5), saved to card_progress so a card
 * learned on the phone is learned on the website too. Questions go to
 * question_attempts, which drives the weak-spot map.
 */
import { send } from "./outbox";
import { supabase } from "./supabase";
import { sessionStorage } from "./storage";
import type { MistakeType, SubjectId } from "./types";
import { dayKey } from "./dates";

const BOX_DAYS = [0, 0, 1, 3, 7, 16, 35];

export type CardState = { box: number; reviews: number; lapses: number; due_at: string };

export async function loadCardStates(userId: string, subject: SubjectId): Promise<Map<string, CardState>> {
  // Filter by user: tutors can also read their students' rows.
  const { data } = await supabase.from("card_progress").select("card_id,box,reviews,lapses,due_at").eq("user_id", userId).eq("subject", subject);
  return new Map((data ?? []).map((r) => [r.card_id as string, { box: r.box, reviews: r.reviews, lapses: r.lapses, due_at: r.due_at }]));
}

export function nextCardState(prev: CardState | undefined, correct: boolean): CardState {
  const box = correct ? Math.min(5, (prev?.box ?? 1) + 1) : 1;
  return {
    box,
    reviews: (prev?.reviews ?? 0) + 1,
    lapses: (prev?.lapses ?? 0) + (correct ? 0 : 1),
    due_at: new Date(Date.now() + BOX_DAYS[box] * 86_400_000).toISOString(),
  };
}

export async function recordCard(userId: string, subject: SubjectId, cardId: string, topic: string, state: CardState, correct: boolean) {
  await send({
    table: "card_progress",
    op: "upsert",
    rows: [{
      user_id: userId, subject, card_id: cardId, topic, box: state.box, reviews: state.reviews, lapses: state.lapses,
      last_result: correct ? "good" : "again", due_at: state.due_at, updated_at: new Date().toISOString(),
    }],
  });
}

export async function recordQuestion(
  userId: string,
  subject: SubjectId,
  questionId: string,
  topic: string,
  correct: boolean,
  confident: boolean | null,
  mistake: MistakeType | null,
) {
  await send({
    table: "question_attempts",
    op: "insert",
    rows: [{ user_id: userId, source: "app", subject, topic, question_id: questionId, correct, confident, mistake_type: mistake, answered_at: new Date().toISOString() }],
  });
}

export async function recordSession(userId: string, kind: "flashcards" | "questions", subject: SubjectId, count: number, correct: number, seconds: number, topic?: string) {
  if (count <= 0) return;
  await send({
    table: "activity_events",
    op: "insert",
    rows: [{
      user_id: userId, source: "app", kind, subject, topic: topic ?? null,
      count: Math.min(count, 1000), correct: Math.min(correct, 1000), duration_sec: Math.min(Math.round(seconds), 14400),
    }],
  });
}

// ---------------------------------------------------------------------------
// Free plan limits, counted on the phone. Tutored students and subscribers
// have no limit. Kept generous so the free app is genuinely useful.
// ---------------------------------------------------------------------------
export const FREE_LIMITS = { cards: 40, questions: 15 };

function usageKey() {
  return `g2m-usage-${dayKey(new Date())}`;
}
export function usageToday(): { cards: number; questions: number } {
  try {
    return { cards: 0, questions: 0, ...JSON.parse(sessionStorage?.getItem(usageKey()) ?? "{}") };
  } catch {
    return { cards: 0, questions: 0 };
  }
}
export function addUsage(kind: "cards" | "questions", n = 1) {
  const u = usageToday();
  u[kind] += n;
  try {
    sessionStorage?.setItem(usageKey(), JSON.stringify(u));
  } catch {
    // ignore
  }
}
