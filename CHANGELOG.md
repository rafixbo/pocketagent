# Changelog

All notable changes to PocketAgent are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-16

First public release. PocketAgent is an Android Flutter app for chatting with
AI agents using your own API keys (BYOK). There is no PocketAgent backend, no
account, and no telemetry: requests go from the device directly to the
provider the user configured, over that provider's official API.

### Added

- **Provider profiles (BYOK)**
  - Presets for OpenAI, Anthropic, Google Gemini, OpenRouter, Groq, DeepSeek,
    Mistral, xAI, Together, Perplexity, and Ollama/local server.
  - Custom OpenAI-compatible endpoint: user-defined base URL, extra headers
    (with secret values kept in secure storage), and manual model name.
  - Multiple named key profiles per provider; keys stored in Android secure
    storage (Keystore-backed), never logged, never exported.
  - Connection test that distinguishes a rejected key from an unreachable
    endpoint.
  - Model list fetching where the provider supports it, with manual model
    entry always available.
- **Agents and personas**
  - Per-agent system prompt, provider profile + model binding, generation
    settings (temperature, top-p, max tokens where supported), enabled tools,
    and approval policy.
  - Default-agent selection for new chats.
- **Chat**
  - Streaming replies with incremental Markdown and syntax-highlighted code
    rendering, stop/regenerate, edit-and-resend.
  - Image attachment for vision-capable providers/models.
  - Voice input (platform speech recognition into the composer) and voice
    output (platform text-to-speech) hooks.
  - History with local full-text search, folders, pinning, and archiving.
- **Tool calling**
  - Built-in tools: calculator, current date/time, local notes, local tasks,
    HTTP request (always requires user approval with method/URL/headers/body
    shown), and optional web search via a search API the user configures with
    their own key.
  - Tool calls shown as cards with arguments, approval state, and results;
    per-agent approval policy; loop iteration cap per message.
  - Provider-neutral tool schemas translated for OpenAI-compatible,
    Anthropic, and Gemini adapters.
- **Prompt library** with `{{variable}}` placeholders.
- **Token and cost usage tracking** per provider profile and model, with
  user-editable per-model prices; estimates only — provider dashboards remain
  the billing source of truth.
- **Export/import** of chats, agents, prompt library, folders, notes/tasks,
  and settings as JSON. API keys are excluded by design, with no option to
  include them.
- **Appearance and language**
  - Light/dark/system themes with accent-color choices.
  - English/Bangla UI language toggle.
- **Documentation**
  - Architecture overview (`docs/ARCHITECTURE.md`), per-provider setup guide
    (`docs/PROVIDERS.md`), user guide (`docs/USER-GUIDE.md`), FAQ
    (`docs/FAQ.md`), contributing guide (`CONTRIBUTING.md`), and security
    policy (`SECURITY.md`).

### Security

- Official provider APIs with the user's own keys only; no gateway, key pool,
  reselling, client spoofing, scraping, or limit evasion.
- No backend, account system, analytics, or telemetry.
- Fail-closed error handling: provider errors are surfaced in chat; the app
  never silently retries with a different key/provider or drops tools/images
  from a request.
