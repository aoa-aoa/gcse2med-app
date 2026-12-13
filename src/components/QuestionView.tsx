import { Ionicons } from "@expo/vector-icons";
import { useState } from "react";
import { Pressable, TextInput, View } from "react-native";
import { SvgXml } from "react-native-svg";
import { answerText, choiceCorrect, numericCorrect, type Question } from "@/lib/content";
import type { MistakeType } from "@/lib/types";
import { mistakeNames } from "@/lib/types";
import { colors, radius, space, type } from "@/theme";
import { Button, Card, Chip, Tag, Text, styles as ui } from "./ui";

export type QuestionResult = { correct: boolean; confident: boolean | null; mistake: MistakeType | null };

/**
 * One exam-style question. Before checking, the student says how sure they
 * are (the "sure but wrong" answers come back first). If they get it wrong,
 * they say why: didn't know it, exam technique, or a careless slip.
 */
export function QuestionView({ q, onDone, askWhy = true }: { q: Question; onDone: (r: QuestionResult) => void; askWhy?: boolean }) {
  const [picked, setPicked] = useState<number[]>([]);
  const [typed, setTyped] = useState("");
  const [confident, setConfident] = useState<boolean | null>(null);
  const [checked, setChecked] = useState<boolean | null>(null);
  const [mistake, setMistake] = useState<MistakeType | null>(null);

  const ready = q.kind === "numeric" ? typed.trim().length > 0 : picked.length > 0;

  function toggle(i: number) {
    if (checked !== null) return;
    if (q.kind === "multi") setPicked((p) => (p.includes(i) ? p.filter((x) => x !== i) : [...p, i]));
    else setPicked([i]);
  }

  function check() {
    const ok = q.kind === "numeric" ? numericCorrect(typed, q) : choiceCorrect(q, picked);
    setChecked(ok);
    if (ok || !askWhy) {
      // Correct answers need no reason; hand back straight away on "Next".
    }
  }

  const answerIdx = Array.isArray(q.answer) ? q.answer : [q.answer];

  return (
    <View style={{ gap: space.md }}>
      <View style={{ flexDirection: "row", gap: space.xs, flexWrap: "wrap" }}>
        <Tag label={q.topic} tone="blue" />
        <Tag label={q.level} />
        {q.kind === "multi" ? <Tag label="Pick all that apply" tone="amber" /> : null}
      </View>
      <Text variant="heading" selectable>{q.question}</Text>
      {q.diagram ? (
        <View style={{ alignItems: "center", backgroundColor: colors.card, borderRadius: radius.md, borderWidth: 1, borderColor: colors.mist, padding: space.sm }}>
          <SvgXml xml={q.diagram} width="100%" height={240} />
        </View>
      ) : null}

      {q.kind === "numeric" ? (
        <View style={{ flexDirection: "row", alignItems: "center", gap: space.xs }}>
          {q.prefix ? <Text variant="heading">{q.prefix}</Text> : null}
          <TextInput
            value={typed}
            onChangeText={setTyped}
            editable={checked === null}
            keyboardType={q.fractions ? "default" : "decimal-pad"}
            placeholder={q.fractions ? "e.g. 0.5 or 1/2" : "Your answer"}
            placeholderTextColor={colors.slate}
            accessibilityLabel="Your answer"
            style={[ui.input, { flex: 1, ...type.heading }, checked !== null && { borderColor: checked ? colors.green : colors.red }]}
          />
          {q.unit ? <Text variant="heading">{q.unit}</Text> : null}
        </View>
      ) : (
        <View style={{ gap: space.xs }}>
          {(q.options ?? []).map((o, i) => {
            const isPicked = picked.includes(i);
            const isAnswer = answerIdx.includes(i);
            const showRight = checked !== null && isAnswer;
            const showWrong = checked !== null && isPicked && !isAnswer;
            return (
              <Pressable
                key={i}
                onPress={() => toggle(i)}
                accessibilityRole={q.kind === "multi" ? "checkbox" : "radio"}
                accessibilityState={{ checked: isPicked, disabled: checked !== null }}
                style={({ pressed }) => [
                  ui.option,
                  isPicked && ui.optionOn,
                  showRight && { borderColor: colors.green, backgroundColor: colors.greenSoft },
                  showWrong && { borderColor: colors.red, backgroundColor: colors.redSoft },
                  pressed && checked === null && ui.pressed,
                ]}
              >
                <Text variant="bodyStrong" color={colors.slate} style={{ width: 22 }}>{String.fromCharCode(65 + i)}</Text>
                <Text variant="body" style={{ flex: 1 }}>{o}</Text>
                {showRight ? <Ionicons name="checkmark-circle" size={22} color={colors.green} /> : showWrong ? <Ionicons name="close-circle" size={22} color={colors.red} /> : null}
              </Pressable>
            );
          })}
        </View>
      )}

      {checked === null ? (
        <View style={{ gap: space.sm }}>
          <Text variant="small" color={colors.slate}>How sure are you?</Text>
          <View style={{ flexDirection: "row", gap: space.xs }}>
            <Chip label="Sure" icon="shield-checkmark-outline" selected={confident === true} onPress={() => setConfident(true)} />
            <Chip label="Not sure" icon="help-circle-outline" selected={confident === false} onPress={() => setConfident(false)} />
          </View>
          <Button label="Check answer" onPress={check} disabled={!ready} />
        </View>
      ) : (
        <Card tone={checked ? "soft" : "highlight"} style={{ borderWidth: 0 }}>
          <Text variant="heading" color={checked ? colors.green : colors.ink}>
            {checked ? (confident === false ? "Right, and now you know you know it." : "Right.") : confident ? "Sure but wrong. This one comes back first." : "Not this time."}
          </Text>
          {!checked ? <Text variant="bodyStrong">Answer: {answerText(q)}</Text> : null}
          {q.explanation ? <Text variant="body" selectable>{q.explanation}</Text> : null}
          {!checked && askWhy ? (
            <View style={{ gap: space.xs, marginTop: space.xs }}>
              <Text variant="small" color={colors.slate}>What went wrong?</Text>
              <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
                {(Object.keys(mistakeNames) as MistakeType[]).map((m) => (
                  <Chip key={m} label={mistakeNames[m]} selected={mistake === m} onPress={() => setMistake(m)} />
                ))}
              </View>
            </View>
          ) : null}
          <Button label="Next" onPress={() => onDone({ correct: !!checked, confident, mistake })} style={{ marginTop: space.xs }} />
        </Card>
      )}
    </View>
  );
}
