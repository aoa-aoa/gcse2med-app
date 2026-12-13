import * as WebBrowser from "expo-web-browser";
import { Linking, Platform, View } from "react-native";
import { formatTime, fromNow, nowMs, relativeDay } from "@/lib/dates";
import type { Tuition } from "@/lib/types";
import { colors, space } from "@/theme";
import { Button, Card, Text } from "./ui";

export function openMeeting(url: string) {
  // Teams links open the Teams app if installed, otherwise the browser.
  if (Platform.OS === "web") return WebBrowser.openBrowserAsync(url);
  return Linking.openURL(url).catch(() => WebBrowser.openBrowserAsync(url));
}

export function NextLessonCard({ lesson, label = "NEXT LESSON" }: { lesson: NonNullable<Tuition["next_lesson"]>; label?: string }) {
  const untilStart = new Date(lesson.starts_at).getTime() - nowMs();
  const soon = untilStart < 15 * 60_000;
  const started = untilStart <= 0;
  return (
    <Card tone="ink" style={{ padding: space.lg }}>
      <Text variant="caption" color={colors.highlight}>{label}</Text>
      <Text variant="title" color={colors.white}>{relativeDay(lesson.starts_at)}, {formatTime(lesson.starts_at)}</Text>
      <Text variant="body" color={colors.onInkMuted}>
        {[lesson.class_name, lesson.title, lesson.topic].filter(Boolean).join(" · ")}
      </Text>
      <Text variant="small" color={colors.onInkMuted}>{started ? "On now" : `Starts ${fromNow(lesson.starts_at)}`} · ends {formatTime(lesson.ends_at)}</Text>
      {lesson.meeting_url ? (
        <View style={{ marginTop: space.xs }}>
          <Button label={soon ? "Join on Teams now" : "Teams link"} tone={soon ? "highlight" : "onInk"} icon="videocam-outline" onPress={() => openMeeting(lesson.meeting_url!)} />
        </View>
      ) : null}
    </Card>
  );
}
