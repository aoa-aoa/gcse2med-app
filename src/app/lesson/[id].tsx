import { router, useLocalSearchParams } from "expo-router";
import * as WebBrowser from "expo-web-browser";
import { View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { openMeeting } from "@/components/LessonCard";
import { Banner, Button, Card, Divider, Loading, Row, Screen, Tag, Text } from "@/components/ui";
import { formatLongDay, formatTime, fromNow } from "@/lib/dates";
import { SITE_URL, supabase } from "@/lib/supabase";
import type { Assignment, Lesson } from "@/lib/types";
import { useData } from "@/lib/useData";
import { colors, space } from "@/theme";

export default function LessonDetail() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { data } = useData(async () => {
    const { data: l } = await supabase.from("lessons").select("*, classes(name, meeting_url)").eq("id", id).single();
    const { data: work } = l ? await supabase.from("assignments").select("id,title,due_at,kind").eq("lesson_id", id).eq("archived", false) : { data: [] };
    return { l: l as (Lesson & { classes: { name: string; meeting_url: string | null } | null }) | null, work: (work ?? []) as Assignment[] };
  }, [id]);
  if (!data) return <Loading />;
  const l = data.l;
  if (!l) return <Screen edges={["top", "bottom"]}><Header title="Lesson" /><Banner tone="red" text="This lesson isn't available." /></Screen>;
  const url = l.meeting_url ?? l.classes?.meeting_url;
  const cancelled = l.status === "cancelled";
  const past = new Date(l.ends_at) < new Date();
  return (
    <Screen edges={["top", "bottom"]}>
      <Header title="Lesson" />
      <View style={{ gap: space.xs }}>
        <Text variant="title">{formatLongDay(l.starts_at)}</Text>
        <Text variant="body">{formatTime(l.starts_at)} to {formatTime(l.ends_at)}{!past && !cancelled ? `, ${fromNow(l.starts_at)}` : ""}</Text>
        <View style={{ flexDirection: "row", gap: space.xs }}>
          <Tag label={l.classes?.name ?? "Lesson"} tone="blue" />
          {cancelled ? <Tag label="Cancelled" tone="red" /> : past ? <Tag label="Finished" /> : null}
        </View>
      </View>
      {cancelled ? <Banner tone="red" text="This lesson is cancelled. Your tutor will message you about a new time." /> : null}
      {l.title || l.topic || l.notes ? (
        <Card>
          {l.title ? <Text variant="heading">{l.title}</Text> : null}
          {l.topic ? <Text variant="body">Topic: {l.topic}</Text> : null}
          {l.notes ? <Text variant="body" color={colors.slate}>{l.notes}</Text> : null}
        </Card>
      ) : null}
      {url && !cancelled && !past ? <Button label="Join on Teams" icon="videocam-outline" onPress={() => openMeeting(url)} /> : null}
      {!cancelled && !past ? (
        <Button label="Add to calendar" tone="secondary" icon="calendar-outline" onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/account/lessons/${l.id}/calendar`)} />
      ) : null}
      {data.work.length ? (
        <Card>
          <Text variant="heading">Work for this lesson</Text>
          {data.work.map((w, i) => (
            <View key={w.id}>
              {i ? <Divider /> : null}
              <Row icon="document-text-outline" title={w.title} onPress={() => router.push({ pathname: "/work/[id]", params: { id: w.id } })} />
            </View>
          ))}
        </Card>
      ) : null}
    </Screen>
  );
}
