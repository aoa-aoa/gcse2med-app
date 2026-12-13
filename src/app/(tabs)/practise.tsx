import { router } from "expo-router";
import { View } from "react-native";
import { Card, Divider, Row, Screen, SectionTitle, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { cardSubjects, questionSubjects } from "@/lib/content";
import { FREE_LIMITS, usageToday } from "@/lib/progress";
import { subjectNames, type SubjectId } from "@/lib/types";
import { colors, subjectColors } from "@/theme";

const ICONS: Record<string, "flask-outline" | "leaf-outline" | "planet-outline" | "calculator-outline"> = {
  chemistry: "flask-outline",
  biology: "leaf-outline",
  physics: "planet-outline",
  maths: "calculator-outline",
};

export default function Practise() {
  const { profile, fullAccess } = useAuth();
  const mine = (s: SubjectId) => !profile?.subjects?.length || profile.subjects.includes(s);
  const usage = usageToday();
  return (
    <Screen>
      <Text variant="title">Practise</Text>
      <Text variant="body" color={colors.slate}>Every answer updates your weak-spot map, here and on the website.</Text>
      {!fullAccess ? (
        <Card tone="soft" onPress={() => router.push("/plans")} style={{ borderWidth: 0 }}>
          <Text variant="bodyStrong">Free today: {Math.max(0, FREE_LIMITS.cards - usage.cards)} flashcards and {Math.max(0, FREE_LIMITS.questions - usage.questions)} questions left</Text>
          <Text variant="small" color={colors.slate}>Students with GCSE2MED lessons get everything. Tap to see plans.</Text>
        </Card>
      ) : null}

      <SectionTitle title="Flashcards" />
      <Card>
        {cardSubjects.filter(mine).map((s, i) => (
          <View key={s}>
            {i ? <Divider /> : null}
            <Row icon={ICONS[s]} tint={subjectColors[s]} title={subjectNames[s]} subtitle="Flip, fill the gaps, match up" onPress={() => router.push({ pathname: "/flashcards/[subject]", params: { subject: s } })} />
          </View>
        ))}
        {!cardSubjects.some(mine) ? <Text variant="small" color={colors.slate}>Flashcards cover the sciences. Add a science in Settings to see them.</Text> : null}
      </Card>

      <SectionTitle title="Exam-style questions" />
      <Card>
        {questionSubjects.filter(mine).map((s, i) => (
          <View key={s}>
            {i ? <Divider /> : null}
            <Row icon={ICONS[s]} tint={subjectColors[s]} title={subjectNames[s]} subtitle="Say how sure you are, then check" onPress={() => router.push({ pathname: "/questions/[subject]", params: { subject: s } })} />
          </View>
        ))}
      </Card>

      <SectionTitle title="Fix your mistakes" />
      <Card onPress={() => router.push("/mistakes")}>
        <Row icon="refresh-outline" tint={colors.red} title="Mistake bank" subtitle="Every question you got wrong, until you get it right" right={<Tag label="Fix-it" tone="red" />} />
      </Card>
    </Screen>
  );
}
