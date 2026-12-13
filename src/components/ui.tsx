/**
 * The app's building blocks. Screens are made only from these, so spacing,
 * type and colour stay consistent everywhere.
 */
import { Ionicons } from "@expo/vector-icons";
import * as Haptics from "expo-haptics";
import type { ComponentProps, ReactNode } from "react";
import {
  ActivityIndicator,
  Platform,
  Pressable,
  ScrollView,
  StyleSheet,
  Text as RNText,
  TextInput,
  View,
  type PressableProps,
  type StyleProp,
  type TextInputProps,
  type TextStyle,
  type ViewStyle,
  type RefreshControlProps,
} from "react-native";
import { SafeAreaView, type Edge } from "react-native-safe-area-context";
import { colors, fonts, maxWidth, radius, shadow, space, type, type TypeVariant } from "@/theme";

export type IconName = ComponentProps<typeof Ionicons>["name"];

export function Text({
  variant = "body",
  color = colors.ink,
  align,
  style,
  children,
  numberOfLines,
  selectable,
}: {
  variant?: TypeVariant;
  color?: string;
  align?: TextStyle["textAlign"];
  style?: StyleProp<TextStyle>;
  children: ReactNode;
  numberOfLines?: number;
  selectable?: boolean;
}) {
  return (
    <RNText
      style={[type[variant], { color, textAlign: align }, style]}
      numberOfLines={numberOfLines}
      selectable={selectable}
      maxFontSizeMultiplier={1.4}
    >
      {children}
    </RNText>
  );
}

/** A screen: safe area, paper background, centred column, optional scroll. */
export function Screen({
  children,
  scroll = true,
  edges = ["top"],
  background = colors.paper,
  refreshControl,
  contentStyle,
  footer,
}: {
  children: ReactNode;
  scroll?: boolean;
  edges?: Edge[];
  background?: string;
  refreshControl?: React.ReactElement<RefreshControlProps>;
  contentStyle?: StyleProp<ViewStyle>;
  footer?: ReactNode;
}) {
  const inner = <View style={[styles.column, contentStyle]}>{children}</View>;
  return (
    <SafeAreaView edges={edges} style={{ flex: 1, backgroundColor: background }}>
      {scroll ? (
        <ScrollView
          contentContainerStyle={styles.scroll}
          keyboardShouldPersistTaps="handled"
          refreshControl={refreshControl}
          showsVerticalScrollIndicator={false}
        >
          {inner}
        </ScrollView>
      ) : (
        <View style={[styles.scroll, { flex: 1 }]}>{inner}</View>
      )}
      {footer ? <View style={[styles.footer, { backgroundColor: background }]}><View style={styles.footerInner}>{footer}</View></View> : null}
    </SafeAreaView>
  );
}

export function Card({ children, style, tone = "white", onPress }: { children: ReactNode; style?: StyleProp<ViewStyle>; tone?: "white" | "ink" | "soft" | "highlight"; onPress?: () => void }) {
  const bg = { white: colors.card, ink: colors.ink, soft: colors.blueSoft, highlight: colors.highlightSoft }[tone];
  const body = (
    <View style={[styles.card, { backgroundColor: bg, borderColor: tone === "white" ? colors.mist : bg }, tone === "white" && shadow, style]}>
      {children}
    </View>
  );
  if (!onPress) return body;
  // The pressable wrapper has to take the card's place in a row (flex, width).
  const { flex, flexGrow, flexShrink, flexBasis, width, alignSelf } = StyleSheet.flatten(style) ?? {};
  return (
    <Pressable onPress={onPress} accessibilityRole="button" style={({ pressed }) => [{ flex, flexGrow, flexShrink, flexBasis, width, alignSelf }, pressed && styles.pressed]}>
      {body}
    </Pressable>
  );
}

type ButtonTone = "primary" | "highlight" | "secondary" | "ghost" | "ghostOnInk" | "danger" | "onInk";

