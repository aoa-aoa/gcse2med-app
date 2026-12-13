import { View } from "react-native";
import { colors, space } from "@/theme";
import { Text } from "./ui";

export function Wordmark({ onInk = false }: { onInk?: boolean }) {
  return (
    <Text variant="heading" color={onInk ? colors.white : colors.ink} style={{ fontFamily: "ArchivoBlack_400Regular", letterSpacing: 0.2 }}>
      GCSE<Text variant="heading" color={colors.highlight} style={{ fontFamily: "ArchivoBlack_400Regular" }}>2</Text>MED
    </Text>
  );
}

/** A topic bar on the dark welcome card. */
export function TopicBar({ name, value, color, label }: { name: string; value: number; color: string; label: string }) {
  return (
    <View style={{ gap: 6, paddingVertical: space.xs }}>
      <View style={{ flexDirection: "row", justifyContent: "space-between" }}>
        <Text variant="bodyStrong" color={colors.white}>{name}</Text>
        <Text variant="caption" color={color}>{label}</Text>
      </View>
      <View style={{ height: 8, borderRadius: 4, backgroundColor: "#26335F" }}>
        <View style={{ width: `${value * 100}%`, height: 8, borderRadius: 4, backgroundColor: color }} />
      </View>
    </View>
  );
}
