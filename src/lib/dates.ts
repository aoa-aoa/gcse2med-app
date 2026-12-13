/** Times are always shown in UK time, wherever the phone thinks it is. */
const TZ = "Europe/London";
const f = (o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("en-GB", { timeZone: TZ, ...o });
const day = f({ weekday: "short", day: "numeric", month: "short" });
const longDay = f({ weekday: "long", day: "numeric", month: "long" });
const time = f({ hour: "2-digit", minute: "2-digit", hour12: false });
const key = f({ year: "numeric", month: "2-digit", day: "2-digit" });

export const formatDay = (iso: string) => day.format(new Date(iso));
export const formatLongDay = (iso: string) => longDay.format(new Date(iso));
export const formatTime = (iso: string) => time.format(new Date(iso));
export const dayKey = (d: Date | string) => {
  const p = key.formatToParts(new Date(d));
  const g = (t: string) => p.find((x) => x.type === t)?.value ?? "";
  return `${g("year")}-${g("month")}-${g("day")}`;
};
export function relativeDay(iso: string) {
  const k = dayKey(iso);
  if (k === dayKey(new Date())) return "Today";
  if (k === dayKey(new Date(Date.now() + 86_400_000))) return "Tomorrow";
  if (k === dayKey(new Date(Date.now() - 86_400_000))) return "Yesterday";
  return formatDay(iso);
}
export function fromNow(iso: string) {
  const diff = new Date(iso).getTime() - Date.now();
  const abs = Math.abs(diff);
  for (const [ms, name] of [[86_400_000, "day"], [3_600_000, "hour"], [60_000, "min"]] as const) {
    if (abs >= ms) {
      const n = Math.round(abs / ms);
      const label = `${n} ${name}${n === 1 ? "" : "s"}`;
      return diff > 0 ? `in ${label}` : `${label} ago`;
    }
  }
  return "now";
}
export function daysUntil(dateOnly: string) {
  return Math.max(0, Math.ceil((new Date(dateOnly + "T09:00:00Z").getTime() - Date.now()) / 86_400_000));
}
export function greeting() {
  const h = Number(f({ hour: "2-digit", hour12: false }).format(new Date()));
  return h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening";
}
export function formatMark(mark: number | string | null | undefined, max: number | string | null | undefined) {
  if (mark === null || mark === undefined) return null;
  const n = (v: number | string) => (Number.isInteger(Number(v)) ? String(Number(v)) : Number(v).toFixed(1));
  return max === null || max === undefined ? n(mark) : `${n(mark)} / ${n(max)}`;
}

/** The current time, kept out of render code so React's purity lint stays happy. */
export const nowMs = () => Date.now();
