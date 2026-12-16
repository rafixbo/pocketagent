# PocketAgent — FAQ

## Basics

### What is PocketAgent?

An Android app for chatting with AI agents using your own API keys (BYOK —
bring your own key). You connect providers such as OpenAI, Anthropic, Google
Gemini, OpenRouter, Groq, DeepSeek, Mistral, xAI, Together, Perplexity, a
local Ollama server, or any custom OpenAI-compatible endpoint, then create
agents/personas with their own system prompts, provider, and model.

### Do I need a PocketAgent account?

No. There is no PocketAgent account, backend, or telemetry. The app runs
entirely on your phone and talks directly to the providers you configure.

### Is PocketAgent free? What do I pay for?

The app itself does not charge you. You pay your providers directly for API
usage under their pricing, using your own keys. Local models via Ollama cost
nothing beyond your own hardware and electricity. Watch the Usage screen for
estimates, and your provider dashboard for actual billing.

### Does my ChatGPT / Claude / Gemini subscription include API access?

Generally no. Consumer chat subscriptions and API access are separate products
with separate billing at OpenAI, Anthropic, and Google. You need an API key
from the provider's developer console/platform, usually with credits or a
payment method attached. See [PROVIDERS.md](PROVIDERS.md).

### Which providers are supported?

Presets: OpenAI, Anthropic, Google Gemini, OpenRouter, Groq, DeepSeek,
Mistral, xAI, Together, Perplexity, and Ollama/local server. Plus a custom
OpenAI-compatible endpoint with your own base URL, headers, and model name —
which covers most other hosted or self-hosted services that implement the
OpenAI Chat Completions format.

## Keys and privacy

### Where are my API keys stored?

In Android secure storage backed by the Android Keystore, on your device only.
Keys are read into memory only when a request is made, are never logged, and
are never included in exports. Details: [SECURITY.md](../SECURITY.md).

### Who sees my chats?

The provider you send them to, under that provider's privacy policy — the same
as using their API from any client. PocketAgent has no server, so PocketAgent
(the project) receives nothing. Tool calls that leave the device (HTTP
requests, web search) go only where you approved.

### Can I use several keys for the same provider?

Yes. Create multiple named profiles (for example personal and work) and bind
different agents to different profiles. Usage is tracked per profile.

### What happens if I lose my phone?

Your keys and chats are on the device. Revoke/rotate your keys in each
provider's dashboard, then set up profiles again on the new phone. If you kept
an export file, import restores chats/agents/prompts/settings (keys are never
in exports, so you re-enter them).

### Does PocketAgent bypass provider limits or use unofficial access?

No. PocketAgent uses official APIs with your own keys only. It does not scrape
consumer chat products, spoof official app clients, pool or resell keys, or
rotate keys to evade rate limits. Stay within each provider's terms of
service.

## Models and capabilities

### Why is a model name rejected?

Providers rename and retire models often. Fetch the model list in the profile
(where supported) or copy the exact model id from the provider's current
documentation. Model names in [PROVIDERS.md](PROVIDERS.md) are examples that
change over time.

### Why don't tools work with my model?

Tool calling support varies by provider and by model; smaller models often
lack it or emit malformed arguments. Choose a tool-capable model, or disable
tools for that agent. The same applies to vision: image attachments need a
vision-capable model, and PocketAgent shows the provider's error rather than
silently dropping the image.

### Why did streaming fail but a short test worked?

Some models restrict streaming or certain parameters (for example temperature
on reasoning models). The provider's error is shown in the chat; adjust the
agent's settings or switch model.

### Can I run models locally for free?

Yes — run Ollama (or a similar local server) on your computer and point a
profile at it over your Wi-Fi. Setup and security notes are in
[PROVIDERS.md](PROVIDERS.md#ollama--local-server). Speed and quality depend on
your hardware and the model you pull.

### What is the web-search tool? Is search built in?

PocketAgent has no built-in search service. The optional web-search tool
queries a search API that you configure with your own key (Settings → Web
search). Until you configure one, the tool does not exist for agents. Note
that Perplexity Sonar models search as part of their own answering — that is
Perplexity's feature, billed by Perplexity.

## Chats, agents, and data

### What is an agent, exactly?

A reusable persona: system prompt + provider profile + model + generation
settings + enabled tools and approval policy. Many chats can share one agent,
and each agent can use a different provider/model.

### Where is my chat history stored? Is there sync?

On your device only, in local storage. There is no cloud sync. Use
export/import to move data between devices. Search and folders work locally
over that stored history.

### What does export include?

Chats, agents, prompt library, folders, notes/tasks, and settings in one JSON
file. **Never API keys** — there is no option to include them. Treat the file
as private anyway: it contains your chat history.

### Why do long chats cost more?

The system prompt and full history are sent with every request, and providers
bill per token. Start a new chat when the topic changes, keep system prompts
lean, and check the Usage screen per profile/model.

### Can the agent act without asking me?

Only within the approval policy you set per agent. Read-only local tools
(calculator, date/time, searching notes) can run automatically. Anything that
leaves the device — HTTP requests always, web search by default — and local
mutations ask first by default. Every tool call is shown as a card in the chat
with its arguments and result, and the loop is capped per message.

## Interface

### Can I use the app in Bangla?

Yes. Settings → Language toggles the interface between English and Bangla.
Model replies are unaffected — chat in whichever language you like.

### Are there themes?

Yes: light, dark, or follow-system, with accent-color choices in
Settings → Appearance.

### Does voice input send audio to the AI provider?

No. Speech recognition runs through the platform speech service and fills the
composer with text you can edit before sending. Voice output uses the
platform text-to-speech engine on device.

## Troubleshooting

### Connection test fails. What do I check?

- **Key rejected (401/403):** re-copy the key from the provider dashboard;
  check for stray spaces; confirm API billing/credits are set up (a chat
  subscription is not API access).
- **Unreachable:** check the base URL, your network, and — for local servers —
  LAN binding, firewall, and that the phone is on the same Wi-Fi.
- Full table: [PROVIDERS.md](PROVIDERS.md#troubleshooting).

### I get rate-limit or quota errors.

You have hit your provider tier's limits or run out of credits/balance. Wait,
shorten the chat, switch to another profile/model, or add credits in the
provider dashboard. PocketAgent does not retry with a different key behind
your back.

### The app says a tool loop cap was reached.

The agent made the maximum number of tool rounds for one message (default 8).
This protects your quota from runaway loops. Send a follow-up message to
continue, or simplify the task.

### I found a bug or want a feature.

Open an issue on the project repository with your Android version, the
provider/model involved, and the exact error text — but never paste an API key
into an issue. Security issues: see [SECURITY.md](../SECURITY.md).

## Do I need Termux or a PC?

No. The terminal, shell built-ins, JavaScript runtime, package manager,
Git reading, previews and connectors all run inside PocketAgent. App
building uses GitHub Actions from the phone; full native toolchains
cannot run inside the app itself.

## Can it really use any AI API?

Yes: presets for the major providers plus a custom OpenAI-compatible
endpoint with your base URL, headers and model name. Anthropic and Gemini
have native adapters. Official APIs with your own keys only.

## Is Python included?

Not yet. JavaScript (QuickJS) ships today; Python ships only when an
embedded runtime builds reliably in CI. It will never fall back to Termux.
