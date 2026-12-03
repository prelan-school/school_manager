# ScholaECS upgrade pass — what changed and how to apply it

Apply by copying these files over your project (keeping your own `.aistudio/`, `public/assets/`, `bun.lock`),
then **delete `flutter_app/firestore.rules`** (rules now live only in `./firestore.rules`).
Then: `npm install` (pins the new deps) and run the checks below.

## Security
- `server.ts`: `/api/admin/ai-summary` now requires a Firebase ID token (verified with firebase-admin), reads the role
  from `users/{uid}` server-side, is rate-limited (5 / 10 min / admin), caches identical snapshots 15 min, caps payload
  size, and reads the model from `GEMINI_MODEL` (default unchanged). Cloud Run's service account needs Firestore read access.
- `AdminAiBriefingCard.tsx` + `aiSummaryPayload.ts`: learner names are replaced with `Learner-NNN` before leaving the
  browser and restored in the displayed result.
- `firestore.rules`:
  - FIX: `isInitialAdminSignup()` did not require a verified email, so an unverified account using the bootstrap admin
    address could create itself as admin (spec invariant #2). Now requires `isVerifiedEmail()`.
  - Parent reads require a verified email (was only in the Flutter copy).
  - `audit_logs` create is validated (fields, sizes) and the actor must be the caller (or `usr_admin`/`system_admin` for admins).
  - Single source of truth: Flutter's `firebase.json` now points at `../firestore.rules`; root `firebase.json`,
    `.firebaserc`, `firestore.indexes.json` added. Deploy rules with `firebase deploy --only firestore` from the root.

## Performance
- `App.tsx`, `SandboxWorkspace.tsx`: heavy views and all 12 module screens are `React.lazy` + `Suspense`.

## Tooling
- Scripts: `test`, `test:rules`, `test:e2e`, `build:server`, production `start` (`dist-server/server.js`).
- `Dockerfile`, `.dockerignore`, `.github/workflows/ci.yml` (lint, unit, build, rules emulator, Playwright, Flutter).
- `tests/rules/firestore.rules.test.ts`: the 12 "Dirty Dozen" cases + regression tests. `tests/e2e/smoke.spec.ts`.

## Features
- Learners directory: **Export CSV** (admin; excludes health notes; formula-injection safe).
- Learner profile: **Print / Save as PDF** for the existing term report.
- Deterministic early-warning rules (`src/ecs/earlyWarning.ts`) feed the AI briefing.

## Swahili / English (parent portal first)
- `src/i18n/` (dictionary + `I18nProvider`), wrapped in `main.tsx`. **EN/SW toggle in the top bar**, remembered in
  localStorage, defaults to Swahili if the browser language is Swahili, and sets `<html lang>`.
- Translated: top bar, parent tabs and mobile nav, guardian switcher (incl. child counts), parent diary sign-off and
  its labels. Any string not in the dictionary falls back to English, so coverage can grow module by module
  (add `t('English text')` in the component and the pair in `SW`).
- Please have a Swahili-speaking teacher or parent review the wording before release.

## Not run here (no network / node_modules in my sandbox)
`tsc`, `vite build`, rules-emulator tests and Playwright were NOT executed. Only the new pure unit tests
(csv, early-warning, pseudonymisation) were run — 12/12 pass. Run `npm run lint && npm test && npm run test:rules` first.
Dependency versions for the new packages are set to `latest`; pin them after your first install.

## Behaviour changes to check
- Parents with an unverified email can no longer read learner data (matches security_spec.md).
- Running the app locally without Firebase credentials: the briefing falls back to the local digest (needs a signed-in Firebase admin).
