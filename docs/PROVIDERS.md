# PocketAgent — Provider Setup Guide

PocketAgent works with **your own API keys** for third-party AI providers.
You create an account with a provider, generate a key in that provider's
dashboard, and paste it into PocketAgent. Requests go from your phone directly
to that provider. PocketAgent has no backend and never sees your key or your
chats (see [SECURITY.md](../SECURITY.md)).

> **Model names in this guide are examples only.** Providers rename, retire,
> and add models frequently. Always confirm the current model name in the
> provider's dashboard or documentation, or use PocketAgent's model-list
> fetching where the provider supports it. If a model name is rejected, the
> error message from the provider is shown in the chat.

## How adding a provider works

1. Open **Settings → Provider profiles → Add profile**.
2. Pick a preset (or **Custom OpenAI-compatible**).
3. Paste your API key. Optionally rename the profile (for example
   "OpenAI — personal" vs "OpenAI — work"); you can keep several key profiles
   for the same provider.
4. Tap **Test connection**. PocketAgent makes the cheapest authenticated
   request the provider supports and reports success, a rejected key, or an
   unreachable endpoint.
5. Pick a model: fetched from the provider where supported, or typed manually.
6. Bind the profile + model to an agent (**Agents → edit agent → Provider /
   Model**). Each agent can use a different profile and model.

## Capability notes that apply everywhere

- **Streaming**: all presets below support streamed responses in PocketAgent,
  but individual models occasionally do not. If streaming fails for a model,
  the provider's error is shown; switching model usually resolves it.
- **Tool calling**: support varies by provider *and by model*. Smaller/faster
  models often lack tool calling or produce malformed tool arguments. If an
  agent has tools enabled and the model cannot use them, disable tools for
  that agent or choose a tool-capable model.
- **Vision**: only some models accept image input. Attaching an image to a
  text-only model returns a provider error; PocketAgent does not silently
  drop the image.
- **Usage/cost**: token counts come from the provider's response when it
  reports them. Cost figures in PocketAgent are estimates based on prices you
  can edit per profile — your provider's dashboard is the source of truth for
  billing.

---

## OpenAI

- **Get a key**: sign in at `platform.openai.com`, open **API keys**, create a
  secret key. API access is billed separately from a ChatGPT subscription;
  add a payment method / credits under **Billing** or requests will fail with
  a quota error.
- **Base URL**: `https://api.openai.com/v1` (preset default).
- **Example models** (examples, change over time): `gpt-4o`, `gpt-4o-mini`,
  `o4-mini`.
- **Notes**: model list fetching supported. Tool calling and vision are
  supported on the GPT-4o-class models; reasoning models may restrict some
  parameters (for example temperature) — PocketAgent surfaces the provider's
  error if a parameter is rejected.

## Anthropic

- **Get a key**: sign in at `console.anthropic.com`, open **API keys**, create
  a key. Add credits under **Billing**; a Claude subscription does not include
  API usage.
- **Base URL**: `https://api.anthropic.com` (preset default; PocketAgent uses
  the Messages API, not the OpenAI-compatible endpoint).
- **Example models** (examples, change over time): `claude-sonnet-4-5`,
  `claude-haiku-4-5`, `claude-opus-4-5`.
- **Notes**: tool calling and vision are supported on current Claude models.
  Model list fetching is supported where the API exposes it; otherwise enter
  the model name manually exactly as shown in the console. Long system prompts
  and tool schemas count toward input tokens.

## Google Gemini

- **Get a key**: open Google AI Studio (`aistudio.google.com`), choose
  **Get API key**, and create a key in a Google Cloud project. Free-tier
  quotas apply until billing is enabled on the project.
- **Base URL**: `https://generativelanguage.googleapis.com` (preset default;
  PocketAgent uses the Gemini `generateContent` API).
- **Example models** (examples, change over time): `gemini-2.5-flash`,
  `gemini-2.5-pro`.
- **Notes**: tool calling (function declarations) and vision are supported on
  current Gemini models. Model list fetching is supported. Very large context
  windows are available on some models, but every token still counts against
  quota/billing.

## OpenRouter

- **Get a key**: sign in at `openrouter.ai`, open **Keys**, create a key, and
  add credits. OpenRouter routes to many upstream models under one key.
