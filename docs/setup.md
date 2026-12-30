# Setup

## Developer preview (no setup)

In a Debug build, tap **Developer preview** on the welcome screen. The whole app then runs on the phone with sample data (a tutored student with lessons, chat, marked work and a few weeks of progress) and the real flashcards and questions, with no Supabase project.

- **Tutored student** opens on Today with everything filled in. **New student** starts at onboarding. In onboarding, any class code works.
- Answers, messages and handed-in work are saved on the phone. The tutor replies to a message after a few seconds.
- The Me tab has **Restart as tutored student**, **Restart as new student** and **Leave preview**.
- You can skip the welcome screen by adding these arguments in Xcode (Product → Scheme → Edit Scheme → Run → Arguments): `-DevPreview tutored` (or `new`), and optionally `-DevTab practise` (or `today`, `lessons`, `progress`, `me`).

The code is in `apps/ios/GCSE2MED/DevPreview.swift`. A Debug-only build step copies `apps/api/seed/*.sql` into the app for it. Release builds contain neither.

## 1. Supabase (once per project)

Use the Supabase project the website already uses. In the dashboard, open **SQL Editor** and run these files in order:

1. `apps/api/migrations/0001_content.sql` creates the content tables.
2. `apps/api/migrations/0002_flashcards_v2.sql` adds chapters, diagrams and spec codes for the flashcards.
3. `apps/api/migrations/0004_student_data.sql` saves past papers and spec checklist ticks to the account. It needs the website's accounts migration first (it uses `profiles`). Until you run it, both stay on the phone. (There is no 0003: that was the XP system, now removed. If you ran it before, it does no harm.)
4. Every file in `apps/api/seed/`, in name order (`01_…` to `07_…`). The large ones can be pasted one at a time. Each file can be run again safely.

Alternatively, run them with `psql "$DATABASE_URL" -f <file>`.

## 2. App keys

```sh
cp apps/ios/GCSE2MED/Secrets.example.xcconfig apps/ios/GCSE2MED/Secrets.xcconfig
```

Fill in the values from **Settings → API** in Supabase:

```
GCSE2MED_SUPABASE_HOST = YOUR-PROJECT.supabase.co
GCSE2MED_SUPABASE_KEY = sb_publishable_...
GCSE2MED_SITE_HOST = gcse2med.com
```

Write the host without `https://`, because `//` starts a comment in xcconfig files. Only use the publishable (anon) key. Never put the service role key in the app. `Secrets.xcconfig` is git-ignored.

Then run `python3 apps/ios/generate_project.py` so the project picks the file up, and run the app from Xcode.

## 3. Updating content

The Biology, Chemistry and Physics flashcards come from `apps/api/source/flashcards_v3.json`, with the spec mapping in `apps/api/spec/`. After changing either, rebuild their seeds:

```sh
python3 scripts/build-flashcards.py     # rewrites seed 01 and 04 to 07
```

Card diagrams live in the app (`apps/ios/GCSE2MED/CardImages`), not in Supabase.

Exam questions come from the website. When they change, run one of these (then `build-flashcards.py` again, because this rewrites the flashcard seeds too):

```sh
node scripts/import-content.mjs ../gcse2med-web --sql      # rewrite apps/api/seed/*.sql
SUPABASE_URL=… SUPABASE_SERVICE_ROLE_KEY=… \
node scripts/import-content.mjs ../gcse2med-web --upload   # send straight to Supabase
```

The service role key is only used on your Mac for this upload. Phones pick the change up the next time they open.

## Adding Swift files

Add the file to `apps/ios/GCSE2MED/`, then run `python3 apps/ios/generate_project.py`.

## Push notifications

The app registers with APNs and saves its token to `push_tokens` with `platform = 'ios'`. To deliver pushes, the sender (the `dispatch-notifications` function) must send those tokens through APNs, and the app needs the Push Notifications capability with a signing team. The daily study reminder is a local notification and works without a server.
