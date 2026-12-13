/**
 * Push notifications: lesson reminders, messages from tutors, marked work.
 * The token is stored in push_tokens; the dispatch-notifications Edge
 * Function sends to it. Needs a development or store build (not Expo Go)
 * and an EAS project id in app.json.
 */
import Constants from "expo-constants";
import * as Device from "expo-device";
import * as Notifications from "expo-notifications";
import { Platform } from "react-native";
import { supabase } from "./supabase";

Notifications.setNotificationHandler({
  handleNotification: async () => ({
    shouldPlaySound: true,
    shouldSetBadge: true,
    shouldShowBanner: true,
    shouldShowList: true,
  }),
});

function projectId(): string | undefined {
  const id = (Constants?.expoConfig?.extra as { eas?: { projectId?: string } } | undefined)?.eas?.projectId ?? Constants?.easConfig?.projectId;
  // app.json ships with a placeholder until `eas init` fills in the real id.
  return id && !id.startsWith("REPLACE") ? id : undefined;
}

export async function permissionStatus(): Promise<"granted" | "denied" | "undetermined"> {
  if (Platform.OS === "web") return "denied";
  const { status } = await Notifications.getPermissionsAsync();
  return status;
}

/** Ask for permission (if needed) and save this phone's token to the account. */
export async function registerForPush(userId: string, ask = true): Promise<"ok" | "denied" | "unsupported"> {
  if (Platform.OS === "web" || !Device.isDevice) return "unsupported";
  if (Platform.OS === "android") {
    await Notifications.setNotificationChannelAsync("default", {
      name: "Lessons and messages",
      // eslint-disable-next-line import/namespace -- re-exported enum the lint resolver can't see
      importance: Notifications.AndroidImportance.HIGH,
      vibrationPattern: [0, 200, 120, 200],
      lightColor: "#2B59FF",
    });
  }
  let { status } = await Notifications.getPermissionsAsync();
  if (status !== "granted" && ask) status = (await Notifications.requestPermissionsAsync()).status;
  if (status !== "granted") return "denied";
  const id = projectId();
  if (!id) return "unsupported";
  const token = (await Notifications.getExpoPushTokenAsync({ projectId: id })).data;
  await supabase.from("push_tokens").upsert({ token, user_id: userId, platform: Platform.OS === "ios" ? "ios" : "android", last_seen: new Date().toISOString() });
  return "ok";
}

export async function getExistingPushToken(): Promise<string | null> {
  if (Platform.OS === "web" || !Device.isDevice) return null;
  const { status } = await Notifications.getPermissionsAsync();
  const id = projectId();
  if (status !== "granted" || !id) return null;
  return (await Notifications.getExpoPushTokenAsync({ projectId: id })).data;
}

/** Where a notification opens in the app. */
export function routeFor(data: Record<string, unknown> | undefined): string | null {
  switch (data?.screen) {
    case "lesson": return data.lessonId ? `/lesson/${data.lessonId}` : "/lessons";
    case "thread": return data.threadId ? `/thread/${data.threadId}` : "/lessons";
    case "assignment": return data.assignmentId ? `/work/${data.assignmentId}` : "/lessons";
    case "submission": return "/lessons";
    case "tuition":
    case "class": return "/lessons";
    default: return null;
  }
}
