/**
 * Today's plan: built from the student's own weak spots, never from a grade.
 *   1. Flashcards due again (spaced repetition), or new cards in a weak topic
 *   2. Questions on the weakest topic
 *   3. Mistakes to fix (wrong answers not yet put right)
 */
import { supabase } from "./supabase";
import type { Profile, SubjectId, TopicStatus } from "./types";
import { questionSubjects, type CardSubject } from "./content";

export type PlanItem = { key: string; kind: "cards" | "questions" | "mistakes"; title: string; detail: string; subject?: SubjectId; topic?: string; done: boolean };

export async function buildPlan(userId: string, profile: Profile | null): Promise<{ items: PlanItem[]; topics: TopicStatus[]; streak: number; todayCount: number }> {
  const since = new Date(Date.now() - 40 * 86_400_000).toISOString();
  const [{ data: topics }, { data: due }, { data: events }, { data: wrong }] = await Promise.all([
    supabase.from("topic_status").select("*").eq("user_id", userId),
    supabase.from("card_progress").select("subject").eq("user_id", userId).lte("due_at", new Date().toISOString()).limit(200),
    supabase.from("activity_events").select("occurred_at,kind,count").eq("user_id", userId).gte("occurred_at", since).neq("kind", "sign_in"),
    supabase.from("question_attempts").select("question_id,correct,answered_at").eq("user_id", userId).order("answered_at", { ascending: false }).limit(300),
  ]);
  const t = (topics ?? []) as TopicStatus[];
  const subjects = (profile?.subjects?.length ? profile.subjects : ["maths", "chemistry"]) as SubjectId[];
  const weak = t.filter((x) => x.status === "weak" && x.attempts > 0 && subjects.includes(x.subject)).sort((a, b) => (a.accuracy_pct ?? 0) - (b.accuracy_pct ?? 0));
  const today = new Date().toDateString();
  const doneToday = (kind: string) => (events ?? []).some((e) => e.kind === kind && new Date(e.occurred_at).toDateString() === today);

  // Streak: consecutive days with any study, ending today or yesterday.
  const days = new Set((events ?? []).map((e) => new Date(e.occurred_at).toDateString()));
  let streak = 0;
  for (let d = days.has(today) ? 0 : 1; d < 40; d++) {
    if (days.has(new Date(Date.now() - d * 86_400_000).toDateString())) streak++;
    else break;
  }

  // Mistakes: latest attempt at a question was wrong.
  const latest = new Map<string, boolean>();
  for (const a of wrong ?? []) if (!latest.has(a.question_id)) latest.set(a.question_id, a.correct);
  const mistakes = [...latest.values()].filter((c) => !c).length;

  const cardSubject = (subjects.find((s) => ["biology", "chemistry", "physics"].includes(s)) ?? null) as CardSubject | null;
  const qSubject = (weak.find((w) => (questionSubjects as readonly string[]).includes(w.subject))?.subject ?? subjects.find((s) => (questionSubjects as readonly string[]).includes(s)) ?? "maths") as SubjectId;
  const weakTopic = weak.find((w) => w.subject === qSubject);

  const items: PlanItem[] = [];
  if (cardSubject) {
    const dueCount = (due ?? []).length;
    items.push({ key: "cards", kind: "cards", subject: cardSubject, title: doneToday("flashcards") ? "Flashcards done" : dueCount ? `${Math.min(dueCount, 20)} flashcards due` : `Flashcards: ${cardSubject[0].toUpperCase() + cardSubject.slice(1)}`, detail: doneToday("flashcards") ? (dueCount ? `${dueCount} to try again. Tap for another round` : "Tap for another round") : dueCount ? "Cards you're about to forget" : "A short mixed round", done: doneToday("flashcards") });
  }
  items.push({ key: "questions", kind: "questions", subject: qSubject, topic: weakTopic?.topic, title: weakTopic ? `Questions: ${weakTopic.topic}` : "Exam questions", detail: weakTopic ? "Your weakest topic" : "Ten mixed questions", done: doneToday("questions") });
  if (mistakes) items.push({ key: "mistakes", kind: "mistakes", title: `Fix ${Math.min(mistakes, 10)} mistake${mistakes === 1 ? "" : "s"}`, detail: "Questions you got wrong, again", done: false });
  const todayCount = (events ?? []).filter((e) => new Date(e.occurred_at).toDateString() === today).reduce((n, e) => n + (e.count ?? 0), 0);
  return { items, topics: t, streak, todayCount };
}
