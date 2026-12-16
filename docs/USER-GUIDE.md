# PocketAgent — User Guide

PocketAgent is an Android app for chatting with AI agents using **your own API
keys** (BYOK). You connect providers such as OpenAI, Anthropic, Google Gemini,
OpenRouter, Groq, DeepSeek, Mistral, xAI, Together, Perplexity, a local Ollama
server, or any custom OpenAI-compatible endpoint — then build agents/personas
on top of them. There is no PocketAgent account and no PocketAgent server:
your phone talks directly to the provider you chose.

New here? Follow **Quick start**, then explore the sections you need. Provider
sign-up details live in [PROVIDERS.md](PROVIDERS.md); privacy and key storage
are explained in [SECURITY.md](../SECURITY.md); common questions are in
[FAQ.md](FAQ.md).

## Quick start

1. **Get an API key** from a provider (see [PROVIDERS.md](PROVIDERS.md) for
   where). Note that API access is usually billed separately from a consumer
   chat subscription.
2. **Add a provider profile**: Settings → Provider profiles → Add profile →
   pick the preset → paste the key → **Test connection**.
3. **Pick a model**: fetch the model list where supported, or type the model
   name exactly as the provider documents it.
4. **Create or edit an agent**: Agents → New agent → write a system prompt →
   choose the provider profile and model → save.
5. **Chat**: start a new chat with that agent and send a message. Replies
   stream in token by token; tap **Stop** to cancel a generation.

## Provider profiles and keys

- A **profile** is one key for one provider/endpoint, with a name you choose.
  Keep several profiles for the same provider (personal/work, free/paid) and
  bind different agents to different profiles.
- Presets cover OpenAI, Anthropic, Google Gemini, OpenRouter, Groq, DeepSeek,
  Mistral, xAI, Together, Perplexity, and Ollama/local. **Custom
  OpenAI-compatible** lets you set any base URL, extra headers, and model name.
- **Test connection** verifies the key and endpoint with the cheapest request
  the provider supports, and tells you distinctly whether the key was
  rejected or the server was unreachable.
- Keys are stored in Android secure storage (Keystore-backed) on your device
  only. They are never shown again in full after saving, never logged, and
  never included in exports.
- Deleting a profile deletes its stored key. Agents bound to it keep their
  settings but cannot send until you bind them to another profile.

## Agents and personas

An agent is a reusable persona:

- **Name and avatar/initials** for the chat list.
- **System prompt** — the standing instructions (role, tone, rules, output
  format). This is sent with every request in chats using the agent.
- **Provider profile + model** — each agent has its own binding, so a fast
  cheap agent and a strong reasoning agent can run on different keys.
- **Generation settings** — temperature, top-p, and max output tokens where
  the provider supports them. If a model rejects a parameter, the provider's
  error is shown; adjust and retry.
- **Tools** — which built-in tools the agent may use, and which need your
  approval each time (see Tools below).
- **Default agent** — the agent preselected for new chats (Settings).

Editing an agent affects future messages in existing chats; past messages keep
a record of the model/profile that produced them.

## Chatting

- **Streaming**: replies appear as they are generated. Markdown, tables, and
  syntax-highlighted code blocks render live, with copy buttons on code.
- **Stop / regenerate**: stop a generation in progress (partial text is kept
  and marked stopped), or regenerate the last assistant reply.
- **Edit and resend**: edit an earlier user message to branch the conversation
  from that point.
- **Images**: attach a photo to a message for vision-capable models. The image
  is sent only to the provider/model you selected, when you send. Text-only
  models will reject it with a provider error.
- **Voice input**: tap the microphone, speak, review the transcript in the
  composer, then send. **Voice output**: long-press (or use the speaker
  action on) an assistant message to hear it read aloud.
- **Context**: the full chat history plus the agent's system prompt is sent
  with each request, so long chats cost more tokens. Start a new chat (or
  trim history) when a conversation gets long or changes topic.

## Tools

Agents can call built-in tools when the model supports tool calling:

| Tool | What it does |
| --- | --- |
| Calculator | Evaluates arithmetic locally. |
| Date/time | Gives the model the current device date, time, and timezone. |
| Notes | Searches and creates local notes stored in the app. |
| Tasks | Lists, creates, and completes local tasks. |
| HTTP request | Sends a request to a URL the model proposes — **always** shows method, URL, headers, and body for your approval first. |
| Web search | Searches via a search API **you** configure with your own key (Settings → Web search). Absent until configured. |

