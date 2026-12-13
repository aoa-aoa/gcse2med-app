import { router } from "expo-router";
import { useState } from "react";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Field, Screen, Text } from "@/components/ui";
import { authMessage } from "@/lib/auth";
import { supabase } from "@/lib/supabase";
import { colors, space } from "@/theme";

export default function Login() {
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit() {
    if (!email.trim() || !password) return setError("Enter your email and password.");
    setBusy(true);
    setError(null);
    const { error: e } = await supabase.auth.signInWithPassword({ email: email.trim().toLowerCase(), password });
    setBusy(false);
    if (e) setError(authMessage(e.message));
    // On success the navigator swaps to the app automatically.
  }

  return (
    <Screen
      edges={["top", "bottom"]}
      footer={<Button label="Log in" onPress={submit} loading={busy} />}
    >
      <Header />
      <Text variant="title">Log in</Text>
      <Text variant="body" color={colors.slate}>The same account works on gcse2med.com.</Text>
      {error ? <Banner tone="red" text={error} /> : null}
      <Field label="Email" value={email} onChangeText={setEmail} autoCapitalize="none" autoComplete="email" keyboardType="email-address" textContentType="emailAddress" />
      <Field label="Password" value={password} onChangeText={setPassword} secureTextEntry autoComplete="current-password" textContentType="password" onSubmitEditing={submit} returnKeyType="go" />
      <Button label="Forgot password?" tone="ghost" compact onPress={() => router.push("/forgot")} style={{ marginTop: -space.xs }} />
    </Screen>
  );
}
