import { Ionicons } from "@expo/vector-icons";
import { Tabs } from "expo-router";
import { Platform } from "react-native";
import { useAuth } from "@/lib/auth";
import { colors, fonts } from "@/theme";

export default function TabsLayout() {
  const { tuition, profile, unreadNotifications } = useAuth();
  const showLessons = Boolean(tuition?.tutored) || profile?.role !== "student";
  const lessonsBadge = (tuition?.unread_messages ?? 0) + (tuition?.work_due ?? 0);
  return (
    <Tabs
      screenOptions={{
        headerShown: false,
        tabBarActiveTintColor: colors.blue,
        tabBarInactiveTintColor: colors.slate,
        tabBarLabelStyle: { fontFamily: fonts.bold, fontSize: 11 },
        tabBarStyle: { backgroundColor: colors.card, borderTopColor: colors.mist, height: Platform.OS === "web" ? 64 : undefined },
        tabBarBadgeStyle: { backgroundColor: colors.red, fontFamily: fonts.bold, fontSize: 11 },
      }}
    >
      <Tabs.Screen name="index" options={{ title: "Today", tabBarIcon: ({ color, size }) => <Ionicons name="sunny-outline" size={size} color={color as string} /> }} />
      <Tabs.Screen name="practise" options={{ title: "Practise", tabBarIcon: ({ color, size }) => <Ionicons name="flash-outline" size={size} color={color as string} /> }} />
      <Tabs.Screen
        name="lessons"
        options={{
          title: "Lessons",
          href: showLessons ? undefined : null,
          tabBarBadge: lessonsBadge > 0 ? lessonsBadge : undefined,
          tabBarIcon: ({ color, size }) => <Ionicons name="people-outline" size={size} color={color as string} />,
        }}
      />
      <Tabs.Screen name="progress" options={{ title: "Progress", tabBarIcon: ({ color, size }) => <Ionicons name="analytics-outline" size={size} color={color as string} /> }} />
      <Tabs.Screen
        name="me"
        options={{
          title: "Me",
          tabBarBadge: unreadNotifications > 0 ? unreadNotifications : undefined,
          tabBarIcon: ({ color, size }) => <Ionicons name="person-circle-outline" size={size} color={color as string} />,
        }}
      />
    </Tabs>
  );
}
