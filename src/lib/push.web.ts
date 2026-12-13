// The browser preview has no push notifications; the phone app does.
export async function permissionStatus(): Promise<"granted" | "denied" | "undetermined"> {
  return "denied";
}
export async function registerForPush(): Promise<"ok" | "denied" | "unsupported"> {
  return "unsupported";
}
export async function getExistingPushToken(): Promise<string | null> {
  return null;
}
export function routeFor(data: Record<string, unknown> | undefined): string | null {
  switch (data?.screen) {
    case "thread": return data.threadId ? `/thread/${data.threadId}` : "/lessons";
    case "assignment": return data.assignmentId ? `/work/${data.assignmentId}` : "/lessons";
    case "lesson": return data.lessonId ? `/lesson/${data.lessonId}` : "/lessons";
    case "submission":
    case "tuition":
    case "class": return "/lessons";
    default: return null;
  }
}
