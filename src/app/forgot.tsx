import { useState } from "react";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Field, Screen, Text } from "@/components/ui";
import { SITE_URL, supabase } from "@/lib/supabase";
import { colors } from "@/theme";

export default function Forgot() {
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false);
  const [sent, setSent] = useState(false);

  async function submit() {
    if (!email.includes("@")) return;
    setBusy(true);
    // The link opens the website, where they choose a new password, then log in here.
    await supabase.auth.resetPasswordForEmail(email.trim().toLowerCase(), { redirectTo: `${SITE_URL}/auth/confirm?next=/auth/new-password` });
    setBusy(false);
    setSent(true);
  }

  return (
    <Screen edges={["top", "bottom"]} footer={sent ? null : <Button label="Send reset link" onPress={submit} loading={busy} />}>
      <Header />
      <Text variant="title">Reset your password</Text>
      {sent ? (
        <Banner tone="green" text="If there's an account with that email, we've sent a link. Open it, choose a new password, then come back and log in." />
      ) : (
        <>
          <Text variant="body" color={colors.slate}>We&apos;ll email you a link to choose a new one.</Text>
          <Field label="Email" value={email} onChangeText={setEmail} autoCapitalize="none" keyboardType="email-address" autoComplete="email" />
        </>
      )}
    </Screen>
  );
}
