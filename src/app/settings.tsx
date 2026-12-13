import { useEffect, useState } from "react";
import { Alert, Platform, Switch, View } from "react-native";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Card, Chip, Divider, Field, Screen, SectionTitle, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { permissionStatus, registerForPush } from "@/lib/push";
import { supabase } from "@/lib/supabase";
import { subjectNames, type Profile, type SubjectId } from "@/lib/types";
import { colors, space } from "@/theme";

const SUBJECTS: SubjectId[] = ["maths", "biology", "chemistry", "physics", "english"];
const BOARDS = [["aqa", "AQA"], ["edexcel", "Edexcel"], ["ocr", "OCR"]] as const;
const TIMES = ["16:00", "17:00", "18:00", "19:00", "20:00"];

export default function Settings() {
  const { session, profile, updateProfile, signOut } = useAuth();
  const [name, setName] = useState(profile?.full_name ?? "");
  const [username, setUsername] = useState(profile?.username ?? "");
  const [msg, setMsg] = useState<{ tone: "green" | "red"; text: string } | null>(null);
  const [push, setPush] = useState<"granted" | "denied" | "undetermined">("undetermined");
  const [deleting, setDeleting] = useState(false);
  const [confirmText, setConfirmText] = useState("");

  useEffect(() => {
    permissionStatus().then(setPush).catch(() => {});
  }, []);

  async function save(patch: Partial<Profile>, done = "Saved.") {
    const err = await updateProfile(patch);
    setMsg(err ? { tone: "red", text: err } : { tone: "green", text: done });
  }

  async function saveNames() {
    const u = username.trim().toLowerCase();
    if (u && !/^[a-z0-9._]{3,20}$/.test(u)) return setMsg({ tone: "red", text: "Usernames are 3 to 20 lowercase letters, numbers, dots or underscores." });
    await save({ full_name: name.trim() || null, username: u || null });
  }

  async function turnOnPush() {
    const r = await registerForPush(session!.user.id, true);
    setPush(await permissionStatus());
    if (r === "denied") setMsg({ tone: "red", text: "Notifications are off for GCSE2MED. Turn them on in your phone's Settings." });
    if (r === "ok") setMsg({ tone: "green", text: "Notifications are on for this phone." });
  }

  async function deleteAccount() {
    setDeleting(true);
    const { error } = await supabase.functions.invoke("delete-account", { body: { confirm: "DELETE" } });
    setDeleting(false);
    if (error) return setMsg({ tone: "red", text: "Couldn't delete your account. Try again, or email us and we'll do it." });
    await signOut();
  }

  function askDelete() {
    const go = () => deleteAccount();
    if (Platform.OS === "web") return go();
    Alert.alert("Delete your account?", "This removes your account, progress, messages and handed-in work on the app and the website. It can't be undone.", [
      { text: "Cancel", style: "cancel" },
      { text: "Delete", style: "destructive", onPress: go },
    ]);
  }

  const subjects = profile?.subjects ?? [];
  const toggleSubject = (s: SubjectId) => save({ subjects: subjects.includes(s) ? subjects.filter((x) => x !== s) : [...subjects, s] });

  return (
    <Screen edges={["top", "bottom"]}>
      <Header title="Settings" />
      {msg ? <Banner tone={msg.tone} text={msg.text} /> : null}

      <SectionTitle title="You" />
      <Card>
        <Field label="Name" value={name} onChangeText={setName} autoComplete="name" />
        <Field label="Username" hint="Shown on leaderboards instead of your name." value={username} onChangeText={setUsername} autoCapitalize="none" autoCorrect={false} />
        <Button label="Save" tone="secondary" compact onPress={saveNames} />
      </Card>

      <SectionTitle title="Your GCSEs" />
      <Card>
        <Text variant="bodyStrong">Subjects</Text>
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
          {SUBJECTS.map((s) => <Chip key={s} label={subjectNames[s]} selected={subjects.includes(s)} onPress={() => toggleSubject(s)} />)}
        </View>
        <Divider />
        <Text variant="bodyStrong">Exam board</Text>
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
          {BOARDS.map(([id, label]) => <Chip key={id} label={label} selected={profile?.exam_board === id} onPress={() => save({ exam_board: id })} />)}
        </View>
        <Divider />
        <Text variant="bodyStrong">Science</Text>
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
          <Chip label="Combined" selected={profile?.science_route === "combined"} onPress={() => save({ science_route: "combined" })} />
          <Chip label="Triple" selected={profile?.science_route === "triple"} onPress={() => save({ science_route: "triple" })} />
        </View>
        <Text variant="bodyStrong">Maths paper</Text>
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
          <Chip label="Foundation" selected={profile?.maths_tier === "foundation"} onPress={() => save({ maths_tier: "foundation" })} />
          <Chip label="Higher" selected={profile?.maths_tier === "higher"} onPress={() => save({ maths_tier: "higher" })} />
        </View>
      </Card>

      <SectionTitle title="Reminders" />
      <Card>
        {Platform.OS !== "web" ? (
          <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: space.sm }}>
            <View style={{ flex: 1 }}>
              <Text variant="bodyStrong">Notifications on this phone</Text>
              <Text variant="small" color={colors.slate}>Lesson times, messages from your tutor, marks.</Text>
            </View>
            <Switch value={push === "granted"} onValueChange={(v) => (v ? turnOnPush() : setMsg({ tone: "green", text: "To turn notifications off, use your phone's Settings." }))} trackColor={{ true: colors.blue, false: colors.mistStrong }} />
          </View>
        ) : (
          <Text variant="small" color={colors.slate}>Notifications work in the phone app. On the web you get emails for lesson changes.</Text>
        )}
        <Divider />
        <Text variant="bodyStrong">Daily practice reminder</Text>
        <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
          <Chip label="Off" selected={!profile?.reminder_time} onPress={() => save({ reminder_time: null })} />
          {TIMES.map((t) => <Chip key={t} label={t} selected={profile?.reminder_time?.slice(0, 5) === t} onPress={() => save({ reminder_time: t })} />)}
        </View>
      </Card>

      <SectionTitle title="Privacy" />
      <Card>
        <View style={{ flexDirection: "row", alignItems: "center", justifyContent: "space-between", gap: space.sm }}>
          <View style={{ flex: 1 }}>
            <Text variant="bodyStrong">Show me on leaderboards</Text>
            <Text variant="small" color={colors.slate}>Only your username is shown, never your name.</Text>
          </View>
          <Switch value={!profile?.leaderboard_opt_out} onValueChange={(v) => save({ leaderboard_opt_out: !v })} trackColor={{ true: colors.blue, false: colors.mistStrong }} />
        </View>
      </Card>

      <SectionTitle title="Delete account" />
      <Card>
        <Text variant="body">This deletes your account, progress, messages and any work you&apos;ve handed in, in the app and on the website. If you pay for the app, cancel the subscription in your App Store or Google Play settings too.</Text>
        <Field label='Type DELETE to confirm' value={confirmText} onChangeText={setConfirmText} autoCapitalize="characters" autoCorrect={false} />
        <Button label="Delete my account" tone="danger" loading={deleting} disabled={confirmText.trim() !== "DELETE"} onPress={askDelete} />
      </Card>
    </Screen>
  );
}
