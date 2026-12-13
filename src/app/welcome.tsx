import { router } from "expo-router";
import { View } from "react-native";
import { TopicBar, Wordmark } from "@/components/brand";
import { Banner, Button, Screen, Text } from "@/components/ui";
import { configured } from "@/lib/supabase";
import { colors, radius, space } from "@/theme";

export default function Welcome() {
  return (
    <Screen
      background={colors.ink}
      edges={["top", "bottom"]}
      footer={
        <View style={{ gap: space.xs }}>
          <Button label="Get started" tone="highlight" onPress={() => router.push("/signup")} />
          <Button label="I already have an account" tone="ghostOnInk" onPress={() => router.push("/login")} />
        </View>
      }
    >
      <View style={{ paddingTop: space.md }}><Wordmark onInk /></View>
      <Text variant="display" color={colors.white} style={{ marginTop: space.xxl }}>
        Find your weak spots. Fix them first.
      </Text>
      <Text variant="body" color={colors.onInkMuted}>
        Flashcards and exam questions built from your exam board&apos;s specification. If you have lessons with us, your timetable, tutor and marked work are here too.
      </Text>
      <View style={{ backgroundColor: colors.inkSoft, borderRadius: radius.xl, padding: space.md, marginTop: space.md }}>
        <TopicBar name="Moles" value={0.22} color="#FF6B6B" label="Weak spot" />
        <TopicBar name="Equilibrium" value={0.5} color="#FFB547" label="Getting there" />
        <TopicBar name="Atomic structure" value={0.9} color="#3DDC97" label="Secure" />
      </View>
      {!configured ? <Banner tone="amber" text="This build has no Supabase settings yet. Add them to .env to sign in." /> : null}
    </Screen>
  );
}
