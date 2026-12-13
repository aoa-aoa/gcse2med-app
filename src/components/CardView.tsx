import { useMemo, useState } from "react";
import { Pressable, TextInput, View } from "react-native";
import { gapCorrect, shuffle, type Card } from "@/lib/content";
import { colors, radius, space, type } from "@/theme";
import { Button, Card as Panel, Text, styles as ui } from "./ui";

/**
 * One flashcard, in the four styles the website uses: flip, fill the gaps,
 * multiple choice and match up. Calls onDone(correct) once answered.
 */
export function CardView({ card, onDone }: { card: Card; onDone: (correct: boolean) => void }) {
  switch (card.kind) {
    case "flip": return <Flip card={card} onDone={onDone} />;
    case "gap": return <Gap card={card} onDone={onDone} />;
    case "mcq": return <Mcq card={card} onDone={onDone} />;
    default: return <Match card={card} onDone={onDone} />;
  }
}

function Face({ label, children, tone = "white" }: { label: string; children: React.ReactNode; tone?: "white" | "ink" }) {
  return (
    <Panel tone={tone} style={{ minHeight: 220, justifyContent: "center", padding: space.xl }}>
      <Text variant="caption" color={tone === "ink" ? colors.highlight : colors.slate}>{label}</Text>
      {children}
    </Panel>
  );
}

function Flip({ card, onDone }: { card: Extract<Card, { kind: "flip" }>; onDone: (c: boolean) => void }) {
  const [shown, setShown] = useState(false);
  return (
    <View style={{ gap: space.md }}>
      <Face label="QUESTION"><Text variant="heading" selectable>{card.front}</Text></Face>
      {shown ? (
        <>
          <Face label="ANSWER" tone="ink"><Text variant="body" color={colors.white} selectable>{card.back}</Text></Face>
          <Text variant="small" color={colors.slate} align="center">Be honest: did you have it?</Text>
          <View style={{ flexDirection: "row", gap: space.sm }}>
            <Button label="Not yet" tone="secondary" icon="close" onPress={() => onDone(false)} style={{ flex: 1 }} />
            <Button label="Got it" icon="checkmark" onPress={() => onDone(true)} style={{ flex: 1 }} />
          </View>
        </>
      ) : (
        <Button label="Show answer" onPress={() => setShown(true)} />
      )}
    </View>
  );
}

function Gap({ card, onDone }: { card: Extract<Card, { kind: "gap" }>; onDone: (c: boolean) => void }) {
  const parts = card.text.split("___");
  const [vals, setVals] = useState<string[]>(card.answers.map(() => ""));
  const [checked, setChecked] = useState<boolean[] | null>(null);
  const check = () => setChecked(card.answers.map((a, i) => gapCorrect(vals[i], a)));
  const allRight = checked?.every(Boolean) ?? false;
  return (
    <View style={{ gap: space.md }}>
      <Face label="FILL THE GAPS">
        <Text variant="heading">{parts.map((p, i) => (i < parts.length - 1 ? `${p}(${i + 1})` : p)).join("")}</Text>
      </Face>
      {card.answers.map((a, i) => (
        <View key={i} style={{ flexDirection: "row", alignItems: "center", gap: space.xs }}>
          <Text variant="bodyStrong" color={colors.slate} style={{ width: 28 }}>({i + 1})</Text>
          <TextInput
            value={vals[i]}
            onChangeText={(t) => setVals((v) => v.map((x, j) => (j === i ? t : x)))}
            editable={!checked}
            autoCapitalize="none"
            autoCorrect={false}
            accessibilityLabel={`Gap ${i + 1}`}
            style={[ui.input, { flex: 1, ...type.body }, checked && { borderColor: checked[i] ? colors.green : colors.red }]}
          />
        </View>
      ))}
      {checked ? (
        <Panel tone={allRight ? "soft" : "highlight"} style={{ borderWidth: 0 }}>
          <Text variant="heading" color={allRight ? colors.green : colors.ink}>{allRight ? "All right." : "Not quite."}</Text>
          {!allRight ? <Text variant="body">Answers: {card.answers.map((a, i) => `(${i + 1}) ${Array.isArray(a) ? a[0] : a}`).join("  ")}</Text> : null}
          <Button label="Next" onPress={() => onDone(allRight)} />
        </Panel>
      ) : (
        <Button label="Check" onPress={check} disabled={vals.every((v) => !v.trim())} />
      )}
    </View>
  );
}

