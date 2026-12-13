import { Ionicons } from "@expo/vector-icons";
import { router } from "expo-router";
import * as WebBrowser from "expo-web-browser";
import { useState } from "react";
import { Pressable, View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Card, Screen, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { FREE_LIMITS } from "@/lib/progress";
import { SITE_URL } from "@/lib/supabase";
import { colors, radius, space } from "@/theme";

const FEATURES = [
  "Unlimited flashcards and exam-style questions",
  "Your weak-spot map for every subject",
  "Mistake bank that brings back what you got wrong",
  "Daily plan built around your weakest topics",
];

export default function Plans() {
  const { fullAccess, tuition } = useAuth();
  const [plan, setPlan] = useState<"year" | "month">("year");
  const [note, setNote] = useState(false);

  return (
    <Screen
      edges={["top", "bottom"]}
      footer={
        fullAccess ? (
          <Button label="Done" onPress={() => router.back()} />
        ) : (
          <View style={{ gap: space.xs }}>
            {/* In-app purchase goes here once RevenueCat and the store products exist (see README). */}
            <Button label={plan === "year" ? "Get a year for £20" : "Get a month for £6"} onPress={() => setNote(true)} />
            <Text variant="caption" color={colors.slate} align="center">Cancel any time in your App Store or Google Play settings.</Text>
          </View>
        )
      }
    >
      <Header title="Plans" />
      {fullAccess ? (
        <Banner tone="green" text={tuition?.tutored ? "You have everything included with your GCSE2MED lessons." : "You have full access."} />
      ) : null}
      <View style={{ gap: space.xs }}>
        <Text variant="title">Practise without limits</Text>
        <Text variant="body" color={colors.slate}>Free accounts get {FREE_LIMITS.cards} flashcards and {FREE_LIMITS.questions} questions a day.</Text>
      </View>
      <Card>
        {FEATURES.map((f) => (
          <View key={f} style={{ flexDirection: "row", gap: space.sm, alignItems: "center" }}>
            <Ionicons name="checkmark-circle" size={22} color={colors.green} />
            <Text variant="body" style={{ flex: 1 }}>{f}</Text>
          </View>
        ))}
      </Card>
      {!fullAccess ? (
        <View style={{ gap: space.xs }}>
          <PlanOption title="Year" price="£20" detail="About 38p a week" tag="Best value" selected={plan === "year"} onPress={() => setPlan("year")} />
          <PlanOption title="Month" price="£6" detail="Billed monthly" selected={plan === "month"} onPress={() => setPlan("month")} />
        </View>
      ) : null}
      {note ? <Banner tone="amber" text="Subscriptions open when the app launches in the stores. Until then you keep the free daily practice." /> : null}
      <Card tone="soft" style={{ borderWidth: 0 }} onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/book`)}>
        <Text variant="bodyStrong">Want a tutor too?</Text>
        <Text variant="small" color={colors.slate}>Students in GCSE2MED small-group lessons get the full app included. Tap to book a free taster.</Text>
      </Card>
    </Screen>
  );
}

function PlanOption({ title, price, detail, tag, selected, onPress }: { title: string; price: string; detail: string; tag?: string; selected: boolean; onPress: () => void }) {
  return (
    <Pressable onPress={onPress} accessibilityRole="radio" accessibilityState={{ selected }} style={{ flexDirection: "row", alignItems: "center", gap: space.sm, padding: space.md, borderRadius: radius.md, borderWidth: 2, borderColor: selected ? colors.blue : colors.mist, backgroundColor: selected ? colors.blueSoft : colors.card }}>
      <View style={{ width: 24, height: 24, borderRadius: 12, borderWidth: 2, borderColor: selected ? colors.blue : colors.mistStrong, alignItems: "center", justifyContent: "center" }}>
        {selected ? <View style={{ width: 12, height: 12, borderRadius: 6, backgroundColor: colors.blue }} /> : null}
      </View>
      <View style={{ flex: 1, gap: 2 }}>
        <View style={{ flexDirection: "row", gap: space.xs, alignItems: "center" }}>
          <Text variant="heading">{title}</Text>
          {tag ? <Tag label={tag} tone="highlight" /> : null}
        </View>
        <Text variant="small" color={colors.slate}>{detail}</Text>
      </View>
      <Text variant="title">{price}</Text>
    </Pressable>
  );
}
