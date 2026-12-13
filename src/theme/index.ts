/**
 * GCSE2MED design tokens. Every colour, size and gap in the app comes from
 * here, so screens stay consistent: no one-off font sizes or spacings.
 */
import { Platform } from "react-native";

export const colors = {
  paper: "#F4F7FC", // app background
  card: "#FFFFFF",
  ink: "#0B1533", // primary text and dark panels
  inkSoft: "#14214A", // raised surface on dark panels
  slate: "#5B6785", // secondary text
  mist: "#E3E9F5", // borders, tracks
  mistStrong: "#CDD6E8",
  blue: "#2B59FF", // primary actions, links
  blueSoft: "#EAF0FF",
  highlight: "#FFE14D", // the GCSE2MED highlighter
  highlightSoft: "#FFF7CC",
  green: "#14A06B",
  greenSoft: "#E3F6EE",
  amber: "#D98A00",
  amberSoft: "#FFF1D6",
  red: "#E5484D",
  redSoft: "#FDECEC",
  white: "#FFFFFF",
  onInkMuted: "#9AA7CF",
} as const;

export const subjectColors: Record<string, string> = {
  maths: "#2B59FF",
  biology: "#14A06B",
  chemistry: "#7C3AED",
  physics: "#E2611B",
  english: "#D63384",
};

export const fonts = {
  regular: "DMSans_400Regular",
  medium: "DMSans_500Medium",
  bold: "DMSans_700Bold",
  extraBold: "DMSans_800ExtraBold",
  display: "ArchivoBlack_400Regular",
} as const;

/**
 * The type scale. Text sizes only ever come from these seven styles.
 * Line heights are fixed so rows line up across screens.
 */
export const type = {
  display: { fontFamily: fonts.display, fontSize: 30, lineHeight: 34, letterSpacing: -0.4 },
  title: { fontFamily: fonts.extraBold, fontSize: 24, lineHeight: 30, letterSpacing: -0.3 },
  heading: { fontFamily: fonts.bold, fontSize: 18, lineHeight: 24, letterSpacing: -0.1 },
  body: { fontFamily: fonts.regular, fontSize: 16, lineHeight: 23 },
  bodyStrong: { fontFamily: fonts.bold, fontSize: 16, lineHeight: 23 },
  small: { fontFamily: fonts.medium, fontSize: 14, lineHeight: 20 },
  caption: { fontFamily: fonts.bold, fontSize: 12, lineHeight: 16, letterSpacing: 0.2 },
} as const;
export type TypeVariant = keyof typeof type;

export const space = { xxs: 4, xs: 8, sm: 12, md: 16, lg: 20, xl: 24, xxl: 32, xxxl: 48 } as const;
export const radius = { sm: 10, md: 14, lg: 20, xl: 28, pill: 999 } as const;

/** Content never stretches wider than this on tablets and the web. */
export const maxWidth = 560;

export const shadow = Platform.select({
  ios: { shadowColor: "#0B1533", shadowOpacity: 0.06, shadowRadius: 12, shadowOffset: { width: 0, height: 4 } },
  android: { elevation: 1 },
  default: {},
});

export const hitSlop = { top: 8, bottom: 8, left: 8, right: 8 };
