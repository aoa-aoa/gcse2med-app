import { router } from "expo-router";
import { useState } from "react";
import { View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Field, Screen, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { supabase } from "@/lib/supabase";
import { colors, space } from "@/theme";

export default function Join() {
  const { refresh } = useAuth();
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ ok: boolean; text: string } | null>(null);

  async function redeem() {
    if (code.trim().length < 6) return setMsg({ ok: false, text: "Type the whole code, like G2M-AB12-CD34." });
    setBusy(true);
    const { data, error } = await supabase.rpc("redeem_join_code", { p_code: code.trim() });
    setBusy(false);
    const res = data as { ok: boolean; error?: string; class_name?: string; kind?: string; already?: boolean } | null;
    if (error || !res?.ok) return setMsg({ ok: false, text: res?.error ?? "That code didn't work. Check it with your tutor." });
    await refresh();
    setMsg({
      ok: true,
      text: res.kind === "tutor_invite" ? "You're set up as a tutor." : res.already ? `You're already in ${res.class_name}.` : `You've joined ${res.class_name}. Your lessons, messages and work are in the Lessons tab.`,
    });
  }

  return (
    <Screen
      edges={["top", "bottom"]}
      footer={msg?.ok ? <Button label="Go to Lessons" onPress={() => { router.back(); router.push("/lessons"); }} /> : <Button label="Join" loading={busy} onPress={redeem} />}
    >
      <Header title="Class code" />
      <View style={{ gap: space.xs }}>
        <Text variant="title">Join your class</Text>
        <Text variant="body" color={colors.slate}>Your tutor gives you a code when you start lessons with GCSE2MED. It links this account to your class, so you see lesson times, chat with your tutor and hand in work here.</Text>
      </View>
      <Field
        label="Code"
        value={code}
        onChangeText={(t) => setCode(t.toUpperCase())}
        autoCapitalize="characters"
        autoCorrect={false}
        placeholder="G2M-XXXX-XXXX"
        returnKeyType="go"
        onSubmitEditing={redeem}
      />
      {msg ? <Banner tone={msg.ok ? "green" : "red"} text={msg.text} /> : null}
    </Screen>
  );
}
