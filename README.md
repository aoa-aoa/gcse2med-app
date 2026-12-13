# GCSE2MED

The GCSE2MED revision app for iPhone, built in SwiftUI. It has flashcards and exam questions for each exam board, a daily plan built from your weak spots, a mistake bank, and, for students who have lessons with us, the timetable, tutor chat and marked work. It uses the same accounts as [gcse2med.com](https://gcse2med.com).

## Run it

Open [`apps/ios/GCSE2MED.xcodeproj`](apps/ios/GCSE2MED.xcodeproj) in Xcode, select the **GCSE2MED** scheme and an iPhone simulator, then press Run. You don't need CocoaPods, npm or any packages.

The app opens on the welcome screen. Tap **Developer preview** to use the whole app with sample data and no backend. Real sign-in needs the Supabase settings: see [docs/setup.md](docs/setup.md).

## Folders

```
apps/
  ios/                 SwiftUI app
    GCSE2MED/          Swift source, fonts, assets, Info.plist
    generate_project.py  regenerates GCSE2MED.xcodeproj after adding files
  api/                 Supabase (the backend shared with the website)
    migrations/        SQL to apply, in order
    seed/              the flashcards and questions, as SQL
scripts/
  import-content.mjs   rebuilds the seed (or uploads it) from the website's content
docs/
  setup.md             first-time setup
```

## How it fits together

- **Accounts and data**: Supabase. Sign-in, profiles, progress (`card_progress`, `question_attempts`, `activity_events`), tuition, messages and notifications are the same tables the website uses.
- **Content**: the flashcards and questions are stored in Supabase tables (`content_*`). The app downloads them once, keeps a copy on the phone for offline use, and only downloads again when `content_version()` changes.
- **Offline progress**: answers given without a signal are queued on the phone and sent later.
