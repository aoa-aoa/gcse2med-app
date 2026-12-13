import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import { Pressable, RefreshControl, View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Button, Card, Divider, Empty, Screen, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { fromNow } from "@/lib/dates";
import { routeFor } from "@/lib/push";
import { supabase } from "@/lib/supabase";
import type { NotificationRow } from "@/lib/types";
import { useData } from "@/lib/useData";
import { colors, space } from "@/theme";

const ICON: Record<string, React.ComponentProps<typeof Ionicons>["name"]> = {
  lesson_scheduled: "calendar-outline",
  lesson_changed: "swap-horizontal-outline",
  lesson_cancelled: "close-circle-outline",
  lesson_reminder: "alarm-outline",
  message: "chatbubble-outline",
  announcement: "megaphone-outline",
  assignment_set: "document-text-outline",
  student_joined: "person-add-outline",
  joined_class: "school-outline",
  work_marked: "ribbon-outline",
  work_submitted: "cloud-done-outline",
};

export default function Notifications() {
  const { session, refresh } = useAuth();
  const { data, reload, refreshing, setData } = useData(async () => {
    const { data: rows } = await supabase.from("notifications").select("*").eq("user_id", session!.user.id).order("created_at", { ascending: false }).limit(60);
    return (rows ?? []) as NotificationRow[];
  });

  async function open(n: NotificationRow) {
    if (!n.read_at) {
      await supabase.from("notifications").update({ read_at: new Date().toISOString() }).eq("id", n.id);
      refresh();
    }
    const href = routeFor(n.data);
    if (href) router.push(href as never);
  }

  async function readAll() {
    await supabase.from("notifications").update({ read_at: new Date().toISOString() }).eq("user_id", session!.user.id).is("read_at", null);
    setData((d) => d?.map((n) => ({ ...n, read_at: n.read_at ?? new Date().toISOString() })) ?? null);
    refresh();
  }

  const unread = (data ?? []).some((n) => !n.read_at);
  return (
    <Screen edges={["top", "bottom"]} refreshControl={<RefreshControl refreshing={refreshing} onRefresh={reload} tintColor={colors.blue} />}>
      <Header title="Notifications" right={unread ? <Button label="Mark all read" tone="ghost" compact onPress={readAll} /> : undefined} />
      {data && !data.length ? <Empty icon="notifications-outline" title="Nothing yet" body="Lesson times, messages and marks from your tutor show up here." /> : null}
      {data?.length ? (
        <Card>
          {data.map((n, i) => (
            <View key={n.id}>
              {i ? <Divider /> : null}
              <Pressable onPress={() => open(n)} accessibilityRole="button" style={({ pressed }) => [{ flexDirection: "row", gap: space.sm, paddingVertical: space.sm }, pressed && { opacity: 0.7 }]}>
                <View style={{ width: 40, height: 40, borderRadius: 12, backgroundColor: n.read_at ? colors.paper : colors.blueSoft, alignItems: "center", justifyContent: "center" }}>
                  <Ionicons name={ICON[n.kind] ?? "notifications-outline"} size={20} color={n.read_at ? colors.slate : colors.blue} />
                </View>
                <View style={{ flex: 1, gap: 2 }}>
                  <Text variant={n.read_at ? "body" : "bodyStrong"}>{n.title}</Text>
                  {n.body ? <Text variant="small" color={colors.slate} numberOfLines={2}>{n.body}</Text> : null}
                  <Text variant="caption" color={colors.slate}>{fromNow(n.created_at)}</Text>
                </View>
                {!n.read_at ? <View style={{ width: 10, height: 10, borderRadius: 5, backgroundColor: colors.blue, marginTop: 6 }} /> : null}
              </Pressable>
            </View>
          ))}
        </Card>
      ) : null}
    </Screen>
  );
}
