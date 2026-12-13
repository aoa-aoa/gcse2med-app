import { router } from "expo-router";
import { useState } from "react";
import { View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Banner, Card, Chip, Divider, Empty, Screen, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { supabase } from "@/lib/supabase";
import { useData } from "@/lib/useData";
import { colors, space } from "@/theme";

const METRICS = [
  { id: "questions", label: "Questions", unit: "answered" },
  { id: "cards", label: "Flashcards", unit: "reviewed" },
  { id: "growth", label: "Topics", unit: "topics practised" },
] as const;

export default function Leaderboard() {
  const { profile } = useAuth();
  const [metric, setMetric] = useState<(typeof METRICS)[number]["id"]>("questions");
  const { data } = useData(async () => {
    const { data: rows } = await supabase.rpc("leaderboard_week", { p_metric: metric, p_limit: 30 });
    return (rows ?? []) as { rank: number; username: string; value: number; is_me: boolean }[];
  }, [metric]);
  const unit = METRICS.find((m) => m.id === metric)!.unit;

  return (
    <Screen edges={["top", "bottom"]}>
      <Header title="This week" />
      <Text variant="body" color={colors.slate}>Resets every Monday. Based on effort, not grades.</Text>
      {!profile?.username ? <Banner tone="amber" text="Pick a username in Settings to appear here." /> : profile.leaderboard_opt_out ? <Banner tone="blue" text="You've hidden yourself from leaderboards. Change it in Settings." /> : null}
      <View style={{ flexDirection: "row", gap: space.xs }}>
        {METRICS.map((m) => <Chip key={m.id} label={m.label} selected={m.id === metric} onPress={() => setMetric(m.id)} />)}
      </View>
      {data && !data.length ? (
        <Empty icon="trophy-outline" title="Nobody yet this week" body="Practise now and you'll be first." action="Practise" onAction={() => router.push("/practise")} />
      ) : (
        <Card>
          {(data ?? []).map((r, i) => (
            <View key={`${r.username}-${i}`}>
              {i ? <Divider /> : null}
              <View style={{ flexDirection: "row", alignItems: "center", gap: space.sm, paddingVertical: space.sm, backgroundColor: r.is_me ? colors.highlight : undefined, marginHorizontal: -space.sm, paddingHorizontal: space.sm, borderRadius: 12 }}>
                <Text variant="heading" style={{ width: 32 }} align="center">{r.rank}</Text>
                <Text variant={r.is_me ? "bodyStrong" : "body"} style={{ flex: 1 }}>{r.username}{r.is_me ? " (you)" : ""}</Text>
                <Text variant="bodyStrong">{r.value}</Text>
                <Text variant="caption" color={colors.slate}>{unit}</Text>
              </View>
            </View>
          ))}
        </Card>
      )}
    </Screen>
  );
}
