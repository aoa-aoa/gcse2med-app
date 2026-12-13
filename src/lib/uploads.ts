/**
 * Picking and uploading work: photos from the camera or library, or a PDF or
 * Word file. Files go to private buckets; nothing is public.
 */
import * as DocumentPicker from "expo-document-picker";
import * as ImagePicker from "expo-image-picker";
import { Platform } from "react-native";
import { supabase } from "./supabase";
import type { StoredFile } from "./types";

export type Picked = { uri: string; name: string; type: string; size?: number; file?: File };
export const MAX_BYTES = 20 * 1024 * 1024;
const OK_TYPES = ["image/jpeg", "image/png", "image/heic", "image/webp", "application/pdf", "application/vnd.openxmlformats-officedocument.wordprocessingml.document"];

export async function takePhoto(): Promise<Picked[] | string> {
  const perm = await ImagePicker.requestCameraPermissionsAsync();
  if (!perm.granted) return "Allow camera access in Settings to take a photo of your work.";
  const r = await ImagePicker.launchCameraAsync({ quality: 0.7, mediaTypes: ["images"] });
  return r.canceled ? [] : r.assets.map(fromImage);
}

export async function pickPhotos(): Promise<Picked[] | string> {
  const r = await ImagePicker.launchImageLibraryAsync({ quality: 0.7, mediaTypes: ["images"], allowsMultipleSelection: true, selectionLimit: 10 });
  return r.canceled ? [] : r.assets.map(fromImage);
}

export async function pickFiles(): Promise<Picked[] | string> {
  const r = await DocumentPicker.getDocumentAsync({ type: ["application/pdf", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "image/*"], multiple: true, copyToCacheDirectory: true });
  if (r.canceled) return [];
  return r.assets.map((a) => ({ uri: a.uri, name: a.name, type: a.mimeType ?? "application/octet-stream", size: a.size ?? undefined, file: (a as { file?: File }).file }));
}

function fromImage(a: ImagePicker.ImagePickerAsset): Picked {
  const type = a.mimeType ?? "image/jpeg";
  const ext = type.split("/")[1]?.replace("jpeg", "jpg") ?? "jpg";
  return { uri: a.uri, name: a.fileName ?? `photo-${Date.now().toString(36)}.${ext}`, type, size: a.fileSize ?? undefined, file: (a as { file?: File }).file };
}

export function checkPicked(p: Picked): string | null {
  if (p.size && p.size > MAX_BYTES) return `${p.name} is over 20 MB. Take a smaller photo or split the file.`;
  if (!OK_TYPES.includes(p.type)) return `${p.name} isn't a photo, PDF or Word file.`;
  return null;
}

const safe = (n: string) => n.normalize("NFKD").replace(/[^\w.\-]+/g, "-").replace(/-+/g, "-").slice(-80) || "file";

export async function uploadPicked(bucket: "submissions" | "chat", folder: string, files: Picked[]): Promise<StoredFile[]> {
  const out: StoredFile[] = [];
  for (const p of files) {
    const problem = checkPicked(p);
    if (problem) throw new Error(problem);
    const path = `${folder}/${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}-${safe(p.name)}`;
    // On phones, read the file into an ArrayBuffer; in the browser use the File.
    const body = Platform.OS === "web" && p.file ? p.file : await (await fetch(p.uri)).arrayBuffer();
    const { error } = await supabase.storage.from(bucket).upload(path, body, { contentType: p.type, upsert: false });
    if (error) throw new Error(`Couldn't upload ${p.name}. Check your connection and try again.`);
    out.push({ path, name: p.name, size: p.size, type: p.type });
  }
  return out;
}
