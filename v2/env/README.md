# Build settings

`production.json` points the apps at the live Supabase project. Both values are public
(the publishable key is meant to ship inside the app); never put the service-role key or
database password in this folder.

```sh
cd apps/student && flutter run --dart-define-from-file=../../env/production.json
cd apps/admin   && flutter run -d chrome --dart-define-from-file=../../env/production.json
```

Without `--dart-define-from-file` the apps use the local `npx supabase start` backend.