export function Button({
  label,
  onPress,
  tone = "primary",
  icon,
  loading,
  disabled,
  compact,
  style,
  accessibilityHint,
}: {
  label: string;
  onPress?: PressableProps["onPress"];
  tone?: ButtonTone;
  icon?: IconName;
  loading?: boolean;
  disabled?: boolean;
  compact?: boolean;
  style?: StyleProp<ViewStyle>;
  accessibilityHint?: string;
}) {
  const t = {
    primary: { bg: colors.blue, fg: colors.white, border: colors.blue },
    highlight: { bg: colors.highlight, fg: colors.ink, border: colors.highlight },
    secondary: { bg: colors.card, fg: colors.blue, border: colors.mistStrong },
    ghost: { bg: "transparent", fg: colors.blue, border: "transparent" },
    ghostOnInk: { bg: "transparent", fg: colors.white, border: "transparent" },
    danger: { bg: colors.card, fg: colors.red, border: colors.redSoft },
    onInk: { bg: "rgba(255,255,255,0.1)", fg: colors.white, border: "rgba(255,255,255,0.25)" },
  }[tone];
  const off = disabled || loading;
  return (
    <Pressable
      onPress={(e) => {
        if (Platform.OS !== "web") Haptics.selectionAsync().catch(() => {});
        onPress?.(e);
      }}
      disabled={off}
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityHint={accessibilityHint}
      accessibilityState={{ disabled: !!off, busy: !!loading }}
      style={({ pressed }) => [
        styles.button,
        compact && styles.buttonCompact,
        // Text-only buttons line up with the text around them.
        compact && (tone === "ghost" || tone === "ghostOnInk") && { paddingHorizontal: 0 },
        { backgroundColor: t.bg, borderColor: t.border, opacity: off ? 0.55 : 1 },
        pressed && styles.pressed,
        style,
      ]}
    >
      {loading ? (
        <ActivityIndicator color={t.fg} />
      ) : (
        <>
          {icon ? <Ionicons name={icon} size={20} color={t.fg} /> : null}
          <Text variant="bodyStrong" color={t.fg}>{label}</Text>
        </>
      )}
    </Pressable>
  );
}

export function Chip({ label, selected, onPress, icon }: { label: string; selected?: boolean; onPress?: () => void; icon?: IconName }) {
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityState={{ selected: !!selected }}
      style={({ pressed }) => [styles.chip, selected && styles.chipOn, pressed && styles.pressed]}
    >
      {icon ? <Ionicons name={icon} size={16} color={selected ? colors.white : colors.ink} /> : null}
      <Text variant="small" color={selected ? colors.white : colors.ink} style={{ fontFamily: fonts.bold }}>{label}</Text>
    </Pressable>
  );
}

/** A large selectable row used in onboarding and settings. */
export function Option({
  title,
  subtitle,
  selected,
  onPress,
  emoji,
  multi,
}: {
  title: string;
  subtitle?: string;
  selected?: boolean;
  onPress: () => void;
  emoji?: string;
  multi?: boolean;
}) {
  return (
    <Pressable
      onPress={onPress}
      accessibilityRole={multi ? "checkbox" : "radio"}
      accessibilityState={{ checked: !!selected }}
      style={({ pressed }) => [styles.option, selected && styles.optionOn, pressed && styles.pressed]}
    >
      {emoji ? <Text variant="heading" style={{ width: 30, textAlign: "center" }}>{emoji}</Text> : null}
      <View style={{ flex: 1 }}>
        <Text variant="bodyStrong">{title}</Text>
        {subtitle ? <Text variant="small" color={colors.slate}>{subtitle}</Text> : null}
      </View>
      <View style={[multi ? styles.tickSquare : styles.tickRound, selected && styles.tickOn]}>
        {selected ? <Ionicons name="checkmark" size={15} color={colors.white} /> : null}
      </View>
    </Pressable>
  );
}

