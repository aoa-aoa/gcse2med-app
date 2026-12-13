import { router } from "expo-router";
import { useState } from "react";
import { Pressable, RefreshControl, View } from "react-native";
import { Card, Chip, Empty, ProgressBar, Screen, SectionTitle, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { topicTitle } from "@/lib/content";
import { formatMark } from "@/lib/dates";
import { supabase } from "@/lib/supabase";
import { subjectNames, type SubjectId, type TopicStatus } from "@/lib/types";
import { useData } from "@/lib/useData";
import { colors, radius, space } from "@/theme";

const STATUS: Record<TopicStatus["status"], { label: string; color: string; tone: "green" | "amber" | "red" | "neutral" }> = {
  secure: { label: "Secure", color: colors.green, tone: "green" },
  getting_there: { label: "Getting there", color: colors.amber, tone: "amber" },
  weak: { label: "Weak spot", color: colors.red, tone: "red" },
  not_started: { label: "Not started", color: colors.mistStrong, tone: "neutral" },
};
const DAYS = ["M", "T", "W", "T", "F", "S", "S"];

export default function Progress() {
  const { session, profile, tuition } = useAuth();
  const uid = session!.user.id;
  const { data, reload, refreshing } = useData(async () => {
    const monday = new Date();
    monday.setHours(0, 0, 0, 0);
    monday.setDate(monday.getDate() - ((monday.getDay() + 6) % 7));
    const [topics, acts, marks] = await Promise.all([
      supabase.from("topic_status").select("*").eq("user_id", uid),
      supabase.from("activity_events").select("occurred_at,count").eq("user_id", uid).gte("occurred_at", monday.toISOString()),
      tuition?.tutored ? supabase.from("submissions").select("mark, marked_at, assignments(title,max_mark)").eq("student_id", uid).eq("status", "marked").order("marked_at", { ascending: false }).limit(8) : Promise.resolve({ data: [] }),
    ]);
    const week = Array(7).fill(0) as number[];
    for (const a of acts.data ?? []) week[(new Date(a.occurred_at).getDay() + 6) % 7] += Number(a.count ?? 1);
    return {
      topics: (topics.data ?? []) as TopicStatus[],
      week,
      marks: (marks.data ?? []) as unknown as { mark: number | null; assignments: { title: string; max_mark: number | null } | null }[],
    };
  });
  const subjects = [...new Set((data?.topics ?? []).map((t) => t.subject))] as SubjectId[];
  const [pick, setPick] = useState<SubjectId | null>(null);
  const subject = pick ?? subjects[0] ?? null;
  const shown = (data?.topics ?? []).filter((t) => t.subject === subject).sort((a, b) => order(a) - order(b));
  const max = Math.max(1, ...(data?.week ?? [1]));
  const todayIdx = (new Date().getDay() + 6) % 7;
  const counts = (s: TopicStatus["status"]) => shown.filter((t) => t.status === s).length;

  return (
    <Screen refreshControl={<RefreshControl refreshing={refreshing} onRefresh={reload} tintColor={colors.blue} />}>
      <Text variant="title">Progress</Text>
      <Card>
        <View style={{ flexDirection: "row", justifyContent: "space-between" }}>
          <Text variant="heading">This week</Text>
          <Text variant="small" color={colors.slate}>{(data?.week ?? []).reduce((a, b) => a + b, 0)} things practised</Text>
        </View>
        <View style={{ flexDirection: "row", alignItems: "flex-end", gap: space.xs, height: 96 }} accessibilityLabel="Practice per day this week">
          {(data?.week ?? Array(7).fill(0)).map((v, i) => (
            <View key={i} style={{ flex: 1, alignItems: "center", gap: 6 }}>
              <View style={{ width: "100%", height: Math.max(6, (v / max) * 72), borderRadius: radius.sm, backgroundColor: v ? (i === todayIdx ? colors.blue : colors.ink) : colors.mist }} />
              <Text variant="caption" color={i === todayIdx ? colors.ink : colors.slate}>{DAYS[i]}</Text>
            </View>
          ))}
        </View>
      </Card>

      <SectionTitle title="Topic map" action={profile?.username ? "Leaderboard" : undefined} onAction={() => router.push("/leaderboard")} />
      <Text variant="small" color={colors.slate}>Secure means 3 or more right on at least 2 different days, and 80% or more right overall. Under 50% is a weak spot.</Text>
      {subjects.length ? (
        <>
          <View style={{ flexDirection: "row", gap: space.xs, flexWrap: "wrap" }}>
            {subjects.map((s) => <Chip key={s} label={subjectNames[s]} selected={s === subject} onPress={() => setPick(s)} />)}
          </View>
          <View style={{ flexDirection: "row", gap: space.xs }}>
            {(["secure", "getting_there", "weak"] as const).map((s) => (
              <Card key={s} style={{ flex: 1, alignItems: "center", gap: 2, padding: space.sm }}>
                <Text variant="title" color={STATUS[s].color}>{counts(s)}</Text>
                <Text variant="caption" color={colors.slate} align="center">{STATUS[s].label}</Text>
              </Card>
            ))}
          </View>
          <Card>
            {shown.map((t) => (
              <Pressable
                key={t.topic}
                onPress={() => {
                  if (subject === "english") return;
                  if (!t.attempts && ["biology", "chemistry", "physics"].includes(subject!)) router.push({ pathname: "/flashcards/[subject]", params: { subject: subject!, topic: t.topic } });
                  else router.push({ pathname: "/questions/[subject]", params: { subject: subject!, topic: t.topic } });
                }}
                accessibilityRole="button"
                style={{ gap: 6, paddingVertical: space.xs }}
              >
                <View style={{ flexDirection: "row", justifyContent: "space-between", gap: space.sm, alignItems: "center" }}>
                  <Text variant="bodyStrong" style={{ flex: 1 }} numberOfLines={2}>{topicTitle(t.subject, t.topic)}</Text>
                  <Tag label={STATUS[t.status].label} tone={STATUS[t.status].tone} />
                </View>
                <ProgressBar value={(t.accuracy_pct ?? t.flashcard_best_pct ?? 0) / 100} color={STATUS[t.status].color} height={6} />
                <Text variant="caption" color={colors.slate}>
                  {t.attempts ? `${t.correct} of ${t.attempts} questions right` : ""}{t.attempts && t.cards_seen ? " · " : ""}{t.cards_seen ? `${t.cards_seen} flashcards seen` : ""}
                </Text>
              </Pressable>
            ))}
          </Card>
        </>
      ) : (
        <Empty icon="map-outline" title="Your topic map starts here" body="Each topic turns green, amber or red as you practise." action="Start practising" onAction={() => router.push("/practise")} />
      )}

      {data?.marks.length ? (
        <>
          <SectionTitle title="Marks from your tutor" />
          <Card>
            {data.marks.map((m, i) => (
              <View key={i} style={{ flexDirection: "row", justifyContent: "space-between", paddingVertical: 6, gap: space.sm }}>
                <Text variant="body" style={{ flex: 1 }} numberOfLines={1}>{m.assignments?.title}</Text>
                <Text variant="bodyStrong">{formatMark(m.mark, m.assignments?.max_mark ?? null) ?? "Marked"}</Text>
              </View>
            ))}
          </Card>
        </>
      ) : null}
    </Screen>
  );
}

const order = (t: TopicStatus) => ({ weak: 0, getting_there: 1, not_started: 2, secure: 3 })[t.status];
