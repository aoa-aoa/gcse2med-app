import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import * as WebBrowser from "expo-web-browser";
import { Pressable, RefreshControl, View } from "react-native";
import { NextLessonCard } from "@/components/LessonCard";
import { Button, Card, Empty, ProgressBar, Screen, SectionTitle, Tag, Text } from "@/components/ui";
import { firstName, useAuth } from "@/lib/auth";
import { topicTitle } from "@/lib/content";
import { daysUntil, formatTime, greeting, relativeDay } from "@/lib/dates";
import { SITE_URL, supabase } from "@/lib/supabase";
import { buildPlan, type PlanItem } from "@/lib/plan";
import { subjectNames, type Lesson, type Thread } from "@/lib/types";
import { useData } from "@/lib/useData";
import { colors, radius, space } from "@/theme";

export default function Today() {
  const { profile } = useAuth();
  return profile?.role === "student" ? <StudentToday /> : <StaffToday />;
}

/** Tutors and admins: what needs them today. Teaching tools live in the web portal. */
function StaffToday() {
  const { profile, refresh } = useAuth();
  const { data, reload, refreshing } = useData(async () => {
    const [lessons, threads, toMark] = await Promise.all([
      supabase.from("lessons").select("*, classes(name)").eq("status", "scheduled").gte("ends_at", new Date().toISOString()).order("starts_at").limit(3),
      supabase.rpc("my_threads"),
      supabase.from("submissions").select("id", { count: "exact", head: true }).eq("status", "submitted"),
    ]);
    const list = (threads.data ?? []) as Thread[];
    return {
      lessons: (lessons.data ?? []) as (Lesson & { classes: { name: string } | null })[],
      unread: list.filter((t) => t.kind === "direct").reduce((n, t) => n + Number(t.unread), 0),
      firstUnread: list.find((t) => t.kind === "direct" && Number(t.unread) > 0),
      toMark: toMark.count ?? 0,
    };
  });
  const next = data?.lessons[0];
  return (
    <Screen refreshControl={<RefreshControl refreshing={refreshing} onRefresh={() => { reload(); refresh(); }} tintColor={colors.blue} />}>
      <View>
        <Text variant="small" color={colors.slate}>{greeting()}</Text>
        <Text variant="title">{firstName(profile)}</Text>
      </View>
      {next ? (
        <NextLessonCard lesson={{ ...next, class_name: next.classes?.name ?? "Class", subject: "maths" }} label="YOU'RE TEACHING NEXT" />
      ) : (
        <Empty icon="calendar-outline" title="No lessons booked" body="Schedule lessons in the tutor portal and students are notified straight away." />
      )}
      <View style={{ flexDirection: "row", gap: space.sm }}>
        <Card style={{ flex: 1 }} onPress={() => (data?.firstUnread ? router.push({ pathname: "/thread/[id]", params: { id: data.firstUnread.id } }) : router.push("/lessons"))}>
          <Text variant="display" color={data?.unread ? colors.blue : colors.ink}>{data?.unread ?? 0}</Text>
          <Text variant="small" color={colors.slate}>unread messages from students</Text>
        </Card>
        <Card style={{ flex: 1 }} onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/tutor`)}>
          <Text variant="display" color={data?.toMark ? colors.amber : colors.ink}>{data?.toMark ?? 0}</Text>
          <Text variant="small" color={colors.slate}>pieces of work to mark</Text>
        </Card>
      </View>
      {data && data.lessons.length > 1 ? (
        <>
          <SectionTitle title="After that" />
          <Card>
            {data.lessons.slice(1).map((l) => (
              <Pressable key={l.id} onPress={() => router.push({ pathname: "/lesson/[id]", params: { id: l.id } })} accessibilityRole="button" style={{ paddingVertical: space.xs, gap: 2 }}>
                <Text variant="bodyStrong">{relativeDay(l.starts_at)}, {formatTime(l.starts_at)}</Text>
                <Text variant="small" color={colors.slate}>{[l.classes?.name, l.title].filter(Boolean).join(" · ")}</Text>
              </Pressable>
            ))}
          </Card>
        </>
      ) : null}
      <Button label="Open tutor portal" tone="secondary" icon="open-outline" onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/tutor`)} />
      <Text variant="small" color={colors.slate} align="center">Scheduling, setting work, marking and the gradebook are on the website.</Text>
    </Screen>
  );
}

