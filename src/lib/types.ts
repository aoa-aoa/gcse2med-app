/** Shapes of the shared Supabase tables (same as the website's lib/db-types.ts). */
export type AppRole = "student" | "tutor" | "admin";
export type SubjectId = "biology" | "chemistry" | "physics" | "maths" | "english";
export type MistakeType = "knowledge" | "exam" | "careless";

export type Profile = {
  id: string;
  role: AppRole;
  full_name: string | null;
  username: string | null;
  year_group: number | null;
  exam_board: "aqa" | "edexcel" | "ocr" | null;
  subjects: SubjectId[];
  science_route: "combined" | "triple" | null;
  maths_tier: "foundation" | "higher" | null;
  parent_email: string | null;
  first_exam_date: string | null;
  daily_goal_minutes: number;
  reminder_time: string | null;
  leaderboard_opt_out: boolean;
  marketing_consent: boolean;
  onboarding: Record<string, unknown>;
  onboarded_at: string | null;
};

export type Tuition = {
  tutored: boolean;
  classes: {
    id: string;
    name: string;
    subject: SubjectId;
    level: string;
    meeting_url: string | null;
    tutors: { id: string; name: string | null }[];
    direct_thread_id: string | null;
    announcements_thread_id: string | null;
  }[];
  next_lesson: Lesson & { class_name: string; subject: SubjectId } | null;
  work_due: number;
  unread_messages: number;
};

export type Lesson = {
  id: string;
  class_id: string;
  starts_at: string;
  ends_at: string;
  title: string | null;
  topic: string | null;
  meeting_url: string | null;
  status?: "scheduled" | "cancelled";
  notes?: string | null;
};

export type StoredFile = { path: string; name: string; size?: number; type?: string };

export type Assignment = {
  id: string;
  class_id: string;
  title: string;
  instructions: string | null;
  kind: "homework" | "test" | "past_paper" | "classwork";
  topics: string[];
  max_mark: number | null;
  due_at: string | null;
  created_at: string;
};

export type Submission = {
  id: string;
  assignment_id: string;
  status: "submitted" | "marked";
  note: string | null;
  files: StoredFile[];
  submitted_at: string | null;
  mark: number | null;
  feedback: string | null;
  mistake_types: MistakeType[];
  marked_at: string | null;
};

export type Message = {
  id: string;
  thread_id: string;
  sender_id: string | null;
  body: string;
  attachments: StoredFile[];
  created_at: string;
};

export type Thread = {
  id: string;
  class_id: string;
  class_name: string;
  subject: SubjectId;
  kind: "announcements" | "direct";
  last_message_at: string | null;
  last_message: string | null;
  unread: number;
};

export type NotificationRow = {
  id: string;
  kind: string;
  title: string;
  body: string | null;
  data: Record<string, string>;
  created_at: string;
  read_at: string | null;
};

export type TopicStatus = {
  subject: SubjectId;
  topic: string;
  attempts: number;
  correct: number;
  cards_seen: number;
  flashcard_best_pct: number | null;
  accuracy_pct: number | null;
  status: "secure" | "getting_there" | "weak" | "not_started";
};

export const subjectNames: Record<SubjectId, string> = {
  biology: "Biology",
  chemistry: "Chemistry",
  physics: "Physics",
  maths: "Maths",
  english: "English",
};

export const mistakeNames: Record<MistakeType, string> = {
  knowledge: "Didn't know it",
  exam: "Exam technique",
  careless: "Careless slip",
};
