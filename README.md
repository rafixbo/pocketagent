<div align="center">

<img src="assets/banner.svg" alt="PocketAgent — your phone coding agent, any AI API" width="100%"/>

# PocketAgent

**Your phone coding agent — any AI API, your keys, everything in-app.**

Grant a folder and the agent codes in it like Codex/Antigravity. Connect
GitHub and build real apps through GitHub Actions. Use a Termux-style CLI
that lives inside the app. Bring your own key for **any** third-party AI
API — no backend, no account, no telemetry, no Termux.

[![CI](https://github.com/rafixbo/pocketagent/actions/workflows/ci.yml/badge.svg)](https://github.com/rafixbo/pocketagent/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/rafixbo/pocketagent?color=7C4DFF)](https://github.com/rafixbo/pocketagent/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-2EE6A8.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Android-0E1016.svg)](#install)
[![BYOK](https://img.shields.io/badge/BYOK-any%20AI%20API-D9345E.svg)](#providers--any-third-party-api)

</div>

---

## Why PocketAgent?

Most AI apps lock you into one provider and a monthly card payment.
PocketAgent is the opposite: a real coding agent on your phone that talks
**directly** to whichever official AI API you configure, with your own key
stored only on the device. Research and competitor analysis:
[docs/RESEARCH.md](docs/RESEARCH.md).

## Feature grid

| | Feature | What it does |
| --- | --- | --- |
| 🔑 | **Any third-party API (BYOK)** | OpenAI, Anthropic, Gemini, OpenRouter, Groq, DeepSeek, Mistral, xAI, Together, Perplexity, Ollama/local, and any OpenAI-compatible endpoint with custom base URL, headers and model |
| 📁 | **Folder coding agent** | Grant one folder (Storage Access Framework); agent reads, searches, edits with diff preview + approval, undo snapshots, `@file` mentions, `AGENTS.md` instructions |
| 💻 | **In-app CLI** | Terminal emulator (ANSI, tabs, extra keys), real `/system/bin/sh` session, sandboxed built-ins, embedded QuickJS, `pkg` package manager — no Termux |
| 🔌 | **Connectors** | Claude-style connectors: GitHub first-class, custom MCP servers, REST/OpenAPI, preset templates; per-connector approval modes |
| 🚀 | **Build apps via GitHub** | Scaffold Flutter/Kotlin/Expo/web, dispatch Actions, watch runs/logs live, agent fix-loop, download APK artifact, install prompt |
| 🤖 | **Agents & tools** | Multiple personas, per-agent provider/model, tool calling, streaming, vision attachments, voice in/out |
| 🧰 | **Built-in Git reading** | Status, diff, log, commit-message generator — in-app, no external git |
| 📊 | **Usage & cost** | Token/cost tracking per provider, prompt library, notes/tasks, folders, search |
| 🌐 | **English + বাংলা** | Full UI language toggle (proper Bengali script), light/dark themes |
| 🔒 | **Private by design** | Keys in Android Keystore secure storage, sent only to your provider; export excludes keys; activity log for every write |

## Screenshots

The app has five tabs: **Chats · Code · Agents · Connectors · Settings**.
Branding: [logo](assets/logo.svg) · [banner](assets/banner.svg) ·
adaptive Android icon in `android/app/src/main/res/`.
<!-- TODO: device screenshots from the maintainer's phone test. -->

## Install

1. Download the APK from [Releases](https://github.com/rafixbo/pocketagent/releases).
   Note: release APKs are currently **debug-signed** (no release keystore yet),
   so a future build may not install over this one — uninstall first if Android
   refuses the update, and export your settings before doing so.
2. Allow "install unknown apps" for your browser/file manager.
3. Open PocketAgent → **Settings → Add provider** → pick a preset or
   **Custom OpenAI-compatible API** → paste your key → **Test connection**.

Build from source:

```bash
git clone https://github.com/rafixbo/pocketagent.git
cd pocketagent
flutter pub get
flutter test
flutter build apk --release
```

## Providers — any third-party API

| Provider | Base URL (preset) | Notes |
| --- | --- | --- |
| OpenAI | `https://api.openai.com/v1` | Tools + vision |
| Anthropic | `https://api.anthropic.com/v1` | Messages API, tool use, vision |
| Google Gemini | `https://generativelanguage.googleapis.com/v1beta` | Function calling, vision |
| OpenRouter | `https://openrouter.ai/api/v1` | Hundreds of models, one key |
| Groq | `https://api.groq.com/openai/v1` | Very fast inference |
| DeepSeek | `https://api.deepseek.com/v1` | Strong coding models |
| Mistral | `https://api.mistral.ai/v1` | Codestral for code |
| xAI | `https://api.x.ai/v1` | Grok models |
| Together | `https://api.together.xyz/v1` | Open models |
| Perplexity | `https://api.perplexity.ai` | Search-grounded answers |
| Ollama / local | `http://127.0.0.1:11434/v1` | Your own server, no key |
| **Custom** | *you type it* | Any OpenAI-compatible endpoint + custom headers |

Model lists are fetched from the API where supported; manual model entry
always works. Full per-provider guides: [docs/PROVIDERS.md](docs/PROVIDERS.md).
Official APIs with your own keys only — no gateway, no reselling, no
bypassing provider blocks, no identity spoofing.

## Folder coding agent (Codex-style)

1. **Code tab → Grant folder** and pick a project folder.
2. Chat with the **Pocket Coder** agent; it gets the file list,
   `AGENTS.md` instructions and any `@file` you mention.
3. Every write shows a **unified diff** and waits for your approval
   (auto-approve toggle per workspace). Undo snapshots and an activity
   timeline cover every change.
4. Secret files (`.env`, keys) are excluded from agent context by default;
   path traversal outside the granted folder is blocked; binary/large
   files are guarded.

## In-app CLI (no Termux)

Terminal with ANSI colors, tabs, scrollback and extra keys; a real shell
session in the app sandbox; sandboxed built-ins (`ls tree cat grep find
mkdir touch cp mv rm wc head tail zip unzip validate`); embedded QuickJS
via `run_js`; and a `pkg` package manager with checksum-verified installs
from a documented JSON index. The agent runs commands through `cli_run`
with approval. Guide: [docs/CLI.md](docs/CLI.md).

## Connectors + GitHub app building

Connect GitHub with a personal access token, then: browse repos, push
multi-file commits with diff approval, issues/PRs, Actions runs/logs/
re-run/dispatch, artifacts and releases. Scaffold a Flutter/Kotlin/Expo/
web app with a ready workflow, watch the build live, let the agent read
the failing log and propose a fix, download the APK and install it — the
whole loop from the phone. Add custom **MCP servers** and **REST/OpenAPI**
connectors too. Guides: [docs/CONNECTORS.md](docs/CONNECTORS.md) ·
[docs/BUILDING.md](docs/BUILDING.md).

## Architecture

```mermaid
flowchart TD
    UI[Flutter UI: Chats / Code / Agents / Connectors / Settings] --> Store[AppStore: state, tool loop, approval, activity log]
    Store --> API[Provider adapters: OpenAI-compatible / Anthropic / Gemini]
    API --> Providers[(Your AI provider, direct HTTPS)]
    Store --> WS[Workspace FS: SAF folder or demo workspace]
    Store --> CLI[In-app CLI: shell built-ins, QuickJS, pkg]
    Store --> Conn[Connectors: GitHub / MCP / REST / presets]
    Conn --> GH[(GitHub API + Actions builds)]
    Store --> Secure[Secure storage: keys and tokens, Keystore]
    Store --> Local[Local JSON: chats, agents, usage, prompts]
```

Details: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Honest limits

- Android sandbox: no root, no full Linux. Native toolchains
  (Flutter/Android SDK) cannot run inside the app — app building uses
  GitHub Actions, documented in [docs/BUILDING.md](docs/BUILDING.md).
- Python runtime is roadmap (ships only when it builds reliably in CI);
  JavaScript (QuickJS) and shell built-ins work today.
- Built-in Git reads status/diff/log for loose objects; packed-object
  repos and local commit/clone go through the GitHub connector.
- Tool calling and vision vary by provider/model; PocketAgent surfaces
  provider errors plainly instead of hiding them.
- GitHub connect is token-based (device flow needs a registered OAuth
  client ID; see [docs/CONNECTORS.md](docs/CONNECTORS.md)).

## Docs

- [Research](docs/RESEARCH.md) · [Architecture](docs/ARCHITECTURE.md) ·
  [Providers](docs/PROVIDERS.md) · [User guide](docs/USER-GUIDE.md) ·
  [Connectors](docs/CONNECTORS.md) · [CLI](docs/CLI.md) ·
  [Building apps](docs/BUILDING.md) · [FAQ](docs/FAQ.md) ·
  [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) ·
  [Changelog](CHANGELOG.md)

## Roadmap

- Embedded Python runtime (CI-proven) and more `pkg` native packages
- GitHub device-flow connect with user-supplied OAuth client ID
- Packed-object Git reading and local commit
- Build notifications, richer terminal themes, tablet layout
- iOS build

## Contributing

Issues and PRs welcome — see [CONTRIBUTING.md](CONTRIBUTING.md). English
only in code, comments and docs, please.

## License

[MIT](LICENSE) © 2026 Rafi (rafixbo). PocketAgent's terminal and package
manager are original implementations; no GPL Termux source is included.
Third-party licenses are noted in [docs/CLI.md](docs/CLI.md).
