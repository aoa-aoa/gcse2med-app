import { Ionicons } from "@expo/vector-icons";
import * as WebBrowser from "expo-web-browser";
import { useEffect, useState } from "react";
import { Image, Pressable, View } from "react-native";
import { supabase } from "@/lib/supabase";
import type { StoredFile } from "@/lib/types";
import type { Picked } from "@/lib/uploads";
import { colors, radius, space } from "@/theme";
import { Text } from "./ui";

const isImage = (t?: string, n?: string) => (t ? t.startsWith("image/") : /\.(jpe?g|png|webp|heic)$/i.test(n ?? ""));

/** Signed, short-lived links to private files. Photos show as thumbnails. */
export function StoredFiles({ bucket, files, onInk }: { bucket: "chat" | "submissions"; files: StoredFile[]; onInk?: boolean }) {
  const [links, setLinks] = useState<Record<string, string>>({});
  const key = files.map((f) => f.path).join("|");
  useEffect(() => {
    if (!files.length) return;
    supabase.storage.from(bucket).createSignedUrls(files.map((f) => f.path), 3600).then(({ data }) => {
      if (data) setLinks(Object.fromEntries(data.filter((d) => d.signedUrl).map((d) => [d.path ?? "", d.signedUrl as string])));
    });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [bucket, key]);
  if (!files.length) return null;
  return (
    <View style={{ gap: space.xs }}>
      {files.map((f) => {
        const url = links[f.path];
        const open = () => url && WebBrowser.openBrowserAsync(url);
        if (isImage(f.type, f.name) && url)
          return (
            <Pressable key={f.path} onPress={open} accessibilityRole="imagebutton" accessibilityLabel={`Open ${f.name}`}>
              <Image source={{ uri: url }} style={{ width: 220, height: 220, borderRadius: radius.md, backgroundColor: colors.mist }} resizeMode="cover" />
            </Pressable>
          );
        return (
          <Pressable key={f.path} onPress={open} accessibilityRole="link" style={{ flexDirection: "row", alignItems: "center", gap: 8, padding: space.xs, borderRadius: radius.sm, backgroundColor: onInk ? "rgba(255,255,255,0.12)" : colors.paper }}>
            <Ionicons name="document-attach-outline" size={18} color={onInk ? colors.white : colors.ink} />
            <Text variant="small" color={onInk ? colors.white : colors.ink} numberOfLines={1} style={{ flexShrink: 1 }}>{f.name}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

/** Files picked on the phone but not sent yet. */
export function PickedFiles({ files, onRemove }: { files: Picked[]; onRemove: (i: number) => void }) {
  if (!files.length) return null;
  return (
    <View style={{ flexDirection: "row", flexWrap: "wrap", gap: space.xs }}>
      {files.map((f, i) => (
        <View key={`${f.uri}-${i}`} style={{ flexDirection: "row", alignItems: "center", gap: 6, paddingLeft: 10, paddingRight: 4, paddingVertical: 4, borderRadius: radius.pill, backgroundColor: colors.blueSoft }}>
          <Ionicons name={isImage(f.type) ? "image-outline" : "document-outline"} size={16} color={colors.blue} />
          <Text variant="small" numberOfLines={1} style={{ maxWidth: 160 }}>{f.name}</Text>
          <Pressable onPress={() => onRemove(i)} hitSlop={10} accessibilityLabel={`Remove ${f.name}`} style={{ padding: 4 }}>
            <Ionicons name="close" size={16} color={colors.ink} />
          </Pressable>
        </View>
      ))}
    </View>
  );
}