function Mcq({ card, onDone }: { card: Extract<Card, { kind: "mcq" }>; onDone: (c: boolean) => void }) {
  const order = useMemo(() => shuffle(card.options.map((_, i) => i)), [card.id]); // eslint-disable-line react-hooks/exhaustive-deps
  const [pick, setPick] = useState<number | null>(null);
  const done = pick !== null;
  return (
    <View style={{ gap: space.md }}>
      <Face label="MULTIPLE CHOICE"><Text variant="heading">{card.question}</Text></Face>
      <View style={{ gap: space.xs }}>
        {order.map((i) => {
          const right = done && i === card.correct;
          const wrong = done && pick === i && i !== card.correct;
          return (
            <Pressable
              key={i}
              disabled={done}
              onPress={() => setPick(i)}
              accessibilityRole="radio"
              accessibilityState={{ checked: pick === i }}
              style={({ pressed }) => [ui.option, right && { borderColor: colors.green, backgroundColor: colors.greenSoft }, wrong && { borderColor: colors.red, backgroundColor: colors.redSoft }, pressed && ui.pressed]}
            >
              <Text variant="body" style={{ flex: 1 }}>{card.options[i]}</Text>
            </Pressable>
          );
        })}
      </View>
      {done ? (
        <Panel tone={pick === card.correct ? "soft" : "highlight"} style={{ borderWidth: 0 }}>
          <Text variant="heading" color={pick === card.correct ? colors.green : colors.ink}>{pick === card.correct ? "Right." : "Not this time."}</Text>
          {card.why ? <Text variant="body">{card.why}</Text> : null}
          <Button label="Next" onPress={() => onDone(pick === card.correct)} />
        </Panel>
      ) : null}
    </View>
  );
}

function Match({ card, onDone }: { card: Extract<Card, { kind: "match" }>; onDone: (c: boolean) => void }) {
  const rights = useMemo(() => shuffle(card.pairs.map((p) => p[1])), [card.id]); // eslint-disable-line react-hooks/exhaustive-deps
  const [choice, setChoice] = useState<(string | null)[]>(card.pairs.map(() => null));
  const [active, setActive] = useState(0);
  const [checked, setChecked] = useState(false);
  const right = card.pairs.map((p, i) => choice[i] === p[1]);
  const allRight = right.every(Boolean);
  return (
    <View style={{ gap: space.md }}>
      <Face label="MATCH UP"><Text variant="heading">{card.prompt}</Text></Face>
      {card.pairs.map(([left], i) => (
        <Pressable
          key={i}
          onPress={() => !checked && setActive(i)}
          accessibilityRole="button"
          accessibilityLabel={`${left}: ${choice[i] ?? "not matched"}`}
          style={[ui.option, active === i && !checked && ui.optionOn, checked && { borderColor: right[i] ? colors.green : colors.red }]}
        >
          <View style={{ flex: 1, gap: 2 }}>
            <Text variant="bodyStrong">{left}</Text>
            <Text variant="small" color={choice[i] ? colors.ink : colors.slate}>{choice[i] ?? "Tap, then choose below"}</Text>
            {checked && !right[i] ? <Text variant="small" color={colors.green}>{card.pairs[i][1]}</Text> : null}
          </View>
        </Pressable>
      ))}
      {!checked ? (
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
          {rights.map((r) => {
            const used = choice.includes(r);
            return (
              <Pressable
                key={r}
                onPress={() => {
                  const next = choice.map((c) => (c === r ? null : c));
                  next[active] = r;
                  setChoice(next);
                  const empty = next.findIndex((c) => c === null);
                  if (empty >= 0) setActive(empty);
                }}
                accessibilityRole="button"
                accessibilityLabel={r}
                accessibilityState={{ selected: used }}
                style={({ pressed }) => [ui.chip, { borderRadius: radius.md, maxWidth: "100%", paddingVertical: space.xs }, used && { opacity: 0.45 }, pressed && ui.pressed]}
              >
                <Text variant="small" style={{ flexShrink: 1 }}>{r}</Text>
              </Pressable>
            );
          })}
        </View>
      ) : null}
      {checked ? (
        <Panel tone={allRight ? "soft" : "highlight"} style={{ borderWidth: 0 }}>
          <Text variant="heading" color={allRight ? colors.green : colors.ink}>{allRight ? "All matched." : `${right.filter(Boolean).length} of ${right.length} right.`}</Text>
          <Button label="Next" onPress={() => onDone(allRight)} />
        </Panel>
      ) : (
        <Button label="Check matches" onPress={() => setChecked(true)} disabled={choice.some((c) => c === null)} />
      )}
    </View>
  );
}
