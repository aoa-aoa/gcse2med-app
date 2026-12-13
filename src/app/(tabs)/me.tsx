import { router } from "expo-router";
import * as WebBrowser from "expo-web-browser";
import { Alert, Platform, View } from "react-native";
import { Card, Divider, Row, Screen, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { SITE_URL } from "@/lib/supabase";
import { subjectNames } from "@/lib/types";
import { colors, space } from "@/theme";

export default function Me() {
  const { session, profile, tuition, fullAccess, unreadNotifications, signOut } = useAuth();
  const initials = (profile?.full_name ?? profile?.username ?? "?").split(/\s+/).map((w) => w[0]).slice(0, 2).join("").toUpperCase();

  function confirmSignOut() {
    if (Platform.OS === "web") return signOut();
    Alert.alert("Log out?", "Your progress is saved to your account.", [{ text: "Cancel", style: "cancel" }, { text: "Log out", style: "destructive", onPress: () => signOut() }]);
  }

  return (
    <Screen>
      <View style={{ flexDirection: "row", alignItems: "center", gap: space.md }}>
        <View style={{ width: 64, height: 64, borderRadius: 32, backgroundColor: colors.highlight, alignItems: "center", justifyContent: "center" }}>
          <Text variant="title">{initials}</Text>
        </View>
        <View style={{ flex: 1, gap: 2 }}>
          <Text variant="heading">{profile?.full_name ?? profile?.username}</Text>
          <Text variant="small" color={colors.slate} numberOfLines={1}>{session?.user.email}</Text>
          <View style={{ flexDirection: "row", gap: 6, marginTop: 4, flexWrap: "wrap" }}>
            {profile?.role !== "student" ? <Tag label={profile?.role === "admin" ? "Admin" : "Tutor"} tone="blue" /> : null}
            {tuition?.tutored ? <Tag label="Tutored student" tone="highlight" /> : fullAccess ? <Tag label="Full access" tone="green" /> : <Tag label="Free" />}
          </View>
        </View>
      </View>

      <Card>
        <Row icon="notifications-outline" title="Notifications" right={unreadNotifications ? <Tag label={`${unreadNotifications} new`} tone="red" /> : undefined} onPress={() => router.push("/notifications")} />
        <Divider />
        <Row icon="settings-outline" title="Settings" subtitle="Subjects, reminders, username, account" onPress={() => router.push("/settings")} />
        <Divider />
        <Row icon="trophy-outline" title="Weekly leaderboard" onPress={() => router.push("/leaderboard")} />
        <Divider />
        <Row icon="refresh-outline" title="Mistake bank" onPress={() => router.push("/mistakes")} />
      </Card>

      <Card>
        <Row icon="key-outline" title="I have a class code" subtitle="From your GCSE2MED tutor" onPress={() => router.push("/join")} />
        {!fullAccess ? (
          <>
            <Divider />
            <Row icon="star-outline" tint={colors.blue} title="Plans" subtitle="Unlimited flashcards and questions" onPress={() => router.push("/plans")} />
          </>
        ) : null}
      </Card>

      {tuition?.classes.length ? (
        <Card>
          <Text variant="heading">Your classes</Text>
          {tuition.classes.map((c) => (
            <View key={c.id} style={{ gap: 2, paddingVertical: 4 }}>
              <Text variant="bodyStrong">{c.name}</Text>
              <Text variant="small" color={colors.slate}>{subjectNames[c.subject]}{c.tutors.length ? ` · with ${c.tutors.map((t) => t.name ?? "your tutor").join(", ")}` : ""}</Text>
            </View>
          ))}
        </Card>
      ) : null}

      <Card>
        <Row icon="globe-outline" title="Open the website" subtitle="Same account, same progress" onPress={() => WebBrowser.openBrowserAsync(SITE_URL)} />
        <Divider />
        <Row icon="shield-checkmark-outline" title="Privacy" onPress={() => WebBrowser.openBrowserAsync(`${SITE_URL}/privacy`)} />
        <Divider />
        <Row icon="log-out-outline" tint={colors.red} title="Log out" onPress={confirmSignOut} />
      </Card>
    </Screen>
  );
}
