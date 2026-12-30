# API (Supabase)

The backend is the Supabase project that gcse2med.com uses. Its auth, profile, progress, tuition and messaging tables already exist there. This folder adds the tables the iPhone app needs for content.

- `migrations/`: run these in order in the Supabase SQL editor.
- `seed/`: the flashcards (7,737: 2,706 Biology, 2,073 Chemistry, 2,958 Physics) and questions (718), and the 862 chapters that link cards to spec points. Run these after the migrations. Any of them can be run again safely.
- `spec/`: which spec point each chapter covers (AQA codes are the official 4.x.x.x headings, OCR the official sub-topics like C1.2, Edexcel topic parts like 3.4: these are ours, not Edexcel's own numbers), and the section titles the spec path groups them under.
- `source/flashcards_v3.json`: the upgraded cards. `scripts/build-flashcards.py` turns them into the seed.

If the app says there's no content, the seed hasn't been loaded into the project it points at. See [docs/setup.md](../../docs/setup.md).
