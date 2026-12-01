# Maths Partner v2

The rebuild of mathspartner.com: a Flutter app for students, a web admin panel, and a Supabase backend.
The old Express site in the repository root keeps running until the cutover.

```
apps/student      Flutter app for students (Android first, iOS later)
apps/admin        Flutter web admin panel
packages/core     shared models, grading rules, data access
supabase/         database schema, security rules, server functions, tests
tools/migrate     one-off import from the old MongoDB and PDFs
```

## Run it locally

Needs Flutter, Node and Docker.

```sh
cd v2
flutter pub get
npx supabase start                  # local backend on http://127.0.0.1:54321
```

Create the first admin: start the admin panel or the student app, sign up, then run this once
(replace the email):

```sh
docker exec -i supabase_db_mathspartner-app psql -U postgres -c \
  "update profiles set role = 'admin' where id = (select id from auth.users where email = 'you@example.com')"
```

```sh
cd apps/admin   && flutter run -d chrome          # admin panel
cd apps/student && flutter run                    # student app on a connected phone or emulator
```

On an Android emulator the computer's localhost is `10.0.2.2`, so run the student app with
`--dart-define=SUPABASE_URL=http://10.0.2.2:54321`.

## Tests

```sh
npx supabase test db                               # security rules and grading (34 checks)
(cd packages/core && flutter test)                 # models, grading, spreadsheet import
(cd apps/student && flutter test)                  # quiz logic, offline storage, sync
(cd tools/migrate && npm install && npm test)      # old-data conversion

# The data layer against the running local backend:
cd packages/core
SUPABASE_SERVICE_KEY=$(cd ../.. && npx supabase status -o json | jq -r .SERVICE_ROLE_KEY) flutter test test/integration
```

## How it works

- **Sign-in is required.** Students read published courses; admins (`profiles.role = 'admin'`) edit everything.
  The rules live in the database (`supabase/migrations`), not in the apps.
- **Two kinds of quiz.**
  - *Practice*: can be downloaded with its answers, taken offline and retaken. The phone shows the score at once;
    the server grades the attempt again when it uploads.
  - *Ranked test*: online only. The server starts the clock, never sends the answers before submission, grades the
    attempt, and puts only a student's first in-time attempt on the leaderboard.
- **Scoring**: +1 correct, minus the quiz's negative mark (0.33 by default) for wrong, 0 for blank.
- **Files** (PDFs, audio) sit in one private storage bucket at `lessons/<lesson id>/<file>`. All file access goes
  through `FileStore` in `packages/core`, so moving files elsewhere later means changing that one class.
- **Paid courses later**: a course with `is_free = false` is readable only by students with a row in
  `entitlements`. Nothing writes to that table yet.

## Going live

1. **Supabase**: create a project (Mumbai region), then `npx supabase link --project-ref <ref>` and `npx supabase db push --remote` (from `v2/`).
   In Auth settings add the redirect URL `com.mathspartner.mathspartner://login-callback`, and enable Google sign-in
   if wanted.
2. **Build the apps** against the live project: add `--dart-define-from-file=../../env/production.json`
   to `flutter run` / `flutter build` (see `env/README.md`).
3. **Import the old content** (see below).
4. **Push notifications** (optional): create a Firebase project, add `google-services.json` to
   `apps/student/android/app/` and apply the google-services Gradle plugin, deploy the function with
   `npx supabase functions deploy send-announcement`, set the `FIREBASE_SERVICE_ACCOUNT` secret, and build the
   student app with `--dart-define=PUSH_ENABLED=true`. This path has not been run against a real Firebase project yet.
5. **Staying on the free tier**: `.github/workflows/supabase-keepalive.yml` (repository root) pings the project daily so
   it is not paused for inactivity, and `supabase-backup.yml` stores a nightly database dump. Both need the
   repository secrets named at the top of each file.

## Admin panel hosting

The admin panel is live at https://mathspartner-app.web.app (Firebase Hosting, project `mathspartner-app`).
To publish a new version:

```sh
cd apps/admin
flutter build web --release --dart-define-from-file=../../env/production.json
firebase deploy --only hosting
```

## Importing the old site's data

From the old server you need a dump or export of the `mathspartner` MongoDB database and the `public/pdf_uploads`
folder.

```sh
cd tools/migrate && npm install

# 1. Dry run: writes nothing, prints what would be imported and what needs attention.
node migrate.mjs --mongo "mongodb://..." --pdf-dir /path/to/pdf_uploads

# 2. Import.
SUPABASE_URL=... SUPABASE_SERVICE_ROLE_KEY=... \
  node migrate.mjs --mongo "mongodb://..." --pdf-dir /path/to/pdf_uploads --apply
```

`--json-dir <folder>` reads `mongoexport --jsonArray` files (`topics.json`, `papers.json`, `user_results.json`) instead
of a live database. `--fetch-audio` also copies Google Drive audio into storage.

What the import decides, all listed in `migration-report.json` for review:

- Top-level folders become courses, deeper folders become sections, items become lessons. Items sitting directly on the
  old home page go into a course called `GENERAL`.
- A quiz that was switched "off" on the old site (test link only) becomes a ranked test; the rest become practice quizzes.
- A quiz with a question whose stored correct answer matches none of its options is imported hidden, to be fixed in
  the admin panel.
- Solution PDFs are re-linked by file name where the old site had lost the link.
- Old results (name only, no accounts) are kept in `legacy_results` and do not appear in the app.

Run the import for the cutover only: running it again later overwrites edits made to imported items in the admin panel.
