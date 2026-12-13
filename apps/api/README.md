# API (Supabase)

The backend is the Supabase project that gcse2med.com uses. Its auth, profile, progress, tuition and messaging tables already exist there. This folder adds the tables the iPhone app needs for content.

- `migrations/`: run these in order in the Supabase SQL editor.
- `seed/`: the flashcards (5,921) and questions (718). Run these after the migration. Any of them can be run again safely.

If the app says there's no content, the seed hasn't been loaded into the project it points at. See [docs/setup.md](../../docs/setup.md).
