import { router } from "expo-router";
import * as WebBrowser from "expo-web-browser";
import { RefreshControl, View } from "react-native";
import { NextLessonCard } from "@/components/LessonCard";
import { Button, Card, Divider, Empty, Row, Screen, SectionTitle, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { formatDay, formatMark, formatTime, relativeDay } from "@/lib/dates";
import { SITE_URL, supabase } from "@/lib/supabase";
import type { Assignment, Lesson, Submission, Thread } from "@/lib/types";
import { subjectNames } from "@/lib/types";
import { useData } from "@/lib/useData";
import { colors } from "@/theme";

export default function Lessons() {
  const { session, profile, tuition, refresh } = useAuth();
  const staff = profile?.role !== "student";
  const tutorsOf = (classId: string) => {
    const names = tuition?.classes.find((c) => c.id === classId)?.tutors.map((x) => x.name?.split(/\s+/)[0]).filter(Boolean) ?? [];
    return names.length ? names.join(" & ") : null;
  };
  const { data, reload, refreshing } = useData(async () => {
    const uid = session!.user.id;
    const [lessons, threads, assignments, subs] = await Promise.all([
      supabase.from("lessons").select("*, classes(name)").gte("ends_at", new Date().toISOString()).order("starts_at").limit(12),
      supabase.rpc("my_threads"),
      staff ? Promise.resolve({ data: [] }) : supabase.from("assignments").select("*").eq("archived", false).order("created_at", { ascending: false }).limit(30),
      staff ? Promise.resolve({ data: [] }) : supabase.from("submissions").select("*").eq("student_id", uid),
    ]);
    return {
      lessons: (lessons.data ?? []) as (Lesson & { classes: { name: string } | null })[],
      threads: (threads.data ?? []) as Thread[],
      assignments: (assignments.data ?? []) as Assignment[],
      subs: new Map(((subs.data ?? []) as Submission[]).map((s) => [s.assignment_id, s])),
    };
  });

  const onRefresh = () => { reload(); refresh(); };
  const todo = (data?.assignments ?? []).filter((a) => !data?.subs.get(a.id));
  const marked = (data?.assignments ?? []).filter((a) => data?.subs.get(a.id)?.status === "marked").slice(0, 5);
  const handed = (data?.assignments ?? []).filter((a) => data?.subs.get(a.id)?.status === "submitted");

  return (
    <Screen refreshControl={<RefreshControl refreshing={refreshing} onRefresh={onRefresh} tintColor={colors.blue} />}>
      <Text variant="title">{staff ? "Your classes" : "Lessons"}</Text>
      {staff ? (
        <Card tone="soft" style={{ borderWidth: 0 }}>
          <Text variant="body">Reply to students here. Scheduling, setting work and the gradebook are in the tutor portal on the website.</Text>
          <Button label="Open tutor portal" tone="secondary" icon="open-outline" compact onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/tutor`)} />
        </Card>
      ) : tuition?.next_lesson ? (
        <NextLessonCard lesson={tuition.next_lesson} />
      ) : (
        <Empty icon="calendar-outline" title="No lesson booked yet" body="When your tutor adds your next lesson, it shows here and you get a notification." />
      )}

      <SectionTitle title="Messages" />
      <Card>
        {(data?.threads ?? []).filter((t) => staff ? t.kind === "direct" : true).map((t, i) => (
          <View key={t.id}>
            {i ? <Divider /> : null}
            <Row
              icon={t.kind === "announcements" ? "megaphone-outline" : "chatbubbles-outline"}
              tint={t.kind === "announcements" ? colors.amber : colors.blue}
              title={t.kind === "announcements" ? `${t.class_name}: announcements` : staff ? `${(t as Thread & { student_name?: string }).student_name ?? "Student"} · ${t.class_name}` : `${tutorsOf(t.class_id) ?? "Your tutor"} · ${t.class_name}`}
              subtitle={t.last_message ?? (staff ? "No messages yet" : t.kind === "announcements" ? "News from your tutor" : "Ask anything, send photos of your work")}
              right={Number(t.unread) ? <Tag label={`${t.unread} new`} tone="red" /> : undefined}
              onPress={() => router.push({ pathname: "/thread/[id]", params: { id: t.id } })}
            />
          </View>
        ))}
        {!data?.threads.length ? <Text variant="small" color={colors.slate}>No conversations yet.</Text> : null}
      </Card>

      {!staff ? (
        <>
          <SectionTitle title="Work to hand in" />
          {todo.length ? (
            <Card>
              {todo.map((a, i) => (
                <View key={a.id}>
                  {i ? <Divider /> : null}
                  <Row
                    icon="document-text-outline"
                    title={a.title}
                    subtitle={a.due_at ? `Due ${relativeDay(a.due_at)}, ${formatTime(a.due_at)}` : "No due date"}
                    right={a.due_at && new Date(a.due_at) < new Date() ? <Tag label="Overdue" tone="red" /> : <Tag label="To do" tone="amber" />}
                    onPress={() => router.push({ pathname: "/work/[id]", params: { id: a.id } })}
                  />
                </View>
              ))}
            </Card>
          ) : (
            <Text variant="small" color={colors.slate}>Nothing to hand in right now.</Text>
          )}
          {handed.length || marked.length ? <SectionTitle title="Handed in and marked" /> : null}
          {handed.length || marked.length ? (
            <Card>
              {[...handed, ...marked].map((a, i) => {
                const s = data!.subs.get(a.id)!;
                return (
                  <View key={a.id}>
                    {i ? <Divider /> : null}
                    <Row
                      icon={s.status === "marked" ? "ribbon-outline" : "cloud-done-outline"}
                      tint={s.status === "marked" ? colors.green : colors.blue}
                      title={a.title}
                      subtitle={s.status === "marked" ? "Marked. Tap for feedback" : `Handed in ${s.submitted_at ? formatDay(s.submitted_at) : ""}`}
                      right={s.status === "marked" ? <Tag label={formatMark(s.mark, a.max_mark) ?? "Marked"} tone="green" /> : undefined}
                      onPress={() => router.push({ pathname: "/work/[id]", params: { id: a.id } })}
                    />
                  </View>
                );
              })}
            </Card>
          ) : null}
        </>
      ) : null}

      <SectionTitle title="Coming up" />
      <Card>
        {(data?.lessons ?? []).map((l, i) => (
          <View key={l.id}>
            {i ? <Divider /> : null}
            <Row
              icon={l.status === "cancelled" ? "close-circle-outline" : "calendar-outline"}
              tint={l.status === "cancelled" ? colors.red : colors.ink}
              title={`${relativeDay(l.starts_at)}, ${formatTime(l.starts_at)}`}
              subtitle={[l.classes?.name, l.title, l.status === "cancelled" ? "Cancelled" : null].filter(Boolean).join(" · ")}
              onPress={() => router.push({ pathname: "/lesson/[id]", params: { id: l.id } })}
            />
          </View>
        ))}
        {!data?.lessons.length ? <Text variant="small" color={colors.slate}>No lessons booked.</Text> : null}
      </Card>
      {!staff && tuition?.classes.length ? (
        <Text variant="small" color={colors.slate}>{tuition.classes.map((c) => `${c.name} (${subjectNames[c.subject]})`).join(" · ")}</Text>
      ) : null}
    </Screen>
  );
}
