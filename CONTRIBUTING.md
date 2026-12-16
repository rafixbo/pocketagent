# Contributing to PocketAgent

Thanks for your interest in PocketAgent — an Android Flutter BYOK (bring your
own key) AI-agent app. Users connect their own third-party API keys; there is
no PocketAgent backend, account, or telemetry. Contributions that keep that
model intact are very welcome.

Please read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first; it explains
the layers, the provider-adapter design, the tool loop, and the storage split
(secure storage for keys, local JSON/shared preferences for everything else).

## Ground rules (non-negotiable)

These protect users and keep the project within providers' terms. Pull
requests that break them will not be merged:

1. **Official APIs, user's own keys only.** No shared/embedded keys, no key
   pools, no gateway or reselling, no scraping consumer chat products, no
   spoofing official app clients, no rotating keys or identities to evade
   rate limits or other provider restrictions.
2. **No backend, no telemetry.** Do not add analytics, crash reporting that
   phones home, remote config, or any PocketAgent-operated server dependency.
   The device talks only to endpoints the user configured (plus tools the user
   approved).
3. **Keys stay secret.** Keys live only in secure storage, are read only at
   request time, and must never be logged, shown in full after saving, put in
   exports, tests, fixtures, screenshots, or issue reports.
4. **Fail closed.** Never silently retry with a different key/provider, drop
   tools or images from a request, or degrade to a mode the user did not
   choose. Surface the provider's error.
5. **User approval for side effects.** New tools that leave the device or
   mutate local data must go through the approval flow by default.
6. **English only in code.** Code, comments, logs, and UI string keys are in
   English. (Bangla UI translations live in the locale string table — that is
   the one place Bangla text belongs.)

## Ways to contribute

- Bug reports and fixes.
- New provider **presets** (data only: name, base URL, auth style, adapter
  family, model-list support, key-signup hint) for services with official
  APIs — plus a [docs/PROVIDERS.md](docs/PROVIDERS.md) entry.
- Adapter improvements (OpenAI-compatible, Anthropic, Gemini), SSE parser
  robustness, and recorded-fixture tests.
- UI/UX polish, accessibility, and Bangla translation fixes.
- Documentation fixes and clarifications.

## Development setup

Prerequisites: Flutter SDK (stable channel) with Dart, Android SDK, and an
Android device or emulator.

```bash
git clone <repository-url>
cd pocketagent
flutter pub get
flutter analyze
flutter test
flutter run
```

You will need your own API key from at least one provider to test live chat
(see [docs/PROVIDERS.md](docs/PROVIDERS.md)), or a local Ollama server for
key-free testing. Never commit a real key — use the app's profile UI, which
stores it in secure storage on the device/emulator.

## Testing expectations

- `flutter analyze` and `flutter test` must pass.
- Add or update tests for behaviour you change:
  - SSE parser and adapter mapping changes need recorded JSON fixtures
    (sanitised — no real keys, account ids, or personal data).
  - Tool-loop changes (approval, rejection, iteration cap, mid-stream error)
    should be covered with the fake adapter, not live providers.
  - Export/import changes must assert that keys are absent from exports.
- No live-provider tests in CI, and no real keys in the repo or CI secrets.
  Manual smoke testing against a preset is welcome in the PR description:
  name the provider/model and what you verified.

## Pull request process

1. Open an issue first for large changes (new adapter family, storage schema
   change, new tool) so the design can be agreed before you build it.
2. Keep PRs focused: one feature or fix per PR, with tests and docs updated in
   the same PR.
3. Match the existing code style; run the formatter (`dart format .`) and
   follow `analysis_options.yaml` lints.
4. Update [CHANGELOG.md](CHANGELOG.md) under an "Unreleased" heading.
5. Describe how you tested: automated tests plus any manual device/provider
   checks. Note plainly what you could not verify.
6. Storage schema changes must include a migration path for existing users'
   local data and a schema-version bump.

## Reporting bugs

Open an issue with:

- Android version and device/emulator.
- Provider preset (or custom endpoint type), model name, and whether tools /
  images / streaming were involved.
- Exact error text shown in the app (redact anything secret).
- Steps to reproduce.

**Never paste an API key** into an issue, PR, log, or screenshot. If you
accidentally expose a key, revoke/rotate it in the provider dashboard
immediately.

## Reporting security issues

Do not open a public issue for security vulnerabilities. Follow
[SECURITY.md](SECURITY.md) for private reporting.

## Code of conduct

Be respectful and constructive. Assume good faith, critique code rather than
people, and keep discussions focused on the project. Maintainers may close
issues or PRs that violate the ground rules above or this conduct expectation.
