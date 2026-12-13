import { Ionicons } from "@expo/vector-icons";
import { useLocalSearchParams } from "expo-router";
import { useCallback, useEffect, useRef, useState } from "react";
import { ActionSheetIOS, Alert, FlatList, KeyboardAvoidingView, Platform, Pressable, TextInput, View } from "react-native";
import { SafeAreaView } from "react-native-safe-area-context";
import { PickedFiles, StoredFiles } from "@/components/Attachments";
import { Header } from "@/components/AuthHeader";
import { Banner, Loading, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { formatTime, relativeDay } from "@/lib/dates";
import { supabase } from "@/lib/supabase";
import type { Message } from "@/lib/types";
import { pickFiles, pickPhotos, takePhoto, uploadPicked, type Picked } from "@/lib/uploads";
import { colors, maxWidth, radius, space, type } from "@/theme";

type ThreadInfo = { id: string; kind: "announcements" | "direct"; class_id: string; class_name: string; student_name: string | null; can_post: boolean };

export default function Thread() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { session, profile, tuition, refresh } = useAuth();
  const tutorNames = (classId: string) => {
    const names = tuition?.classes.find((c) => c.id === classId)?.tutors.map((t) => t.name).filter(Boolean) ?? [];
    return names.length ? names.join(" and ") : null;
  };
  const me = session!.user.id;
  const [info, setInfo] = useState<ThreadInfo | null>(null);
  const [messages, setMessages] = useState<Message[] | null>(null);
  const [names, setNames] = useState<Record<string, string>>({});
  const [text, setText] = useState("");
  const [files, setFiles] = useState<Picked[]>([]);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const list = useRef<FlatList<Message>>(null);

  const load = useCallback(async () => {
    const { data } = await supabase.from("messages").select("*").eq("thread_id", id).is("deleted_at", null).order("created_at", { ascending: false }).limit(200);
    const rows = (data ?? []) as Message[];
    setMessages(rows);
    const unknown = [...new Set(rows.map((m) => m.sender_id).filter((s): s is string => !!s && s !== me))];
    if (unknown.length) {
      const { data: ps } = await supabase.from("profiles").select("id,full_name,username,role").in("id", unknown);
      setNames((n) => ({ ...n, ...Object.fromEntries((ps ?? []).map((p) => [p.id, `${p.full_name ?? p.username ?? "Someone"}${p.role !== "student" ? " (tutor)" : ""}`])) }));
    }
    supabase.rpc("mark_thread_read", { p_thread: id }).then(() => refresh());
  }, [id, me, refresh]);

  useEffect(() => {
    (async () => {
      const { data: th } = await supabase.from("threads").select("id,kind,class_id,student_id,classes(name)").eq("id", id).single();
      if (!th) return setError("This conversation isn't available.");
      const staff = profile?.role !== "student";
      const { data: other } = th.student_id && staff ? await supabase.from("profiles").select("full_name,username").eq("id", th.student_id).single() : { data: null };
      setInfo({
        id: th.id,
        kind: th.kind,
        class_id: th.class_id,
        class_name: (th.classes as unknown as { name: string } | null)?.name ?? "Class",
        student_name: other ? other.full_name ?? other.username : null,
        can_post: th.kind === "direct" || staff,
      });
    })();
    // eslint-disable-next-line react-hooks/set-state-in-effect -- async fetch; state is set after the await
    load();
    // Live updates where Realtime runs, with a gentle poll as a fallback.
    const channel = supabase
      .channel(`thread-${id}`)
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "messages", filter: `thread_id=eq.${id}` }, () => load())
      .subscribe();
    const timer = setInterval(load, 10_000);
    return () => {
      clearInterval(timer);
      supabase.removeChannel(channel);
    };
  }, [id, load, profile?.role]);

  async function add(get: () => Promise<Picked[] | string>) {
    const r = await get();
    if (typeof r === "string") return setError(r);
    setFiles((f) => [...f, ...r].slice(0, 5));
  }

  function attach() {
    const choices = ["Take a photo", "Choose photos", "Choose a file"];
    const run = (i: number) => add([takePhoto, pickPhotos, pickFiles][i]);
    if (Platform.OS === "ios") ActionSheetIOS.showActionSheetWithOptions({ options: [...choices, "Cancel"], cancelButtonIndex: 3 }, (i) => i < 3 && run(i));
    else if (Platform.OS === "web") run(2);
    else Alert.alert("Attach", undefined, [...choices.map((c, i) => ({ text: c, onPress: () => run(i) })), { text: "Cancel", style: "cancel" as const }]);
  }

  async function send() {
    const body = text.trim();
    if (!body && !files.length) return;
    setSending(true);
    setError(null);
    try {
      const attachments = files.length ? await uploadPicked("chat", id, files) : [];
      const { error: e } = await supabase.from("messages").insert({ thread_id: id, sender_id: me, body, attachments });
      if (e) throw e;
      setText("");
      setFiles([]);
      await load();
      list.current?.scrollToOffset({ offset: 0, animated: true });
    } catch (e) {
      setError(e instanceof Error && e.message.includes("MB") ? e.message : "Message not sent. Check your connection and try again.");
    } finally {
      setSending(false);
    }
  }

  const title = info ? (info.kind === "announcements" ? `${info.class_name}` : info.student_name ?? tutorNames(info.class_id) ?? "Your tutor") : "Messages";
  const subtitle = info ? (info.kind === "announcements" ? "Announcements" : info.class_name) : "";

  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: colors.paper }} edges={["top", "bottom"]}>
      <KeyboardAvoidingView style={{ flex: 1 }} behavior={Platform.OS === "ios" ? "padding" : undefined}>
        <View style={{ paddingHorizontal: space.lg, alignItems: "center" }}>
          <View style={{ width: "100%", maxWidth }}>
            <Header title={title} />
            {subtitle ? <Text variant="small" color={colors.slate} style={{ marginTop: -space.xs, marginBottom: space.xs }}>{subtitle}</Text> : null}
          </View>
        </View>
        {!messages ? (
          <Loading />
        ) : (
          <FlatList
            ref={list}
            inverted
            data={messages}
            keyExtractor={(m) => m.id}
            contentContainerStyle={{ paddingHorizontal: space.lg, paddingVertical: space.sm, gap: space.sm, alignItems: "stretch" }}
            ListFooterComponent={
              <Text variant="small" color={colors.slate} align="center" style={{ marginVertical: space.md }}>
                {info?.kind === "announcements" ? "Lesson news from your tutor. Only tutors post here." : "Only you and your tutors can see this chat. Ask anything, or send photos of your work."}
              </Text>
            }
            renderItem={({ item, index }) => {
              const mine = item.sender_id === me;
              const older = messages[index + 1];
              const newDay = !older || relativeDay(older.created_at) !== relativeDay(item.created_at);
              return (
                <View style={{ width: "100%", maxWidth, alignSelf: "center", gap: 4 }}>
                  {newDay ? <Text variant="caption" color={colors.slate} align="center" style={{ marginVertical: space.xs }}>{relativeDay(item.created_at)}</Text> : null}
                  <View style={{ alignSelf: mine ? "flex-end" : "flex-start", maxWidth: "85%", gap: 4 }}>
                    {!mine ? <Text variant="caption" color={colors.slate}>{names[item.sender_id ?? ""] ?? "GCSE2MED"}</Text> : null}
                    <View style={{ backgroundColor: mine ? colors.blue : colors.card, borderRadius: radius.lg, borderBottomRightRadius: mine ? 6 : radius.lg, borderBottomLeftRadius: mine ? radius.lg : 6, padding: space.sm, gap: space.xs, borderWidth: mine ? 0 : 1, borderColor: colors.mist }}>
                      {item.body ? <Text variant="body" color={mine ? colors.white : colors.ink} selectable>{item.body}</Text> : null}
                      <StoredFiles bucket="chat" files={item.attachments ?? []} onInk={mine} />
                    </View>
                    <Text variant="caption" color={colors.slate} align={mine ? "right" : "left"}>{formatTime(item.created_at)}</Text>
                  </View>
                </View>
              );
            }}
          />
        )}
        {error ? <View style={{ paddingHorizontal: space.lg }}><Banner tone="red" text={error} /></View> : null}
        {info?.can_post ? (
          <View style={{ paddingHorizontal: space.lg, paddingTop: space.xs, paddingBottom: space.sm, alignItems: "center", borderTopWidth: 1, borderColor: colors.mist, backgroundColor: colors.paper }}>
            <View style={{ width: "100%", maxWidth, gap: space.xs }}>
              <PickedFiles files={files} onRemove={(i) => setFiles((f) => f.filter((_, j) => j !== i))} />
              <View style={{ flexDirection: "row", alignItems: "flex-end", gap: space.xs }}>
                <Pressable onPress={attach} accessibilityRole="button" accessibilityLabel="Attach a photo or file" style={iconBtn(colors.card)}>
                  <Ionicons name="attach" size={22} color={colors.ink} />
                </Pressable>
                <TextInput
                  value={text}
                  onChangeText={setText}
                  placeholder="Message"
                  placeholderTextColor={colors.slate}
                  multiline
                  maxLength={4000}
                  style={{ flex: 1, minHeight: 46, maxHeight: 140, borderRadius: radius.md, borderWidth: 1.5, borderColor: colors.mistStrong, backgroundColor: colors.card, paddingHorizontal: space.sm, paddingTop: 12, paddingBottom: 12, ...type.body, color: colors.ink }}
                  accessibilityLabel="Message"
                />
                <Pressable onPress={send} disabled={sending} accessibilityRole="button" accessibilityLabel="Send" style={[iconBtn(colors.blue), sending && { opacity: 0.5 }]}>
                  <Ionicons name="arrow-up" size={22} color={colors.white} />
                </Pressable>
              </View>
            </View>
          </View>
        ) : null}
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

const iconBtn = (bg: string) => ({ width: 46, height: 46, borderRadius: 23, backgroundColor: bg, alignItems: "center" as const, justifyContent: "center" as const, borderWidth: bg === colors.card ? 1.5 : 0, borderColor: colors.mistStrong });
