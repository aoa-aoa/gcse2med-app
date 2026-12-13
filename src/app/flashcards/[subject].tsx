import { router, useLocalSearchParams } from "expo-router";
import { useEffect, useMemo, useRef, useState } from "react";
import { nowMs } from "@/lib/dates";
import { View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { CardView } from "@/components/CardView";
import { SessionDone } from "@/components/SessionDone";
import { Card, Divider, Loading, ProgressBar, Row, Screen, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { boardOf, cardsFor, flashcardTopics, shuffle, type Card as FlashCard, type CardSubject } from "@/lib/content";
import { addUsage, FREE_LIMITS, loadCardStates, nextCardState, recordCard, recordSession, usageToday, type CardState } from "@/lib/progress";
import { subjectNames } from "@/lib/types";
import { colors, space } from "@/theme";

const ROUND = 15;

export default function FlashcardSession() {
  const params = useLocalSearchParams<{ subject: CardSubject; topic?: string; due?: string }>();
  const subject = (["biology", "chemistry", "physics"].includes(params.subject) ? params.subject : "chemistry") as CardSubject;
  const { session, profile, fullAccess } = useAuth();
  const [states, setStates] = useState<Map<string, CardState> | null>(null);
  const [mode, setMode] = useState<{ topic?: string; due?: boolean } | null>(params.topic ? { topic: params.topic } : params.due ? { due: true } : null);
  const [deck, setDeck] = useState<FlashCard[]>([]);
  const [i, setI] = useState(0);
  const [right, setRight] = useState(0);
  const [finished, setFinished] = useState(false);
  const started = useRef(0);

  useEffect(() => {
    loadCardStates(session!.user.id, subject)
      .catch(() => new Map<string, CardState>())
      .then((st) => {
        setStates(st);
        if (mode) build(mode, st);
      });
    // Load once per subject; later rounds are started by taps.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [subject]);

  const all = useMemo(() => cardsFor(subject, profile), [subject, profile]);
  const topics = flashcardTopics(subject, boardOf(profile));
  const dueCount = useMemo(() => (states ? all.filter((c) => { const s = states.get(c.id); return s && new Date(s.due_at) <= new Date(); }).length : 0), [all, states]);

  function build(m: { topic?: string; due?: boolean }, st = states) {
    if (!st) return;
    setMode(m);
    const now = new Date();
    const pool = m.topic ? all.filter((c) => c.topic === m.topic) : all;
    const due = pool.filter((c) => { const s = st.get(c.id); return s && new Date(s.due_at) <= now; });
    const fresh = shuffle(pool.filter((c) => !st.has(c.id)));
    const rest = shuffle(pool.filter((c) => st.has(c.id) && !due.includes(c)));
    const ordered = m.due ? [...shuffle(due), ...fresh] : [...shuffle(due), ...fresh, ...rest];
    setDeck(ordered.slice(0, ROUND));
    setI(0);
    setRight(0);
    setFinished(false);
    started.current = nowMs();
  }

  async function done(correct: boolean) {
    const card = deck[i];
    const next = nextCardState(states!.get(card.id), correct);
    states!.set(card.id, next);
    if (session) recordCard(session.user.id, subject, card.id, card.topic, next, correct);
    addUsage("cards");
    const r = right + (correct ? 1 : 0);
    setRight(r);
    const limitHit = !fullAccess && usageToday().cards >= FREE_LIMITS.cards;
    if (i + 1 >= deck.length || limitHit) {
      if (session) recordSession(session.user.id, "flashcards", subject, i + 1, r, (nowMs() - started.current) / 1000, mode?.topic);
      if (limitHit && i + 1 < deck.length) router.push("/plans");
      setFinished(true);
    } else setI(i + 1);
  }

  if (!states) return <Loading />;

  if (!mode) {
    return (
      <Screen edges={["top", "bottom"]}>
        <Header title={`${subjectNames[subject]} flashcards`} />
        <Card>
          <Row icon="shuffle-outline" title="Mixed round" subtitle={`${ROUND} cards from every topic`} onPress={() => build({})} />
          <Divider />
          <Row icon="time-outline" title="Due again" subtitle={dueCount ? `${dueCount} cards you're about to forget` : "Nothing due right now"} onPress={dueCount ? () => build({ due: true }) : undefined} />
        </Card>
        <Text variant="heading">Topics</Text>
        <Card>
          {topics.map((t, idx) => {
            const cards = all.filter((c) => c.topic === t.key);
            if (!cards.length) return null;
            const known = cards.filter((c) => (states.get(c.id)?.box ?? 0) >= 3).length;
            return (
              <View key={t.key}>
                {idx ? <Divider /> : null}
                <Row title={t.title} subtitle={`${t.section} · ${known} of ${cards.length} known`} onPress={() => build({ topic: t.key })} />
                <ProgressBar value={known / cards.length} height={4} />
              </View>
            );
          })}
        </Card>
      </Screen>
    );
  }

  if (finished || !deck.length) {
    return (
      <SessionDone
        right={right}
        total={Math.max(1, Math.min(deck.length, i + 1))}
        lines={deck.length ? ["Cards you missed come back tomorrow. Ones you knew come back in a few days.", "Your progress is saved to your account, so it shows on the website too."] : ["No cards here for your course yet. Try another topic."]}
        onAgain={deck.length ? () => build(mode) : undefined}
        onClose={() => router.back()}
      />
    );
  }

  const topicTitle = topics.find((t) => t.key === deck[i].topic)?.title ?? deck[i].topic;
  return (
    <Screen edges={["top", "bottom"]}>
      <Header title={subjectNames[subject]} right={<Text variant="caption" color={colors.slate}>{i + 1}/{deck.length}</Text>} />
      <ProgressBar value={(i + 1) / deck.length} />
      <View style={{ flexDirection: "row", gap: space.xs }}>
        <Tag label={topicTitle} tone="blue" />
        {deck[i].highYield ? <Tag label="High-yield" tone="highlight" /> : null}
      </View>
      <CardView key={deck[i].id} card={deck[i]} onDone={done} />
    </Screen>
  );
}
