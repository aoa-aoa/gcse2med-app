import { ArchivoBlack_400Regular } from "@expo-google-fonts/archivo-black/400Regular";
import { DMSans_400Regular } from "@expo-google-fonts/dm-sans/400Regular";
import { DMSans_500Medium } from "@expo-google-fonts/dm-sans/500Medium";
import { DMSans_700Bold } from "@expo-google-fonts/dm-sans/700Bold";
import { DMSans_800ExtraBold } from "@expo-google-fonts/dm-sans/800ExtraBold";
import { useFonts } from "expo-font";
import { router, Stack } from "expo-router";
import * as SplashScreen from "expo-splash-screen";
import { StatusBar } from "expo-status-bar";
import { useEffect } from "react";
import { Platform } from "react-native";
import { GestureHandlerRootView } from "react-native-gesture-handler";
import { SafeAreaProvider } from "react-native-safe-area-context";
import { AuthProvider, useAuth } from "@/lib/auth";
import { colors } from "@/theme";

SplashScreen.preventAutoHideAsync().catch(() => {});

export default function RootLayout() {
  const [fontsLoaded] = useFonts({ DMSans_400Regular, DMSans_500Medium, DMSans_700Bold, DMSans_800ExtraBold, ArchivoBlack_400Regular });
  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <SafeAreaProvider>
        <AuthProvider>
          <StatusBar style="dark" />
          {fontsLoaded ? <Navigator /> : null}
        </AuthProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}

function Navigator() {
  const { ready, session, profile } = useAuth();
  const signedIn = Boolean(session);
  const onboarded = Boolean(profile?.onboarded_at) || (profile != null && profile.role !== "student");

  useEffect(() => {
    if (ready && (!signedIn || profile)) SplashScreen.hideAsync().catch(() => {});
  }, [ready, signedIn, profile]);

  // Open the right screen when someone taps a notification.
  useEffect(() => {
    if (Platform.OS === "web" || !signedIn) return;
    let sub: { remove: () => void } | undefined;
    (async () => {
      const Notifications = await import("expo-notifications");
      const { routeFor } = await import("@/lib/push");
      const open = (data: Record<string, unknown> | undefined) => {
        const href = routeFor(data);
        if (href) router.push(href as never);
      };
      const last = await Notifications.getLastNotificationResponseAsync();
      if (last) open(last.notification.request.content.data as Record<string, unknown>);
      sub = Notifications.addNotificationResponseReceivedListener((r) => open(r.notification.request.content.data as Record<string, unknown>));
    })();
    return () => sub?.remove();
  }, [signedIn]);

  if (!ready || (signedIn && !profile)) return null;

  return (
    <Stack screenOptions={{ headerShown: false, contentStyle: { backgroundColor: colors.paper } }}>
      <Stack.Protected guard={signedIn && onboarded} redirectTo={signedIn ? { name: "onboarding" } : { name: "welcome" }}>
        <Stack.Screen name="(tabs)" />
        <Stack.Screen name="flashcards/[subject]" options={{ presentation: "fullScreenModal", gestureEnabled: false }} />
        <Stack.Screen name="questions/[subject]" options={{ presentation: "fullScreenModal", gestureEnabled: false }} />
        <Stack.Screen name="thread/[id]" />
        <Stack.Screen name="work/[id]" />
        <Stack.Screen name="lesson/[id]" />
        <Stack.Screen name="join" options={{ presentation: "modal" }} />
        <Stack.Screen name="notifications" />
        <Stack.Screen name="settings" />
        <Stack.Screen name="mistakes" />
        <Stack.Screen name="leaderboard" />
        <Stack.Screen name="plans" options={{ presentation: "modal" }} />
      </Stack.Protected>
      <Stack.Protected guard={signedIn && !onboarded} redirectTo={signedIn ? { name: "(tabs)" } : { name: "welcome" }}>
        <Stack.Screen name="onboarding" />
      </Stack.Protected>
      <Stack.Protected guard={!signedIn} redirectTo={onboarded ? { name: "(tabs)" } : { name: "onboarding" }}>
        <Stack.Screen name="welcome" />
        <Stack.Screen name="login" />
        <Stack.Screen name="signup" />
        <Stack.Screen name="forgot" />
      </Stack.Protected>
    </Stack>
  );
}