function StudentToday() {
  const { session, profile, tuition, refresh } = useAuth();
  const { data, reload, refreshing } = useData(() => buildPlan(session!.user.id, profile), [profile?.id]);
  const weak = (data?.topics ?? []).filter((t) => t.status === "weak").sort((a, b) => (a.accuracy_pct ?? 0) - (b.accuracy_pct ?? 0)).slice(0, 3);
  const done = data?.items.filter((i) => i.done).length ?? 0;

  function open(item: PlanItem) {
    if (item.kind === "cards") router.push({ pathname: "/flashcards/[subject]", params: { subject: item.subject!, due: "1" } });
    else if (item.kind === "questions") router.push({ pathname: "/questions/[subject]", params: { subject: item.subject!, topic: item.topic ?? "" } });
    else router.push("/mistakes");
  }

  return (
    <Screen refreshControl={<RefreshControl refreshing={refreshing} onRefresh={() => { reload(); refresh(); }} tintColor={colors.blue} />}>
      <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between" }}>
        <View>
          <Text variant="small" color={colors.slate}>{greeting()}</Text>
          <Text variant="title">{firstName(profile)}</Text>
        </View>
        <View style={{ flexDirection: "row", alignItems: "center", gap: 6, backgroundColor: colors.card, borderRadius: radius.pill, paddingHorizontal: space.sm, paddingVertical: 6, borderWidth: 1, borderColor: colors.mist }} accessibilityLabel={`${data?.streak ?? 0} day streak`}>
          <Ionicons name="flame" size={18} color="#F97316" />
          <Text variant="bodyStrong">{data?.streak ?? 0}</Text>
        </View>
      </View>

      {tuition?.next_lesson ? <NextLessonCard lesson={tuition.next_lesson} /> : null}

      <Card>
        <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
          <Text variant="heading">Today&apos;s plan</Text>
          <Text variant="small" color={colors.slate}>{done} of {data?.items.length ?? 0} done</Text>
        </View>
        <ProgressBar value={data ? done / Math.max(1, data.items.length) : 0} />
        {(data?.items ?? []).map((item) => (
          <Pressable key={item.key} onPress={() => open(item)} accessibilityRole="button" style={({ pressed }) => [{ flexDirection: "row", alignItems: "center", gap: space.sm, paddingVertical: space.xs }, pressed && { opacity: 0.7 }]}>
            <View style={{ width: 28, height: 28, borderRadius: 14, alignItems: "center", justifyContent: "center", backgroundColor: item.done ? colors.green : colors.card, borderWidth: item.done ? 0 : 2, borderColor: colors.mistStrong }}>
              {item.done ? <Ionicons name="checkmark" size={16} color={colors.white} /> : null}
            </View>
            <View style={{ flex: 1 }}>
              <Text variant="bodyStrong" color={item.done ? colors.slate : colors.ink}>{item.title}</Text>
              <Text variant="small" color={colors.slate}>{item.detail}</Text>
            </View>
            <Ionicons name="chevron-forward" size={18} color={colors.slate} />
          </Pressable>
        ))}
      </Card>

      <SectionTitle title="Your weak spots" action="Full map" onAction={() => router.push("/progress")} />
      {weak.length ? (
        <Card>
          {weak.map((t) => (
            <Pressable
              key={`${t.subject}-${t.topic}`}
              onPress={() =>
                t.attempts || !["biology", "chemistry", "physics"].includes(t.subject)
                  ? router.push({ pathname: "/questions/[subject]", params: { subject: t.subject, topic: t.topic } })
                  : router.push({ pathname: "/flashcards/[subject]", params: { subject: t.subject, topic: t.topic } })
              }
              accessibilityRole="button"
              style={{ gap: 6, paddingVertical: space.xs }}
            >
              <View style={{ flexDirection: "row", justifyContent: "space-between", gap: space.sm }}>
                <Text variant="bodyStrong" style={{ flex: 1 }} numberOfLines={1}>{topicTitle(t.subject, t.topic)}</Text>
                <Tag label={subjectNames[t.subject]} />
              </View>
              <ProgressBar value={(t.accuracy_pct ?? 0) / 100} color={colors.red} />
              <Text variant="small" color={colors.slate}>{t.attempts ? `${t.correct} of ${t.attempts} right` : "Flashcards to practise"}</Text>
            </Pressable>
          ))}
        </Card>
      ) : (
        <Empty icon="analytics-outline" title="No weak spots yet" body="Answer some questions and the topics that need work show up here." action="Practise now" onAction={() => router.push("/practise")} />
      )}

      {profile?.first_exam_date ? (
        <Card tone="soft" style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center", borderWidth: 0 }}>
          <Text variant="bodyStrong">First exam in</Text>
          <Text variant="title">{daysUntil(profile.first_exam_date)} days</Text>
        </Card>
      ) : null}
    </Screen>
  );
}
