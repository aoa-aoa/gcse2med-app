import { router } from "expo-router";
import { RefreshControl, View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Card, Divider, Empty, Row, Screen, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { questionBank, type QuestionSubject } from "@/lib/content";
import { relativeDay } from "@/lib/dates";
import { supabase } from "@/lib/supabase";
import { mistakeNames, subjectNames, type MistakeType } from "@/lib/types";
import { useData } from "@/lib/useData";
import { colors } from "@/theme";

type Wrong = { question_id: string; subject: QuestionSubject; topic: string; confident: boolean | null; mistake_type: MistakeType | null; answered_at: string };

/** Questions whose latest answer was wrong. Sure-but-wrong ones first. */
export default function Mistakes() {
  const { session } = useAuth();
  const { data, reload, refreshing } = useData(async () => {
    const { data: rows } = await supabase
      .from("question_attempts")
      .select("question_id,subject,topic,correct,confident,mistake_type,answered_at")
      .eq("user_id", session!.user.id)
      .order("answered_at", { ascending: false })
      .limit(500);
    const latest = new Map<string, Wrong & { correct: boolean }>();
    for (const r of rows ?? []) if (!latest.has(r.question_id)) latest.set(r.question_id, r as Wrong & { correct: boolean });
    return [...latest.values()].filter((r) => !r.correct && r.subject !== ("english" as string)).sort((a, b) => Number(!!b.confident) - Number(!!a.confident));
  });
  const list = data ?? [];
  const bySubject = new Map<QuestionSubject, Wrong[]>();
  for (const w of list) bySubject.set(w.subject, [...(bySubject.get(w.subject) ?? []), w]);
  const text = (w: Wrong) => questionBank(w.subject).questions.find((q) => q.id === w.question_id)?.question;

  return (
    <Screen edges={["top", "bottom"]} refreshControl={<RefreshControl refreshing={refreshing} onRefresh={reload} tintColor={colors.blue} />}>
      <Header title="Mistake bank" />
      <Text variant="body" color={colors.slate}>Every question you got wrong stays here until you get it right. Ones you were sure about come first.</Text>
      {!list.length ? <Empty icon="checkmark-done-outline" title="Nothing to fix" body="Wrong answers from your practice land here, ready to try again." /> : null}
      {[...bySubject.entries()].map(([subject, items]) => (
        <Card key={subject}>
          <View style={{ flexDirection: "row", justifyContent: "space-between", alignItems: "center" }}>
            <Text variant="heading">{subjectNames[subject]}</Text>
            <Tag label={`${items.length} to fix`} tone="red" />
          </View>
          {items.slice(0, 6).map((w, i) => (
            <View key={w.question_id}>
              {i ? <Divider /> : null}
              <Row
                title={text(w) ?? w.topic}
                subtitle={[w.topic, w.mistake_type ? mistakeNames[w.mistake_type] : null, w.confident ? "You were sure" : null, relativeDay(w.answered_at)].filter(Boolean).join(" · ")}
              />
            </View>
          ))}
          <Row
            icon="refresh-outline"
            tint={colors.blue}
            title={`Fix ${Math.min(items.length, 10)} now`}
            onPress={() => router.push({ pathname: "/questions/[subject]", params: { subject, ids: items.slice(0, 10).map((w) => w.question_id).join(",") } })}
          />
        </Card>
      ))}
    </Screen>
  );
}
