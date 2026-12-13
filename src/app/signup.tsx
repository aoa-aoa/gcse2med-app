import { Ionicons } from "@expo/vector-icons";
import * as WebBrowser from "expo-web-browser";
import { useState } from "react";
import { Pressable, View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Field, Screen, Text } from "@/components/ui";
import { authMessage } from "@/lib/auth";
import { SITE_URL, supabase } from "@/lib/supabase";
import { colors, space } from "@/theme";

function Tick({ on, onPress, children }: { on: boolean; onPress: () => void; children: React.ReactNode }) {
  return (
    <Pressable onPress={onPress} accessibilityRole="checkbox" accessibilityState={{ checked: on }} style={{ flexDirection: "row", gap: space.sm, alignItems: "flex-start", paddingVertical: space.xxs }}>
      <View style={{ width: 24, height: 24, borderRadius: 7, borderWidth: 2, borderColor: on ? colors.blue : colors.mistStrong, backgroundColor: on ? colors.blue : colors.card, alignItems: "center", justifyContent: "center", marginTop: 1 }}>
        {on ? <Ionicons name="checkmark" size={15} color={colors.white} /> : null}
      </View>
      <View style={{ flex: 1 }}>{children}</View>
    </Pressable>
  );
}

export default function Signup() {
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [age, setAge] = useState(false);
  const [terms, setTerms] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [checkEmail, setCheckEmail] = useState(false);

  async function submit() {
    if (name.trim().length < 2) return setError("Enter your name.");
    if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email.trim())) return setError("Enter a valid email address.");
    if (password.length < 8) return setError("Use at least 8 characters for your password.");
    if (!age) return setError("Tick the box to confirm your age.");
    if (!terms) return setError("Tick the box to agree to the terms.");
    setBusy(true);
    setError(null);
    const { data, error: e } = await supabase.auth.signUp({
      email: email.trim().toLowerCase(),
      password,
      options: { data: { full_name: name.trim() }, emailRedirectTo: `${SITE_URL}/auth/confirm?next=/account/welcome` },
    });
    setBusy(false);
    if (e) return setError(authMessage(e.message));
    if (data.user && data.user.identities?.length === 0) return setError("There's already an account with that email. Log in instead.");
    if (!data.session) setCheckEmail(true);
    // With a session, the navigator moves straight to onboarding.
  }

  if (checkEmail) {
    return (
      <Screen edges={["top", "bottom"]}>
        <Header />
        <Text variant="title">Check your email</Text>
        <Text variant="body">We sent a link to {email.trim()}. Tap it to confirm your account, then come back and log in.</Text>
        <Banner text="It can take a minute, and sometimes lands in junk." />
      </Screen>
    );
  }

  return (
    <Screen edges={["top", "bottom"]} footer={<Button label="Create account" onPress={submit} loading={busy} />}>
      <Header />
      <Text variant="title">Create your account</Text>
      <Text variant="body" color={colors.slate}>Free. Works in the app and on gcse2med.com.</Text>
      {error ? <Banner tone="red" text={error} /> : null}
      <Field label="Your name" value={name} onChangeText={setName} autoComplete="name" textContentType="name" />
      <Field label="Email" value={email} onChangeText={setEmail} autoCapitalize="none" keyboardType="email-address" autoComplete="email" textContentType="emailAddress" />
      <Field label="Password" value={password} onChangeText={setPassword} secureTextEntry autoComplete="new-password" textContentType="newPassword" hint="At least 8 characters." />
      <Tick on={age} onPress={() => setAge(!age)}>
        <Text variant="small">I&apos;m 13 or older, or I&apos;m a parent setting this up for my child.</Text>
      </Tick>
      <Tick on={terms} onPress={() => setTerms(!terms)}>
        <Text variant="small">I agree to the GCSE2MED terms and have read the privacy notice.</Text>
      </Tick>
      <View style={{ flexDirection: "row", gap: space.md }}>
        <Button label="Read terms" tone="ghost" compact onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/terms`)} />
        <Button label="Read privacy" tone="ghost" compact onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/privacy`)} />
      </View>
    </Screen>
  );
}
