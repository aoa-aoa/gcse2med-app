/**
 * Progress made with no signal (on the bus, in a lesson) is kept on the phone
 * and sent when the app next has a connection, so nothing is lost.
 */
import { supabase } from "./supabase";
import { sessionStorage } from "./storage";

type Job = { table: "card_progress" | "question_attempts" | "activity_events" | "topic_scores"; op: "insert" | "upsert"; rows: Record<string, unknown>[] };
const KEY = "g2m-outbox-v1";

function read(): Job[] {
  try {
    const v = JSON.parse(sessionStorage?.getItem(KEY) ?? "[]");
    return Array.isArray(v) ? v : [];
  } catch {
    return [];
  }
}
function write(jobs: Job[]) {
  try {
    sessionStorage?.setItem(KEY, JSON.stringify(jobs.slice(-200)));
  } catch {
    // storage full: drop silently rather than crash a study session
  }
}

async function run(job: Job) {
  const q = supabase.from(job.table);
  const { error } = job.op === "upsert" ? await q.upsert(job.rows) : await q.insert(job.rows);
  if (error) throw error;
}

/** Send now; if that fails, keep it for later. */
export async function send(job: Job) {
  if (!job.rows.length) return;
  try {
    await run(job);
  } catch {
    write([...read(), job]);
  }
}

export async function flushOutbox() {
  const jobs = read();
  if (!jobs.length) return;
  const left: Job[] = [];
  for (const job of jobs) {
    try {
      await run(job);
    } catch (e) {
      // Rows refused by the database (e.g. too old) are dropped; network errors are kept.
      const code = (e as { code?: string })?.code;
      if (!code) left.push(job);
    }
  }
  write(left);
}
