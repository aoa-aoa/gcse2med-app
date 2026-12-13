import type { Session } from "@supabase/supabase-js";
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Platform } from "react-native";
import { configured, supabase } from "./supabase";
import type { Profile, Tuition } from "./types";
import { flushOutbox } from "./outbox";

type AuthState = {
  ready: boolean;
  session: Session | null;
  profile: Profile | null;
  tuition: Tuition | null;
  fullAccess: boolean;
  unreadNotifications: number;
  refresh: () => Promise<void>;
  updateProfile: (patch: Partial<Profile>) => Promise<string | null>;
  signOut: () => Promise<void>;
};

const Ctx = createContext<AuthState | null>(null);

/** Friendly versions of Supabase Auth errors. */
export function authMessage(message: string): string {
  const m = message.toLowerCase();
  if (m.includes("invalid login")) return "That email and password don't match. Check them, or reset your password.";
  if (m.includes("email not confirmed")) return "Confirm your email first. We sent you a link when you signed up.";
  if (m.includes("already registered") || m.includes("already been registered")) return "There's already an account with that email. Log in instead.";
  if (m.includes("rate limit") || m.includes("too many")) return "Too many tries. Wait a few minutes and try again.";
  if (m.includes("network") || m.includes("fetch")) return "No connection. Check your internet and try again.";
  if (m.includes("password")) return message;
  return "Something went wrong. Please try again.";
}

export function AuthProvider({ children }: { children: ReactNode }) {
  const [ready, setReady] = useState(!configured);
  const [session, setSession] = useState<Session | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [tuition, setTuition] = useState<Tuition | null>(null);
  const [fullAccess, setFullAccess] = useState(false);
  const [unreadNotifications, setUnread] = useState(0);
  const loggedSignIn = useRef<string | null>(null);
  const signInLogged = useRef<string | null>(null);

  const load = useCallback(async (s: Session | null) => {
    if (!s) {
      setProfile(null);
      setTuition(null);
      setFullAccess(false);
      setUnread(0);
      return;
    }
    const [p, t, a, n] = await Promise.all([
      supabase.from("profiles").select("*").eq("id", s.user.id).single(),
      supabase.rpc("my_tuition"),
      supabase.rpc("has_full_access"),
      supabase.from("notifications").select("id", { count: "exact", head: true }).is("read_at", null),
    ]);
    if (p.data) setProfile(p.data as Profile);
    if (t.data) setTuition(t.data as Tuition);
    setFullAccess(Boolean(a.data));
    setUnread(n.count ?? 0);
    if (loggedSignIn.current !== s.user.id) {
      // Once per app launch: mark the account active and send anything studied offline.
      loggedSignIn.current = s.user.id;
      supabase.from("profiles").update({ last_seen_at: new Date().toISOString() }).eq("id", s.user.id).then(() => {});
      flushOutbox().catch(() => {});
    }
  }, []);

  useEffect(() => {
    if (!configured) return;
    let alive = true;
    supabase.auth.getSession().then(async ({ data }) => {
      if (!alive) return;
      setSession(data.session);
      await load(data.session).catch(() => {});
      setReady(true);
    });
    const { data } = supabase.auth.onAuthStateChange((event, s) => {
      setSession(s);
      // A real sign-in (not a restored session) shows in the tutor's activity view.
      if (event === "SIGNED_IN" && s && signInLogged.current !== s.user.id) {
        signInLogged.current = s.user.id;
        supabase.from("activity_events").insert({ user_id: s.user.id, source: "app", kind: "sign_in" }).then(() => {});
      }
      if (event === "SIGNED_IN" || event === "SIGNED_OUT" || event === "USER_UPDATED") load(s).catch(() => {});
    });
    return () => {
      alive = false;
      data.subscription.unsubscribe();
    };
  }, [load]);

  const refresh = useCallback(async () => {
    const { data } = await supabase.auth.getSession();
    await load(data.session);
  }, [load]);

  const updateProfile = useCallback(
    async (patch: Partial<Profile>) => {
      if (!session) return "Sign in first";
      const { id: _id, role: _role, ...allowed } = patch;
      const { data, error } = await supabase.from("profiles").update(allowed).eq("id", session.user.id).select("*").single();
      if (error) return error.code === "23505" ? "That username is taken. Try another." : "Couldn't save. Check your connection.";
      setProfile(data as Profile);
      return null;
    },
    [session],
  );

  const signOut = useCallback(async () => {
    if (Platform.OS !== "web" && session) {
      // Stop pushes to this phone for the account that is leaving.
      const { getExistingPushToken } = await import("./push");
      const token = await getExistingPushToken().catch(() => null);
      if (token) await supabase.from("push_tokens").delete().eq("token", token);
    }
    await supabase.auth.signOut();
  }, [session]);

  const value = useMemo(
    () => ({ ready, session, profile, tuition, fullAccess, unreadNotifications, refresh, updateProfile, signOut }),
    [ready, session, profile, tuition, fullAccess, unreadNotifications, refresh, updateProfile, signOut],
  );
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useAuth() {
  const v = useContext(Ctx);
  if (!v) throw new Error("useAuth outside AuthProvider");
  return v;
}

export function firstName(profile: Profile | null) {
  return profile?.full_name?.trim().split(/\s+/)[0] || profile?.username || "there";
}
