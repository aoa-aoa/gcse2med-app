import { router, useLocalSearchParams } from "expo-router";
import { useMemo, useRef, useState } from "react";
import { nowMs } from "@/lib/dates";
import { View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { QuestionView, type QuestionResult } from "@/components/QuestionView";
import { SessionDone } from "@/components/SessionDone";
import { Card, Divider, ProgressBar, Row, Screen, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { questionBank, questionsFor, shuffle, type Question, type QuestionSubject } from "@/lib/content";
import { addUsage, FREE_LIMITS, recordQuestion, recordSession, usageToday } from "@/lib/progress";
import { subjectNames } from "@/lib/types";
import { useData } from "@/lib/useData";
import { supabase } from "@/lib/supabase";
import { colors } from "@/theme";

const ROUND = 10;

export default function QuestionSession() {
  const params = useLocalSearchParams<{ subject: QuestionSubject; topic?: string; ids?: string }>();
  const subject = (["maths", "biology", "chemistry", "physics"].includes(params.subject) ? params.subject : "maths") as QuestionSubject;
  const { session, profile, fullAccess } = useAuth();
  const all = useMemo(() => questionsFor(subject, profile), [subject, profile]);
  const { data: topicStats } = useData(async () => {
    const { data } = await supabase.from("topic_status").select("topic,status,accuracy_pct,attempts").eq("user_id", session!.user.id).eq("subject", subject);
    return new Map((data ?? []).map((t) => [t.topic as string, t]));
  }, [subject]);

  const fromIds = params.ids ? all.filter((q) => params.ids!.split(",").includes(q.id)) : null;
  const [deck, setDeck] = useState<Question[] | null>(fromIds?.length ? fromIds : params.topic ? pick(params.topic) : null);
  const [i, setI] = useState(0);
  const [results, setResults] = useState<QuestionResult[]>([]);
  const [finished, setFinished] = useState(false);
  const started = useRef(nowMs());
  const topicName = useRef<string | undefined>(params.topic || undefined);

  function pick(topic?: string) {
    const pool = topic ? all.filter((q) => q.topic === topic) : all;
    const order = { Easy: 0, Medium: 1, Hard: 2 } as const;
    return shuffle(pool).slice(0, ROUND).sort((a, b) => (topic ? order[a.level] - order[b.level] : 0));
  }

  function start(topic?: string) {
    topicName.current = topic;
    setDeck(pick(topic));
    setI(0);
    setResults([]);
    setFinished(false);
    started.current = nowMs();
  }

  async function done(r: QuestionResult) {
    const q = deck![i];
    if (session) recordQuestion(session.user.id, subject, q.id, q.topic, r.correct, r.confident, r.mistake);
    addUsage("questions");
    const all2 = [...results, r];
    setResults(all2);
    const limitHit = !fullAccess && usageToday().questions >= FREE_LIMITS.questions;
    if (i + 1 >= deck!.length || limitHit) {
      if (session) recordSession(session.user.id, "questions", subject, all2.length, all2.filter((x) => x.correct).length, (nowMs() - started.current) / 1000, topicName.current);
      if (limitHit && i + 1 < deck!.length) router.push("/plans");
      setFinished(true);
    } else setI(i + 1);
  }

  if (!deck) {
    const topics = questionBank(subject).topics.filter((t) => all.some((q) => q.topic === t));
    return (
      <Screen edges={["top", "bottom"]}>
        <Header title={`${subjectNames[subject]} questions`} />
        <Card onPress={() => start()}>
          <Row icon="shuffle-outline" title="Mixed round" subtitle={`${ROUND} questions across every topic`} />
        </Card>
        <Text variant="heading">Pick a topic</Text>
        <Card>
          {topics.map((t, idx) => {
            const s = topicStats?.get(t);
            const label = s?.status === "weak" ? "Weak spot" : s?.status === "secure" ? "Secure" : s?.attempts ? "Getting there" : "Not started";
            return (
              <View key={t}>
                {idx ? <Divider /> : null}
                <Row title={t} subtitle={`${all.filter((q) => q.topic === t).length} questions · ${label}`} tint={s?.status === "weak" ? colors.red : colors.ink} onPress={() => start(t)} />
              </View>
            );
          })}
        </Card>
      </Screen>
    );
  }

  if (finished || !deck.length) {
    const right = results.filter((r) => r.correct).length;
    const sureWrong = results.filter((r) => !r.correct && r.confident).length;
    const lines = deck.length
      ? [
          sureWrong ? `${sureWrong} you were sure about but got wrong. Those come back first in your mistake bank.` : "No sure-but-wrong answers. Nice.",
          results.length - right ? `${results.length - right} wrong answers are in your mistake bank to fix.` : "Nothing to fix from this round.",
        ]
      : ["No questions here for your tier yet. Try another topic."];
    return <SessionDone right={right} total={Math.max(1, results.length)} lines={lines} onAgain={deck.length ? () => start(topicName.current) : undefined} onClose={() => router.back()} />;
  }

  return (
    <Screen edges={["top", "bottom"]}>
      <Header title={subjectNames[subject]} right={<Text variant="caption" color={colors.slate}>{i + 1}/{deck.length}</Text>} />
      <ProgressBar value={(i + 1) / deck.length} />
      <QuestionView key={deck[i].id} q={deck[i]} onDone={done} />
    </Screen>
  );
}