- **Base URL**: `https://openrouter.ai/api/v1` (preset default,
  OpenAI-compatible).
- **Example models** (examples, change over time): `openai/gpt-4o-mini`,
  `anthropic/claude-sonnet-4.5`, `google/gemini-2.5-flash` — note the
  `vendor/model` naming format.
- **Notes**: model list fetching supported. Tool calling, vision, and streaming
  depend on the underlying model and the upstream provider OpenRouter routes
  to; the same model name can behave differently across upstreams. Check the
  model's page on OpenRouter for supported parameters before enabling tools.

## Groq

- **Get a key**: sign in at `console.groq.com`, open **API Keys**, create a
  key. A free tier with rate limits is available; paid tiers raise limits.
- **Base URL**: `https://api.groq.com/openai/v1` (preset default,
  OpenAI-compatible).
- **Example models** (examples, change over time):
  `llama-3.3-70b-versatile`, `llama-3.1-8b-instant`.
- **Notes**: model list fetching supported. Known for very fast streaming.
  Tool calling is supported on selected models only — check Groq's model docs.
  Vision is limited to specific models; most text models reject images.

## DeepSeek

- **Get a key**: sign in at `platform.deepseek.com`, open **API keys**, create
  a key, and top up balance.
- **Base URL**: `https://api.deepseek.com` (preset default,
  OpenAI-compatible; PocketAgent appends the chat-completions path).
- **Example models** (examples, change over time): `deepseek-chat`,
  `deepseek-reasoner`.
- **Notes**: model list fetching supported. Tool calling support differs
  between the chat and reasoner models — the reasoner model has historically
  restricted tool use and some sampling parameters. Vision is generally not
  available through this API; image attachments will be rejected.

## Mistral

- **Get a key**: sign in at `console.mistral.ai`, open **API keys**, create a
  key. A free experimentation tier may be available; production use needs a
  paid plan.
- **Base URL**: `https://api.mistral.ai/v1` (preset default,
  OpenAI-compatible).
- **Example models** (examples, change over time): `mistral-large-latest`,
  `mistral-small-latest`, `codestral-latest`.
- **Notes**: model list fetching supported. Tool calling is supported on
  current Mistral Large/Small-class models. Vision is available only on
  specific multimodal models. The `-latest` aliases move over time; pin a
  dated model name if you need stable behaviour.

## xAI

- **Get a key**: sign in at `console.x.ai`, create an API key, and add
  credits/billing.
- **Base URL**: `https://api.x.ai/v1` (preset default, OpenAI-compatible).
- **Example models** (examples, change over time): `grok-4`, `grok-3-mini`.
- **Notes**: model list fetching supported. Tool calling and vision support
  vary by Grok model generation — check xAI's model documentation. Some
  models offer built-in search features through xAI's own API options; that is
  separate from PocketAgent's optional web-search tool, which uses a search
  API you configure yourself.

## Together

- **Get a key**: sign in at `api.together.ai`, open **API Keys** in settings,
  create a key, and add billing/credits.
- **Base URL**: `https://api.together.xyz/v1` (preset default,
  OpenAI-compatible).
- **Example models** (examples, change over time):
  `meta-llama/Llama-3.3-70B-Instruct-Turbo`,
  `deepseek-ai/DeepSeek-V3` — note the `org/model` naming format.
- **Notes**: model list fetching supported, but the catalogue is large; manual
  entry of the exact model id from Together's model page is often easier.
  Tool calling and vision depend entirely on the chosen open model — many
  catalogue models are text-only and have no tool support.

## Perplexity

- **Get a key**: sign in at `perplexity.ai`, open **Settings → API**, generate
  a key, and add credits. API usage is billed separately from a Perplexity Pro
  subscription.
- **Base URL**: `https://api.perplexity.ai` (preset default,
  OpenAI-compatible chat completions).
- **Example models** (examples, change over time): `sonar`, `sonar-pro`,
  `sonar-reasoning-pro`.
- **Notes**: Sonar models search the web as part of answering and return
  citations; that is Perplexity's own feature, billed by Perplexity. Tool
  calling and vision support are limited compared with general chat models —
  keep agent tools disabled for Sonar agents unless Perplexity's docs say the
  chosen model supports them. Model list fetching may not be available; enter
  the model name manually.

