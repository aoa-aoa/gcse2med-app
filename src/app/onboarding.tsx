import { router } from "expo-router";
import { useMemo, useState } from "react";
import { Platform, Pressable, View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { QuestionView, type QuestionResult } from "@/components/QuestionView";
import { Banner, Button, Card, Chip, Field, Option, ProgressBar, Screen, Text } from "@/components/ui";
import { firstName, useAuth } from "@/lib/auth";
import { questionsFor, shuffle, type QuestionSubject } from "@/lib/content";
import { recordQuestion, recordSession } from "@/lib/progress";
import { registerForPush } from "@/lib/push";
import { supabase } from "@/lib/supabase";
import type { MistakeType, Profile, SubjectId } from "@/lib/types";
import { subjectNames } from "@/lib/types";
import { colors, space } from "@/theme";

/**
 * First-run setup. Nothing here asks for or shows a grade: students say how
 * each subject feels and where they lose marks, then a short check on real
 * questions builds their first weak-spot map.
 */
const STEPS = ["year", "board", "subjects", "papers", "feel", "marks", "routine", "check", "map", "code", "reminders", "ready"] as const;
type Step = (typeof STEPS)[number];
type Feel = "shaky" | "ok" | "strong";

const SUBJECTS: { id: SubjectId; emoji: string }[] = [
  { id: "maths", emoji: "➗" },
  { id: "biology", emoji: "🧬" },
  { id: "chemistry", emoji: "🧪" },
  { id: "physics", emoji: "⚡" },
  { id: "english", emoji: "📖" },
];

const MARK_LOSS = [
  { id: "forgetting", emoji: "🧠", title: "Forgetting content", sub: "I knew it once, then it's gone" },
  { id: "calculations", emoji: "🧮", title: "Calculations", sub: "Units, rearranging, rounding" },
  { id: "long", emoji: "✍️", title: "Long answers", sub: "6-markers and explain questions" },
  { id: "technique", emoji: "🎯", title: "Exam technique", sub: "Not answering what's asked" },
  { id: "careless", emoji: "⚡", title: "Careless slips", sub: "Misreading, missed steps" },
];

export default function Onboarding() {
  const { profile, session, updateProfile, refresh } = useAuth();
  const [step, setStep] = useState<Step>("year");
  const [year, setYear] = useState<number | null>(profile?.year_group ?? null);
  const [board, setBoard] = useState<Profile["exam_board"]>(profile?.exam_board ?? null);
  const [subjects, setSubjects] = useState<SubjectId[]>(profile?.subjects?.length ? profile.subjects : []);
  const [mathsTier, setMathsTier] = useState<"foundation" | "higher">("higher");
  const [route, setRoute] = useState<"combined" | "triple">("combined");
  const [sciTier, setSciTier] = useState<"F" | "H">("H");
  const [feel, setFeel] = useState<Record<string, Feel>>({});
  const [marks, setMarks] = useState<string[]>([]);
  const [examDate, setExamDate] = useState<string | null>("2027-05-10");
  const [goal, setGoal] = useState(20);
  const [reminder, setReminder] = useState("17:30");
  const [code, setCode] = useState("");
  const [codeMsg, setCodeMsg] = useState<{ ok: boolean; text: string } | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const index = STEPS.indexOf(step);
  const go = (s: Step) => { setError(null); setStep(s); };
  const next = () => go(STEPS[Math.min(index + 1, STEPS.length - 1)]);
  const back = () => (index > 0 ? go(STEPS[index - 1]) : supabase.auth.signOut());

  // The quick check uses the subject that feels weakest (that has questions).
  const checkSubject: QuestionSubject = useMemo(() => {
    const qs = subjects.filter((s) => s !== "english") as QuestionSubject[];
    const order: Feel[] = ["shaky", "ok", "strong"];
    return [...qs].sort((a, b) => order.indexOf(feel[a] ?? "ok") - order.indexOf(feel[b] ?? "ok"))[0] ?? "maths";
  }, [subjects, feel]);

  const draft: Profile | null = profile
    ? { ...profile, exam_board: board, maths_tier: mathsTier, science_route: route, onboarding: { ...profile.onboarding, scienceTier: sciTier } }
    : null;
  const quiz = useMemo(() => {
    if (step !== "check" || !draft) return [];
    // One question from each of five different topics, easier ones first.
    const pool = shuffle(questionsFor(checkSubject, draft).filter((q) => q.level !== "Hard"));
    const seen = new Set<string>();
    return pool.filter((q) => (seen.has(q.topic) ? false : (seen.add(q.topic), true))).slice(0, 5);
  }, [step, checkSubject]); // eslint-disable-line react-hooks/exhaustive-deps
  const [qi, setQi] = useState(0);
  const [results, setResults] = useState<(QuestionResult & { topic: string })[]>([]);

  async function saveBasics() {
    setBusy(true);
    const err = await updateProfile({
      year_group: year,
      exam_board: board,
      subjects,
      maths_tier: mathsTier,
      science_route: route,
      first_exam_date: examDate,
      daily_goal_minutes: goal,
      reminder_time: reminder,
      onboarding: { ...(profile?.onboarding ?? {}), scienceTier: sciTier, feel, markLoss: marks, checkSubject },
    });
    setBusy(false);
    if (err) setError(err);
    return !err;
  }

  async function answer(r: QuestionResult) {
    const q = quiz[qi];
    if (session) await recordQuestion(session.user.id, checkSubject, q.id, q.topic, r.correct, r.confident, r.mistake as MistakeType | null);
    const all = [...results, { ...r, topic: q.topic }];
    setResults(all);
    if (qi + 1 < quiz.length) setQi(qi + 1);
    else {
      if (session) await recordSession(session.user.id, "questions", checkSubject, all.length, all.filter((x) => x.correct).length, 60);
      go("map");
    }
  }

  async function redeem() {
    if (code.trim().length < 6) return next();
    setBusy(true);
    const { data, error: e } = await supabase.rpc("redeem_join_code", { p_code: code });
    setBusy(false);
    const res = data as { ok: boolean; error?: string; class_name?: string; kind?: string } | null;
    if (e || !res?.ok) return setCodeMsg({ ok: false, text: e?.message ?? res?.error ?? "That code is not valid." });
    setCodeMsg({ ok: true, text: res.kind === "tutor_invite" ? "You're set up as a tutor." : `You've joined ${res.class_name}.` });
  }

  async function finish() {
    setBusy(true);
    const err = await updateProfile({ onboarded_at: new Date().toISOString() });
    await refresh();
    setBusy(false);
    if (err) return setError(err);
    router.replace("/");
  }

  const toggle = <T,>(list: T[], v: T) => (list.includes(v) ? list.filter((x) => x !== v) : [...list, v]);
  const sciences = subjects.filter((s) => ["biology", "chemistry", "physics"].includes(s));

  let body: React.ReactNode = null;
  let footer: React.ReactNode = <Button label="Continue" onPress={next} />;

  switch (step) {
    case "year":
      body = (
        <>
          <Text variant="title">Hi {firstName(profile)}. Which year are you in?</Text>
          <Text variant="body" color={colors.slate}>So we show the right content and the right exam dates.</Text>
          {[9, 10, 11].map((y) => <Option key={y} title={`Year ${y}`} selected={year === y} onPress={() => setYear(y)} />)}
          <Option title="Resitting or Year 12" selected={year === 12} onPress={() => setYear(12)} />
        </>
      );
      footer = <Button label="Continue" onPress={next} disabled={!year} />;
      break;
    case "board":
      body = (
        <>
          <Text variant="title">Which exam board?</Text>
          <Text variant="body" color={colors.slate}>Check your school&apos;s website or ask a teacher. You can change it later.</Text>
          <Option title="AQA" selected={board === "aqa"} onPress={() => setBoard("aqa")} />
          <Option title="Edexcel" selected={board === "edexcel"} onPress={() => setBoard("edexcel")} />
          <Option title="OCR" selected={board === "ocr"} onPress={() => setBoard("ocr")} />
          <Option title="Not sure yet" subtitle="We'll use AQA until you change it" selected={board === null} onPress={() => setBoard(null)} />
        </>
      );
      break;
    case "subjects":
      body = (
        <>
          <Text variant="title">Which subjects are you revising?</Text>
          <Text variant="body" color={colors.slate}>Pick all that apply.</Text>
          {SUBJECTS.map((s) => (
            <Option key={s.id} multi emoji={s.emoji} title={subjectNames[s.id]} subtitle={s.id === "english" ? "Lessons only for now" : undefined} selected={subjects.includes(s.id)} onPress={() => setSubjects(toggle(subjects, s.id))} />
          ))}
        </>
      );
      footer = <Button label="Continue" onPress={next} disabled={!subjects.length} />;
      break;
    case "papers":
      body = (
        <>
          <Text variant="title">Which papers do you sit?</Text>
          <Text variant="body" color={colors.slate}>This only changes which questions you see. Not sure? Pick Higher and change it later.</Text>
          {subjects.includes("maths") ? (
            <>
              <Text variant="heading">Maths</Text>
              <View style={{ flexDirection: "row", gap: space.xs }}>
                <Chip label="Foundation" selected={mathsTier === "foundation"} onPress={() => setMathsTier("foundation")} />
                <Chip label="Higher" selected={mathsTier === "higher"} onPress={() => setMathsTier("higher")} />
              </View>
            </>
          ) : null}
          {sciences.length ? (
            <>
              <Text variant="heading">Science</Text>
              <Option title="Combined Science" subtitle="Two GCSEs covering all three sciences" selected={route === "combined"} onPress={() => setRoute("combined")} />
              <Option title="Separate sciences" subtitle="Biology, Chemistry and Physics as three GCSEs" selected={route === "triple"} onPress={() => setRoute("triple")} />
              <View style={{ flexDirection: "row", gap: space.xs }}>
                <Chip label="Foundation" selected={sciTier === "F"} onPress={() => setSciTier("F")} />
                <Chip label="Higher" selected={sciTier === "H"} onPress={() => setSciTier("H")} />
              </View>
            </>
          ) : null}
        </>
      );
      break;
    case "feel":
      body = (
        <>
          <Text variant="title">How does each subject feel right now?</Text>
          <Text variant="body" color={colors.slate}>Be honest. This only decides where we test you first.</Text>
          {subjects.map((s) => (
            <Card key={s} style={{ flexDirection: "row", alignItems: "center", gap: space.sm, flexWrap: "wrap" }}>
              <Text variant="bodyStrong" style={{ flex: 1, minWidth: 100 }}>{subjectNames[s]}</Text>
              <View style={{ flexDirection: "row", gap: space.xs }}>
                {(["shaky", "ok", "strong"] as Feel[]).map((f) => (
                  <Chip key={f} label={f === "ok" ? "OK" : f[0].toUpperCase() + f.slice(1)} selected={feel[s] === f} onPress={() => setFeel({ ...feel, [s]: f })} />
                ))}
              </View>
            </Card>
          ))}
        </>
      );
      break;
    case "marks":
      body = (
        <>
          <Text variant="title">Where do you lose the most marks?</Text>
          <Text variant="body" color={colors.slate}>Pick all that sound like you. We&apos;ll check with real questions.</Text>
          {MARK_LOSS.map((m) => (
            <Option key={m.id} multi emoji={m.emoji} title={m.title} subtitle={m.sub} selected={marks.includes(m.id)} onPress={() => setMarks(toggle(marks, m.id))} />
          ))}
        </>
      );
      break;
    case "routine":
      body = (
        <>
          <Text variant="title">Set your routine</Text>
          <Text variant="heading">When is your first exam?</Text>
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
            <Chip label="May 2027" selected={examDate === "2027-05-10"} onPress={() => setExamDate("2027-05-10")} />
            <Chip label="May 2028" selected={examDate === "2028-05-08"} onPress={() => setExamDate("2028-05-08")} />
            <Chip label="Nov resit" selected={examDate === "2027-11-02"} onPress={() => setExamDate("2027-11-02")} />
            <Chip label="Not sure" selected={examDate === null} onPress={() => setExamDate(null)} />
          </View>
          <Text variant="heading">Daily goal</Text>
          <View style={{ flexDirection: "row", gap: space.xs }}>
            {[10, 20, 30, 45].map((m) => <Chip key={m} label={`${m} min`} selected={goal === m} onPress={() => setGoal(m)} />)}
          </View>
          <Text variant="heading">Reminder time</Text>
          <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
            {["16:00", "17:30", "19:00", "20:30"].map((t) => <Chip key={t} label={t} selected={reminder === t} onPress={() => setReminder(t)} />)}
          </View>
          <Card tone="ink">
            <Text variant="body" color={colors.white}>{goal} minutes a day is enough to work through a weak topic every few days. You can change this any time.</Text>
          </Card>
        </>
      );
      footer = <Button label="Continue to a quick check" onPress={async () => (await saveBasics()) && go("check")} loading={busy} />;
      break;
    case "check":
      body = quiz.length ? (
        <>
          <Text variant="caption" color={colors.slate}>QUICK CHECK · {subjectNames[checkSubject].toUpperCase()} · {qi + 1} OF {quiz.length}</Text>
          <ProgressBar value={(qi + 1) / quiz.length} />
          <QuestionView key={quiz[qi].id} q={quiz[qi]} onDone={answer} />
        </>
      ) : (
        <Text variant="body">Loading questions…</Text>
      );
      footer = <Button label="Skip the check" tone="ghost" onPress={() => go("map")} />;
      break;
    case "map": {
      const right = results.filter((r) => r.correct).length;
      const topics = results.map((r) => r.topic);
      body = (
        <>
          <Text variant="title">Your {subjectNames[checkSubject]} starting map</Text>
          <Text variant="body" color={colors.slate}>
            {results.length ? `${right} of ${results.length} right. This isn't a grade. It shows which topics to fix first, and it gets sharper as you practise.` : "Answer questions in Practise and your map fills in."}
          </Text>
          {topics.map((t, i) => (
            <Card key={t} style={{ flexDirection: "row", alignItems: "center", gap: space.sm }}>
              <View style={{ width: 12, height: 12, borderRadius: 6, backgroundColor: results[i].correct ? colors.green : colors.red }} />
              <Text variant="bodyStrong" style={{ flex: 1 }}>{t}</Text>
              <Text variant="small" color={colors.slate}>{results[i].correct ? "Looks OK" : "Fix first"}</Text>
            </Card>
          ))}
        </>
      );
      break;
    }
    case "code":
      body = (
        <>
          <Text variant="title">Have lessons with GCSE2MED?</Text>
          <Text variant="body" color={colors.slate}>Enter the code from your tutor to see your timetable, message your tutor and hand in work. No code? Skip this.</Text>
          <Field label="Class code" value={code} onChangeText={setCode} autoCapitalize="characters" autoCorrect={false} placeholder="G2M-XXXX-XXXX" />
          {codeMsg ? <Banner tone={codeMsg.ok ? "green" : "red"} text={codeMsg.text} /> : null}
        </>
      );
      footer = codeMsg?.ok ? (
        <Button label="Continue" onPress={next} />
      ) : (
        <View style={{ gap: space.xs }}>
          <Button label={code.trim() ? "Join my class" : "Skip"} tone={code.trim() ? "primary" : "secondary"} onPress={redeem} loading={busy} />
          {code.trim() ? <Button label="Skip" tone="ghost" onPress={next} /> : null}
        </View>
      );
      break;
    case "reminders":
      body = (
        <>
          <Text variant="title">Get reminders?</Text>
          <Text variant="body" color={colors.slate}>
            A nudge at {reminder} to keep your streak, a reminder before each lesson, and a message when your tutor replies or marks your work.
          </Text>
          {Platform.OS === "web" ? <Banner text="Reminders work in the phone app." /> : null}
        </>
      );
      footer = (
        <View style={{ gap: space.xs }}>
          <Button
            label="Allow reminders"
            icon="notifications-outline"
            onPress={async () => {
              if (session) await registerForPush(session.user.id).catch(() => {});
              next();
            }}
          />
          <Button label="Not now" tone="ghost" onPress={next} />
        </View>
      );
      break;
    case "ready":
      body = (
        <>
          <Text variant="display">You&apos;re set up.</Text>
          <Text variant="body" color={colors.slate}>Every day, Today shows a short plan built from your weak spots: a few flashcards, a few questions, and any mistakes due again.</Text>
          <Card tone="highlight" style={{ borderWidth: 0 }}>
            <Text variant="bodyStrong">We never predict grades.</Text>
            <Text variant="body">We show what you&apos;ve actually got right, topic by topic, so you know exactly what to fix next.</Text>
          </Card>
        </>
      );
      footer = <Button label="Start revising" tone="highlight" onPress={finish} loading={busy} />;
      break;
  }

  return (
    <Screen edges={["top", "bottom"]} footer={footer}>
      <View style={{ flexDirection: "row", alignItems: "center", gap: space.sm }}>
        <View style={{ flex: 0 }}><Header onBack={back} /></View>
        <View style={{ flex: 1 }}><ProgressBar value={(index + 1) / STEPS.length} /></View>
        <Pressable accessibilityRole="text"><Text variant="caption" color={colors.slate}>{index + 1}/{STEPS.length}</Text></Pressable>
      </View>
      {error ? <Banner tone="red" text={error} /> : null}
      {body}
    </Screen>
  );
}
