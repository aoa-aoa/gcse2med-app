// On phones, Supabase keeps the session in SQLite-backed localStorage (the
// setup Expo recommends), so people stay signed in between launches.
import "expo-sqlite/localStorage/install";

export const sessionStorage = globalThis.localStorage;