export function Field({ label, hint, error, ...props }: TextInputProps & { label: string; hint?: string; error?: string }) {
  return (
    <View style={{ gap: space.xs }}>
      <Text variant="small" style={{ fontFamily: fonts.bold }}>{label}</Text>
      <TextInput
        placeholderTextColor={colors.slate}
        style={[styles.input, error ? { borderColor: colors.red } : null, props.multiline && { minHeight: 96, textAlignVertical: "top", paddingTop: space.sm }]}
        accessibilityLabel={label}
        {...props}
      />
      {error ? <Text variant="small" color={colors.red}>{error}</Text> : hint ? <Text variant="small" color={colors.slate}>{hint}</Text> : null}
    </View>
  );
}

export function ProgressBar({ value, color = colors.blue, track = colors.mist, height = 8 }: { value: number; color?: string; track?: string; height?: number }) {
  const pct = Math.max(0, Math.min(1, value));
  return (
    <View style={{ height, borderRadius: height, backgroundColor: track, overflow: "hidden" }} accessibilityRole="progressbar" accessibilityValue={{ min: 0, max: 100, now: Math.round(pct * 100) }}>
      <View style={{ width: `${pct * 100}%`, height, borderRadius: height, backgroundColor: color }} />
    </View>
  );
}

export function Tag({ label, tone = "neutral" }: { label: string; tone?: "neutral" | "blue" | "green" | "amber" | "red" | "highlight" }) {
  const t = {
    neutral: [colors.mist, colors.ink],
    blue: [colors.blueSoft, colors.blue],
    green: [colors.greenSoft, colors.green],
    amber: [colors.amberSoft, colors.amber],
    red: [colors.redSoft, colors.red],
    highlight: [colors.highlight, colors.ink],
  }[tone];
  return (
    <View style={[styles.tag, { backgroundColor: t[0] }]}>
      <Text variant="caption" color={t[1]}>{label}</Text>
    </View>
  );
}

export function SectionTitle({ title, action, onAction }: { title: string; action?: string; onAction?: () => void }) {
  return (
    <View style={styles.sectionTitle}>
      <Text variant="heading">{title}</Text>
      {action ? (
        <Pressable onPress={onAction} accessibilityRole="link" hitSlop={8}>
          <Text variant="small" color={colors.blue} style={{ fontFamily: "DMSans_700Bold" }}>{action}</Text>
        </Pressable>
      ) : null}
    </View>
  );
}

export function Row({ icon, title, subtitle, right, onPress, tint = colors.ink }: { icon?: IconName; title: string; subtitle?: string; right?: ReactNode; onPress?: () => void; tint?: string }) {
  const body = (
    <View style={styles.row}>
      {icon ? (
        <View style={styles.rowIcon}><Ionicons name={icon} size={20} color={tint} /></View>
      ) : null}
      <View style={{ flex: 1, gap: 2 }}>
        <Text variant="bodyStrong" numberOfLines={2}>{title}</Text>
        {subtitle ? <Text variant="small" color={colors.slate} numberOfLines={2}>{subtitle}</Text> : null}
      </View>
      {right ?? (onPress ? <Ionicons name="chevron-forward" size={18} color={colors.slate} /> : null)}
    </View>
  );
  return onPress ? (
    <Pressable onPress={onPress} accessibilityRole="button" style={({ pressed }) => pressed && styles.pressed}>{body}</Pressable>
  ) : body;
}

export function Divider() {
  return <View style={{ height: 1, backgroundColor: colors.mist }} />;
}

export function Empty({ icon = "sparkles-outline", title, body, action, onAction }: { icon?: IconName; title: string; body?: string; action?: string; onAction?: () => void }) {
  return (
    <View style={styles.empty}>
      <Ionicons name={icon} size={28} color={colors.slate} />
      <Text variant="bodyStrong" align="center">{title}</Text>
      {body ? <Text variant="small" color={colors.slate} align="center">{body}</Text> : null}
      {action ? <Button label={action} onPress={onAction} tone="secondary" compact /> : null}
    </View>
  );
}

