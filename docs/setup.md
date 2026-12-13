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
2. Every file in `apps/api/seed/`, in name order (`01_…` to `06_…`). The large ones can be pasted one at a time. Each file can be run again safely, because it updates rows that already exist.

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

When the website's flashcards or questions change, run one of these:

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
