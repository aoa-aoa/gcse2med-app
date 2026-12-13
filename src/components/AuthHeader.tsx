import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import { Pressable, View } from "react-native";
import { colors, hitSlop, space } from "@/theme";
import { Text } from "./ui";

/** Back button and title for full-screen pages outside the tabs. */
export function Header({ title, onBack, right }: { title?: string; onBack?: () => void; right?: React.ReactNode }) {
  return (
    <View style={{ flexDirection: "row", alignItems: "center", gap: space.sm, minHeight: 44 }}>
      <Pressable
        onPress={onBack ?? (() => (router.canGoBack() ? router.back() : router.replace("/")))}
        accessibilityRole="button"
        accessibilityLabel="Back"
        hitSlop={hitSlop}
        style={{ width: 40, height: 40, borderRadius: 20, backgroundColor: colors.card, borderWidth: 1, borderColor: colors.mist, alignItems: "center", justifyContent: "center" }}
      >
        <Ionicons name="chevron-back" size={22} color={colors.ink} />
      </Pressable>
      {title ? <Text variant="heading" style={{ flex: 1 }} numberOfLines={1}>{title}</Text> : <View style={{ flex: 1 }} />}
      {right}
    </View>
  );
}