export function Banner({ tone = "blue", text }: { tone?: "blue" | "red" | "green" | "amber"; text: string }) {
  const t = { blue: [colors.blueSoft, colors.ink], red: [colors.redSoft, colors.red], green: [colors.greenSoft, colors.green], amber: [colors.amberSoft, colors.ink] }[tone];
  return (
    <View style={[styles.banner, { backgroundColor: t[0] }]} accessibilityRole={tone === "red" ? "alert" : undefined}>
      <Text variant="small" color={t[1]}>{text}</Text>
    </View>
  );
}

export function Loading() {
  return (
    <View style={{ flex: 1, alignItems: "center", justifyContent: "center", backgroundColor: colors.paper }}>
      <ActivityIndicator color={colors.blue} size="large" />
    </View>
  );
}

export const styles = StyleSheet.create({
  scroll: { flexGrow: 1, alignItems: "center", paddingHorizontal: space.lg, paddingTop: space.md, paddingBottom: space.xxxl },
  column: { width: "100%", maxWidth, gap: space.md },
  footer: { paddingHorizontal: space.lg, paddingTop: space.sm, paddingBottom: space.md, alignItems: "center", backgroundColor: colors.paper },
  footerInner: { width: "100%", maxWidth, gap: space.xs },
  card: { borderRadius: radius.lg, borderWidth: 1, padding: space.md, gap: space.sm },
  pressed: { opacity: 0.75, transform: [{ scale: 0.99 }] },
  button: { minHeight: 54, borderRadius: radius.md, borderWidth: 1.5, paddingHorizontal: space.lg, flexDirection: "row", alignItems: "center", justifyContent: "center", gap: space.xs },
  buttonCompact: { minHeight: 44, paddingHorizontal: space.md, alignSelf: "flex-start" },
  chip: { minHeight: 40, paddingHorizontal: space.sm, borderRadius: radius.pill, borderWidth: 1.5, borderColor: colors.mistStrong, backgroundColor: colors.card, flexDirection: "row", alignItems: "center", gap: 6 },
  chipOn: { backgroundColor: colors.ink, borderColor: colors.ink },
  option: { minHeight: 64, flexDirection: "row", alignItems: "center", gap: space.sm, padding: space.md, borderRadius: radius.md, borderWidth: 1.5, borderColor: colors.mist, backgroundColor: colors.card },
  optionOn: { borderColor: colors.blue, backgroundColor: colors.blueSoft },
  tickRound: { width: 24, height: 24, borderRadius: 12, borderWidth: 2, borderColor: colors.mistStrong, alignItems: "center", justifyContent: "center" },
  tickSquare: { width: 24, height: 24, borderRadius: 7, borderWidth: 2, borderColor: colors.mistStrong, alignItems: "center", justifyContent: "center" },
  tickOn: { backgroundColor: colors.blue, borderColor: colors.blue },
  input: { minHeight: 52, borderRadius: radius.md, borderWidth: 1.5, borderColor: colors.mistStrong, backgroundColor: colors.card, paddingHorizontal: space.md, ...type.body, color: colors.ink },
  tag: { alignSelf: "flex-start", borderRadius: radius.pill, paddingHorizontal: 10, paddingVertical: 4 },
  sectionTitle: { flexDirection: "row", alignItems: "center", justifyContent: "space-between", marginTop: space.xs },
  row: { minHeight: 60, flexDirection: "row", alignItems: "center", gap: space.sm, paddingVertical: space.sm },
  rowIcon: { width: 40, height: 40, borderRadius: radius.sm, backgroundColor: colors.paper, alignItems: "center", justifyContent: "center" },
  empty: { alignItems: "center", gap: space.xs, paddingVertical: space.xl, paddingHorizontal: space.md, borderRadius: radius.lg, borderWidth: 1.5, borderStyle: "dashed", borderColor: colors.mistStrong },
  banner: { borderRadius: radius.md, paddingHorizontal: space.md, paddingVertical: space.sm },
});
