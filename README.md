# GCSE2MED app

The GCSE2MED revision app for iPhone and Android (and the web), built with Expo.
It uses the **same Supabase project and the same accounts as gcse2med.com**, so a
student logs in with one email and password everywhere and sees the same
progress, lessons, messages and marks.

## What's in it

**For every student**

- **Onboarding** in 12 short steps: year, exam board, subjects, tiers/route, how
  each subject feels, where marks are lost, routine and reminders, a 5-question
  quick check, a starting map, class code, notifications. It never predicts or
  claims a grade. The map shows what the student actually got right, topic by topic.
- **Today**: a short daily plan (cards due, questions on the weakest topic,
  mistakes to fix), a streak, weak spots and an exam countdown.
- **Flashcards**: the website's own cards (Biology 2,107, Chemistry 1,495, Physics 2,319),
  filtered to the student's board, route and tier. Card types: flip, fill the gaps,
  multiple choice and match-up, scheduled in boxes like the website.
- **Exam-style questions** (Maths 133, Biology 157, Chemistry 210, Physics 218):
  the student says "Sure" or "Not sure" before checking. "Sure but wrong"
  answers go to the top of the mistake bank. After a wrong answer they tag why
  (didn't know it / exam technique / careless slip).
- **Mistake bank**, **Progress** (week chart, topic map: secure / getting there /
  weak spot), a **weekly leaderboard** (usernames only, opt-out, based on effort
  not grades), **Settings** with account deletion.
- **Free vs full**: free accounts get 40 flashcards and 15 questions a day.
  Tutored students get everything. The Plans screen shows £6/month and £20/year,
  but payments aren't wired yet (see "Before the stores").

**For tutored students** (anyone who's entered a class code)

- **Lessons tab**: the next lesson with a "Join on Teams" button (yellow and
  "now" within 15 minutes), upcoming lessons, add to calendar.
- **Chat with their tutor**: text, photos from the camera or library, PDFs and
  Word files. Class announcements. No student-to-student messaging.
- **Hand in work**: photos or files per assignment, with a note. Then the mark,
  feedback and where marks were lost.
- **Notifications** for new or moved lessons, reminders 24 hours and 1 hour
  before, tutor replies, new work and marks. Tapping one opens the right screen.

**For tutors** the app shows what needs them: the next lesson they're teaching,
unread messages (and replies), and how much work is waiting to be marked.
Scheduling, setting work, marking and the gradebook are in the website's tutor
portal, which opens from the app.

## Run it

```bash
npm install
cp .env.example .env.local   # fill in the Supabase URL and key (same as the website)
npx expo start               # scan the QR code with Expo Go, or press i / a / w
```

`npm run check` runs the type check and lint. Both are clean.

## Run it in Xcode (iOS Simulator)

The `ios/` folder is a normal Xcode project, generated from this code with
`npx expo prebuild`. It runs the same screens: Xcode builds the iPhone shell, and
the app's code comes from this folder, so edits show up straight away.

You need a Mac with **Xcode** (App Store), **Node 20+** (`brew install node`) and
**CocoaPods** (`brew install cocoapods`). Then, once:

```bash
npm install
cp .env.example .env.local      # put in the Supabase URL and key, same as the website
cd ios && pod install && cd ..  # downloads the iOS libraries (a few minutes)
```

Every time:

1. In Terminal, in this folder: `npx expo start` and leave it running.
2. Open **`ios/GCSE2MED.xcworkspace`**. Use the `.xcworkspace`, not the `.xcodeproj`.
3. At the top of Xcode pick a simulator (e.g. iPhone 16), then press **Run** (⌘R).

Or skip Xcode's window: `npx expo run:ios` builds and opens the simulator in one go.

Good to know:

- **Signing.** The simulator needs no Apple account. To run on your own iPhone,
  choose your team under the GCSE2MED target → Signing & Capabilities.
- **Push notifications** don't arrive in the simulator. Everything else (chat,
  camera roll uploads, lessons) works. Test push on a real phone.
- **If you change `app.json`** (name, icon, permissions, plugins), regenerate
  the project with `npx expo prebuild --platform ios --clean`, then `pod install`
  again. Don't hand-edit files in `ios/`, because that command overwrites them.
- **"node: command not found" in Xcode**: create `ios/.xcode.env.local`
  containing `export NODE_BINARY=$(which node)` (run `which node` to check the path).

## Content

`src/content/` holds the flashcards and questions, copied from the website repo
so the app works offline:

```bash
npm run content   # expects the website repo at ../gcse2med-web
```

Run it whenever the website's question banks or flashcards change, then commit
the JSON.

## How it's put together

| Path | What |
| --- | --- |
| `src/app/` | Screens (Expo Router). `(tabs)/` is Today, Practise, Lessons, Progress, Me |
| `src/app/_layout.tsx` | Fonts, sign-in state, and which screens show for signed-out, onboarding and signed-in users |
| `src/components/ui.tsx` | The only text styles, buttons, cards and fields. Every screen uses these |
| `src/theme/index.ts` | Colours, the seven text styles, spacing, radius |
| `src/lib/auth.tsx` | Session, profile, tuition, unread counts |
| `src/lib/progress.ts`, `outbox.ts` | Saving practice to the account, with an offline queue |
| `src/lib/push.ts` | Push notification registration and tap routing |
| `src/lib/plan.ts` | Builds Today's plan |

**Text sizes.** There are exactly seven text styles (display, title, heading,
body, bodyStrong, small, caption) in `src/theme`, used through `<Text variant>`.
Screens don't set their own font sizes, so everything stays consistent. Content
sits in a centred column up to 560 points wide, so it reads well on phones,
tablets and the web.

## Build for the stores

1. `npm i -g eas-cli`, `eas login`, then `eas init`. That puts your project id in
   `app.json` (`extra.eas.projectId`), which push notifications need.
2. Set the env vars for builds: `eas env:create --name EXPO_PUBLIC_SUPABASE_URL ...`
   (and the key and `EXPO_PUBLIC_SITE_URL`) for the `production` and `preview` environments.
3. iOS: an Apple Developer account (£79/year). `eas credentials` sets up the push key.
4. Android: a Google Play developer account ($25 once). Push needs a Firebase
   project's FCM V1 key uploaded with `eas credentials`. That's the only part of
   Firebase the app uses.
5. `eas build --profile preview` makes test builds for your phones.
   `eas build --profile production` then `eas submit` sends to the stores.

Bundle id / package: `uk.gcse2med.app`. Change it in `app.json` before the first
build if you'd rather use something else. It can't change after release.

## Before the stores

- **Payments.** The Plans screen is honest that subscriptions open at launch.
  To charge £6/£20, set up the products in App Store Connect and Play Console and
  add RevenueCat (`react-native-purchases`). Then send its webhook to a small
  Edge Function that writes to the `subscriptions` table. The database already
  treats an active row there as full access. Apple and Google require in-app
  purchase for digital content bought inside the app.
- **Under-18s.** Students are 13+ (the sign-up asks). For the App Store age
  rating, answer the questionnaire honestly (chat with tutors = user-generated
  content, moderated). Google Play: target audience 13–17 and 18+, which puts you under the
  Families policy. Fill in the Data safety form: email, name, photos the user
  uploads, and app activity, none of it sold or shared for ads.
- **Account deletion** is in Settings (both stores require it). It also deletes
  the website account, because it's the same account.
- **Privacy policy URL**: `https://gcse2med.com/privacy`. It needs updating to
  mention the app, chat and homework photos before submission.
- **Screenshots**: take them from a preview build, ideally of the demo accounts
  from the website's `scripts/seed-demo.mjs`.