## Ollama / local server

Run models on your own computer (or another machine on your network) and point
PocketAgent at it. No cloud key is involved.

- **Setup**: install Ollama from `ollama.com`, pull a model
  (for example `ollama pull llama3.1`), and make the server reachable from
  your phone. By default Ollama listens on `127.0.0.1:11434` on the computer
  itself; to reach it from a phone on the same Wi-Fi you must bind it to your
  LAN address (for example set `OLLAMA_HOST=0.0.0.0:11434`) and allow the port
  through the computer's firewall.
- **Base URL**: `http://<your-computer-LAN-IP>:11434/v1`
  (OpenAI-compatible endpoint). PocketAgent's preset starts from
  `http://127.0.0.1:11434/v1`; replace the host with your computer's LAN IP.
  LM Studio and similar local servers work the same way with their own port.
- **API key**: local servers usually ignore the key; enter any placeholder
  (for example `ollama`) if the form requires one.
- **Example models** (examples, change over time): `llama3.1`, `qwen2.5`,
  `mistral` — the name must match a model you have pulled.
- **Notes**:
  - Model list fetching works against Ollama's OpenAI-compatible `/models`
    endpoint when the server is reachable.
  - Tool calling and vision depend on the local model (for example a vision
    model such as a LLaVA-class model for images; tool-capable instruct
    models for tools).
  - Streaming works, but speed depends on your hardware.
  - **Security**: a LAN-exposed local server typically has no authentication.
    Only expose it on a network you trust, never port-forward it to the
    internet, and stop the server when you are done. Android may block
    cleartext HTTP to some hosts; if the connection test fails while the
    server is up, check the base URL scheme/host and your firewall first.
  - Usage/cost tracking records tokens when reported; cost is effectively
    zero, so leave prices at 0 for local profiles.

## Custom OpenAI-compatible endpoint

For any other service that implements the OpenAI Chat Completions format —
another hosted provider, a self-hosted gateway **you** operate for your own
keys, or a corporate endpoint your organisation gave you:

1. Choose **Custom OpenAI-compatible** when adding a profile.
2. Enter the **base URL** exactly as the provider documents it (usually ending
   in `/v1`). PocketAgent appends `/chat/completions` and `/models`.
3. Enter your API key. It is sent as `Authorization: Bearer <key>` unless you
   override the auth header.
4. Add any **custom headers** the endpoint requires (for example an
   organisation or project header). Header values you mark secret are stored
   in secure storage with the key.
5. Enter the **model name** manually, or fetch the model list if the endpoint
   supports `GET /models`.
6. Run **Test connection** before binding the profile to an agent.

Notes:

- If the endpoint is not actually OpenAI-compatible (different paths, request
  shape, or streaming format), PocketAgent cannot adapt to it — use one of the
  built-in presets or ask the provider for their OpenAI-compatible base URL.
- Tool calling, vision, and streaming depend on the endpoint and model.
  PocketAgent sends standard fields and shows the endpoint's error if a field
  is rejected.
- Only use endpoints and keys you are authorised to use, under that provider's
  terms. PocketAgent does not bypass provider restrictions, spoof official
  clients, or scrape consumer chat products.

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| "401 / invalid API key" | Wrong, revoked, or whitespace-padded key; key from a different product (for example a chat subscription instead of API). | Re-copy the key from the provider dashboard; confirm API billing is set up. |
| "429 / rate limit" or "insufficient quota" | Free-tier limit hit, or no credits/balance. | Wait, reduce request size, or add credits in the provider dashboard. |
| "Model not found" | Model renamed/retired, or name typed differently (case, vendor prefix). | Fetch the model list or copy the exact id from the provider's docs. |
| Tools ignored or malformed | Model does not support tool calling. | Choose a tool-capable model or disable tools for the agent. |
| Image rejected | Text-only model. | Switch to a vision-capable model. |
| Local server unreachable | Server bound to localhost only, firewall, wrong LAN IP, phone on a different network. | Bind to LAN, allow the port, re-check the IP; test from the phone's browser on the same Wi-Fi. |
| Connection test passes but chat fails | Model-specific restriction (parameters, tools, vision, context length). | Read the provider error shown in chat; adjust model/agent settings. |
