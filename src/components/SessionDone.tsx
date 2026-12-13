import { Ionicons } from "@expo/vector-icons";
import { View } from "react-native";
import { colors, space } from "@/theme";
import { Button, Card, Screen, Text } from "./ui";

export function SessionDone({ right, total, lines, onAgain, onClose }: { right: number; total: number; lines: string[]; onAgain?: () => void; onClose: () => void }) {
  return (
    <Screen
      edges={["top", "bottom"]}
      footer={
        <View style={{ gap: space.xs }}>
          {onAgain ? <Button label="Another round" onPress={onAgain} /> : null}
          <Button label="Done" tone={onAgain ? "secondary" : "primary"} onPress={onClose} />
        </View>
      }
    >
      <View style={{ alignItems: "center", gap: space.sm, marginTop: space.xxl }}>
        <View style={{ width: 96, height: 96, borderRadius: 48, backgroundColor: colors.highlight, alignItems: "center", justifyContent: "center" }}>
          <Ionicons name="checkmark" size={52} color={colors.ink} />
        </View>
        <Text variant="display" align="center">{right} of {total}</Text>
        <Text variant="body" color={colors.slate} align="center">right this round</Text>
      </View>
      <Card>
        {lines.map((l) => <Text key={l} variant="body">{l}</Text>)}
      </Card>
    </Screen>
  );
}