- Tool calls appear in the chat as cards showing the tool, its arguments,
  whether you approved it, and the result. Nothing happens invisibly.
- Approval policy is per agent: read-only local tools can run automatically;
  mutations and anything leaving the device ask first by default. Rejecting a
  call tells the model you declined, so it can suggest an alternative.
- The tool loop is capped (default 8 rounds per message) so an agent cannot
  loop forever spending your quota; hitting the cap is shown in the chat.
- If a model does not support tool calling, disable tools for that agent or
  switch models — see the capability notes in [PROVIDERS.md](PROVIDERS.md).

## History, search, and folders

- All chats are stored **on your device only**. There is no cloud sync.
- **Search** finds chats by message text, title, or agent.
- **Folders** organise chats (for example Study, Work, Ideas). Move a chat
  from its menu; folders are labels, not copies.
- **Pin** important chats to the top; **archive** chats you want out of the
  main list without deleting them; **delete** removes a chat permanently from
  the device.
- Rename a chat at any time; auto-titles come from the first exchange.

## Prompt library

- Save reusable prompts with `{{variable}}` placeholders (for example
  "Explain {{topic}} like I am a beginner, with one example").
- Insert a prompt into the composer or start a chat from it; PocketAgent asks
  for each variable's value first.
- Prompts are included in export/import, so your library moves with you.

## Usage and cost tracking

- The **Usage** screen shows requests, prompt/completion/total tokens, and
  estimated cost per provider profile and model, over time.
- Token counts come from provider responses when reported; when a provider
  does not report usage, the request is recorded with unknown tokens rather
  than a guessed number.
- Cost is an **estimate**: edit per-model input/output prices in the profile
  settings to match your provider's current pricing. Your provider dashboard
  is always the billing source of truth.
- Local (Ollama) profiles can keep prices at zero.

## Export and import

- **Export** (Settings → Data) writes one JSON file with your chats, agents,
  prompt library, folders, notes/tasks, and settings.
- **API keys are never exported.** There is no option to include them. After
  importing on a new device, re-enter each key; profiles re-link by name.
- **Import** validates the file first and rejects anything it cannot
  understand, leaving existing data untouched. Importing merges or replaces
  according to the option you choose in the import dialog — read it before
  confirming, and keep a backup export before replacing.
- Treat export files as private: they contain your chat history even though
  they contain no keys.

## Themes and language

- **Theme**: light, dark, or follow system, with accent-color choices
  (Settings → Appearance).
- **Language**: toggle the app interface between **English** and **Bangla**
  (Settings → Language). This changes PocketAgent's own UI text only; model
  replies follow whatever language you and the agent use in the chat.

## Tips

- Use a cheap/fast model agent for everyday questions and reserve a strong
  model agent for hard problems; usage tracking shows the difference.
- Keep system prompts short and specific. Long prompts are re-sent (and
  re-billed) with every message.
- If replies get worse in a very long chat, start a fresh chat with the same
  agent — context limits and attention both degrade.
- Test a new profile/model with a one-line message before a long task.
- Rotate a key in the provider dashboard if you ever pasted it somewhere
  unsafe, then update the profile in PocketAgent.

## Getting help

- Provider setup and troubleshooting: [PROVIDERS.md](PROVIDERS.md)
- Key storage and privacy model: [SECURITY.md](../SECURITY.md)
- Common questions: [FAQ.md](FAQ.md)
- Architecture for developers: [ARCHITECTURE.md](ARCHITECTURE.md)

## Coding in a folder

Code tab → Grant folder → pick a project. Chat with Pocket Coder; mention
files with `@path`. Writes show a diff and ask first (auto-approve is a
per-workspace toggle). The editor, file tree, grep search, Git status and
HTML/markdown preview are built in.

## Terminal and pkg

Code tab → Terminal: tabs, extra keys, ANSI colors, shell built-ins,
`pkg list/search/install/remove/update`, and `run_js` for the agent.
Everything runs inside the app — no Termux. See CLI.md.

## Connectors and building apps

Connectors tab: add GitHub (token), MCP servers, REST/OpenAPI or presets,
each with its own approval mode. The GitHub Build dashboard scaffolds
Flutter/Kotlin/Expo/web apps, dispatches GitHub Actions, shows runs/logs,
downloads APK artifacts and offers install. See CONNECTORS.md and
BUILDING.md.
