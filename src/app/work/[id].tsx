import { router, useLocalSearchParams } from "expo-router";
import { useState } from "react";
import { View } from "react-native";
import { PickedFiles, StoredFiles } from "@/components/Attachments";
import { Header } from "@/components/AuthHeader";
import { Banner, Button, Card, Field, Loading, Screen, Tag, Text } from "@/components/ui";
import { useAuth } from "@/lib/auth";
import { formatDay, formatMark, formatTime } from "@/lib/dates";
import { supabase } from "@/lib/supabase";
import { mistakeNames, type Assignment, type Submission } from "@/lib/types";
import { pickFiles, pickPhotos, takePhoto, uploadPicked, type Picked } from "@/lib/uploads";
import { useData } from "@/lib/useData";
import { colors, space } from "@/theme";

const KIND: Record<Assignment["kind"], string> = { homework: "Homework", test: "Test", past_paper: "Past paper", classwork: "Classwork" };

export default function Work() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { session, refresh } = useAuth();
  const uid = session!.user.id;
  const { data, reload } = useData(async () => {
    const [{ data: a }, { data: s }] = await Promise.all([
      supabase.from("assignments").select("*, classes(name)").eq("id", id).single(),
      supabase.from("submissions").select("*").eq("assignment_id", id).eq("student_id", uid).maybeSingle(),
    ]);
    return { a: a as (Assignment & { classes: { name: string } | null }) | null, s: s as Submission | null };
  }, [id]);
  const [files, setFiles] = useState<Picked[]>([]);
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ tone: "red" | "green"; text: string } | null>(null);

  if (!data) return <Loading />;
  const { a, s } = data;
  if (!a) return <Screen edges={["top", "bottom"]}><Header title="Work" /><Banner tone="red" text="This piece of work isn't available any more." /></Screen>;
  const marked = s?.status === "marked";
  const overdue = a.due_at && new Date(a.due_at) < new Date() && !s;

  async function add(get: () => Promise<Picked[] | string>) {
    const r = await get();
    if (typeof r === "string") return setMsg({ tone: "red", text: r });
    setFiles((f) => [...f, ...r].slice(0, 10));
  }

  async function handIn() {
    if (!files.length && !note.trim()) return setMsg({ tone: "red", text: "Add a photo or file of your work, or a note for your tutor." });
    setBusy(true);
    setMsg(null);
    try {
      const stored = files.length ? await uploadPicked("submissions", `${uid}/${a!.id}`, files) : [];
      const keep = s && !marked ? s.files : [];
      const { error } = await supabase.rpc("submit_work", { p_assignment: a!.id, p_note: note.trim() || null, p_files: [...keep, ...stored] });
      if (error) throw error;
      setFiles([]);
      setNote("");
      setMsg({ tone: "green", text: "Handed in. Your tutor gets a notification." });
      reload();
      refresh();
    } catch (e) {
      setMsg({ tone: "red", text: e instanceof Error && e.message.includes("MB") ? e.message : "Couldn't hand in. Check your connection and try again." });
    } finally {
      setBusy(false);
    }
  }

  return (
    <Screen
      edges={["top", "bottom"]}
      footer={!marked ? <Button label={s ? "Hand in again" : "Hand in"} icon="cloud-upload-outline" loading={busy} onPress={handIn} /> : undefined}
    >
      <Header title={KIND[a.kind]} />
      <View style={{ gap: space.xs }}>
        <Text variant="title">{a.title}</Text>
        <Text variant="small" color={colors.slate}>{[a.classes?.name, a.due_at ? `Due ${formatDay(a.due_at)}, ${formatTime(a.due_at)}` : "No due date", a.max_mark ? `Out of ${a.max_mark}` : null].filter(Boolean).join(" · ")}</Text>
        <View style={{ flexDirection: "row", gap: space.xs, flexWrap: "wrap" }}>
          {marked ? <Tag label="Marked" tone="green" /> : s ? <Tag label="Handed in" tone="blue" /> : overdue ? <Tag label="Overdue" tone="red" /> : <Tag label="To do" tone="amber" />}
          {a.topics.map((t) => <Tag key={t} label={t} />)}
        </View>
      </View>
      {a.instructions ? <Card><Text variant="body" selectable>{a.instructions}</Text></Card> : null}

      {marked ? (
        <Card tone="highlight" style={{ borderWidth: 0 }}>
          <Text variant="caption">YOUR MARK</Text>
          <Text variant="display">{formatMark(s!.mark, a.max_mark) ?? "Marked"}</Text>
          {s!.feedback ? <Text variant="body" selectable>{s!.feedback}</Text> : null}
          {s!.mistake_types?.length ? <Text variant="small">Marks lost to: {s!.mistake_types.map((m) => mistakeNames[m].toLowerCase()).join(", ")}</Text> : null}
        </Card>
      ) : null}

      {s ? (
        <Card>
          <Text variant="heading">What you handed in</Text>
          {s.submitted_at ? <Text variant="small" color={colors.slate}>{formatDay(s.submitted_at)}, {formatTime(s.submitted_at)}</Text> : null}
          {s.note ? <Text variant="body">{s.note}</Text> : null}
          <StoredFiles bucket="submissions" files={s.files ?? []} />
        </Card>
      ) : null}

      {!marked ? (
        <Card>
          <Text variant="heading">{s ? "Add more" : "Your work"}</Text>
          <Text variant="small" color={colors.slate}>Photos of written work, PDFs or Word files. Up to 20 MB each.</Text>
          <View style={{ flexDirection: "row", gap: space.xs, flexWrap: "wrap" }}>
            <Button label="Camera" icon="camera-outline" tone="secondary" compact onPress={() => add(takePhoto)} />
            <Button label="Photos" icon="images-outline" tone="secondary" compact onPress={() => add(pickPhotos)} />
            <Button label="File" icon="document-outline" tone="secondary" compact onPress={() => add(pickFiles)} />
          </View>
          <PickedFiles files={files} onRemove={(i) => setFiles((f) => f.filter((_, j) => j !== i))} />
          <Field label="Note for your tutor (optional)" value={note} onChangeText={setNote} multiline placeholder="e.g. I got stuck on question 4" />
        </Card>
      ) : (
        <Button label="Ask your tutor about this" tone="secondary" icon="chatbubbles-outline" onPress={async () => {
          const { data: t } = await supabase.rpc("direct_thread", { p_class: a.class_id });
          if (t) router.push({ pathname: "/thread/[id]", params: { id: t as string } });
        }} />
      )}
      {msg ? <Banner tone={msg.tone} text={msg.text} /> : null}
    </Screen>
  );
}
