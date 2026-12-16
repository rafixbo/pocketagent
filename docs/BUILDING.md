# Build your first app from your phone

PocketAgent builds apps through GitHub Actions — no PC, no Termux, nothing
external to install. The phone is the cockpit; GitHub is the build machine.

## 1. Connect GitHub

Connectors tab → Add connector → GitHub → paste a personal access token
(`repo` + `workflow`, or fine-grained equivalents; see
[CONNECTORS.md](CONNECTORS.md)).

## 2. Scaffold an app

Build dashboard (Connectors → GitHub → Open Build dashboard) →
**New app + build**:

- Pick a repository name.
- Pick a template: **Flutter Android app**, **Kotlin Android app**,
  **React Native / Expo app**, or **Web app**.
- PocketAgent creates the repo, seeds a README and a ready
  `.github/workflows/build.yml` (build + artifact upload), and dispatches
  the first build.

You can also ask the agent in chat: "Create a Flutter app repo called
study-tracker and build it" — it uses `github_create_repo`,
`github_push` and `actions_dispatch` with your approval.

## 3. Watch the build live

The dashboard lists workflow runs with status/conclusion. While a build
runs, PocketAgent polls and updates. Open **Logs** on any run to read the
failing job's log tail in-app.

## 4. Fix loop

When a build fails, PocketAgent reads the failing log, and the agent can
propose a fix diff in chat. You approve, it pushes, and the workflow
re-runs automatically — up to a configurable number of rounds (default 3).
Every push and dispatch is approval-gated and written to the activity log.

## 5. Download and install

**Artifacts** on a successful run downloads the artifact zip, extracts the
APK/AAB, and offers the Android install prompt for APKs. Release builds
can also be published with `release_create`.

## Signing

- **Debug signing** works out of the box; the APK installs directly.
- **Release signing:** generate a keystore, then add it to GitHub Actions
  secrets (`KEYSTORE_BASE64`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`,
  `KEY_PASSWORD`) and reference them in your workflow. Secrets are
  uploaded through the GitHub Actions secrets API, encrypted with the
  repository public key (libsodium sealed box) — PocketAgent's client
  implements the payload flow and fetches the repo public key; if the
  sealed-box step is unavailable in your build, add the secrets in the
  GitHub web UI instead. Never paste keystore passwords into chats, and
  PocketAgent never stores them in plain text.

## Honest limits

- Builds run on GitHub's runners, so they need network and GitHub Actions
  minutes (public repos are free; private repos use your quota).
- Full native toolchains cannot run inside the phone app itself; that is
  exactly what the Actions pipeline is for.
