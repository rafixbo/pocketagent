# PocketAgent — Architecture

PocketAgent is an Android Flutter app that lets a user bring their own API keys
(BYOK) for third-party AI providers and chat with agents/personas built on top
of those providers. There is no PocketAgent backend, no PocketAgent account,
and no telemetry. The phone talks directly to the provider the user configured,
using the key the user supplied, over that provider's official API.

This document describes how the app is structured, how a message (including a
tool call) flows through it, how errors are handled, and how it is tested.

## Design principles

1. **BYOK only.** Every request is authenticated with a key the user entered
   themselves, for an account the user controls. PocketAgent never ships a
   shared key, never resells or proxies access, never spoofs another client's
   identity, and never scrapes a provider's consumer web product.
2. **No backend.** There is no server component to deploy, trust, or pay for.
   All state lives on the device.
3. **Provider-agnostic core.** Chat, agents, tools, history, and usage tracking
   are written against one internal interface. Provider differences are
   contained in adapters.
4. **Fail closed and say so.** A failed key, a malformed stream, or a rejected
   tool call surfaces as a clear error in the chat. The app never silently
   retries with a different key, a different provider, or a degraded mode the
   user did not choose.
5. **User approval for side effects.** Tools that leave the device (HTTP
   requests, web search) or change local data require explicit user approval
   unless the user has opted in per agent.

## Layers

```
+-------------------------------------------------------------+
| UI layer                                                    |
|  Screens, widgets, markdown/code rendering, themes, i18n    |
+-------------------------------------------------------------+
| State layer                                                 |
|  Controllers / view-models, app settings, session state     |
+-------------------------------------------------------------+
| Domain layer                                                |
|  Agents, chats, messages, prompt library, usage ledger,     |
|  tool definitions and the tool loop                         |
+-------------------------------------------------------------+
| Provider layer                                              |
|  ProviderAdapter interface + implementations:               |
|  OpenAI-compatible, Anthropic, Gemini                       |
|  Streaming SSE parser, model-list fetching, error mapping   |
+-------------------------------------------------------------+
| Storage layer                                               |
|  Secure storage (keys) · local JSON / shared preferences    |
|  (chats, settings, agents, notes, tasks, usage)             |
+-------------------------------------------------------------+
| Platform layer (Android)                                    |
|  Keystore-backed secure storage, speech input/output hooks, |
|  image picker, file export/import                           |
+-------------------------------------------------------------+
```

### UI layer

- Material 3 screens: chat list (with folders and search), chat view, agent
  editor, provider/profile manager, prompt library, usage dashboard, settings.
- Assistant output is rendered as Markdown with syntax-highlighted code blocks,
  tables, and copy buttons. Partial (still-streaming) Markdown is rendered
  incrementally and re-parsed as tokens arrive; incomplete code fences are
  shown as code until the fence closes.
- Theming: light/dark/system plus accent-color choices. All colors come from
  the theme; screens do not hard-code colors.
- Localization: English and Bangla UI strings behind a single toggle in
  Settings. UI text is never hard-coded in widgets; it is looked up from the
  string table for the active locale. (Model output is whatever language the
  model produces — the toggle affects only the app's own interface.)

### State layer

- One controller per feature area (chat session, provider profiles, agents,
  settings, usage). Controllers expose immutable state snapshots to the UI and
  are the only place that mutates domain objects.
- The active chat session owns: the selected agent, the resolved provider
  profile + model, the in-flight stream subscription, and the pending tool
  approvals. Cancelling a generation cancels the HTTP request and discards the
  partial assistant message only if the user confirms, otherwise the partial
  text is kept and marked as stopped.
- Settings changes (theme, locale, default agent) apply immediately and are
  persisted through the storage layer.

### Domain layer

Core types:

| Type | Purpose |
| --- | --- |
| `ProviderProfile` | A named key profile: provider preset or custom endpoint, base URL, extra headers, and a reference to the stored key (never the key itself in plain state). |
| `Agent` | A persona: name, avatar/initials, system prompt, bound provider profile, model name, temperature/top-p/max-tokens, enabled tools, approval policy. |
| `Chat` | A conversation: id, title, folder id, agent id, timestamps, pinned/archived flags. |
| `Message` | Role (`system`/`user`/`assistant`/`tool`), text, optional image attachments, tool calls/results, token usage, model + profile that produced it, timestamps. |
| `PromptTemplate` | A reusable prompt with `{{variable}}` placeholders, stored in the prompt library. |
| `UsageRecord` | Per-request token counts (prompt/completion/total) and estimated cost, tagged by provider profile and model. |
| `Note` / `Task` | Local data the notes/tasks tools read and write. |

Agents are independent of chats: many chats can use one agent, and each agent
carries its own provider + model binding, so a "fast cheap" agent and a
"strong reasoning" agent can coexist on different keys.

### Provider layer

All providers implement one adapter interface, conceptually:

```dart
abstract interface class ProviderAdapter {
  /// Verify the key + base URL with the cheapest possible request.
  Future<ConnectionResult> testConnection(ProviderProfile profile);

  /// List models if the provider exposes a models endpoint; otherwise
  /// return an empty list and let the UI fall back to manual entry.
  Future<List<ModelInfo>> listModels(ProviderProfile profile);

  /// Stream one assistant turn. Emits text deltas, tool-call deltas,
  /// a final usage record, or a typed ProviderError.
  Stream<ChatEvent> streamChat(ChatRequest request);
}
```

Three adapter families cover every supported provider:

1. **OpenAI-compatible adapter** — speaks the OpenAI Chat Completions wire
   format (`POST {baseUrl}/chat/completions`, `Authorization: Bearer <key>`,
   `GET {baseUrl}/models`). This single adapter serves OpenAI itself and every
   provider that exposes a compatible endpoint: OpenRouter, Groq, DeepSeek,
   Mistral, xAI, Together, Perplexity, a local Ollama/LM Studio-style server,
   and any custom OpenAI-compatible endpoint the user configures (custom base
   URL, custom headers, manual model name).
2. **Anthropic adapter** — speaks the Anthropic Messages API
   (`POST /v1/messages`, `x-api-key` header, `anthropic-version` header).
   System prompt is a top-level field, tool use arrives as `tool_use` content
   blocks, and usage is reported in the stream's message events. The adapter
   translates all of this into the internal message/event model.
3. **Gemini adapter** — speaks the Google Gemini `generateContent` /
   `streamGenerateContent` API (`x-goog-api-key` header or key query parameter
   per Google's current guidance). Roles are `user`/`model`, the system prompt
   is a `systemInstruction`, tools are `functionDeclarations`, and image parts
   are inline base64 data.

A **provider preset** is just data: display name, default base URL, auth header
style, which adapter family to use, whether model listing is supported, and
hint text for where to get a key. Adding a preset never requires new protocol
code. See [PROVIDERS.md](PROVIDERS.md) for the preset list and setup details.

#### Streaming SSE parser

Streaming responses arrive as Server-Sent Events. A shared parser:

- Splits the byte stream on blank lines into events, tolerating events split
  across network chunks and multi-line `data:` fields.
- Ignores comment/keep-alive lines (`: ping`) and unknown event types.
- Stops at the provider's terminator (`data: [DONE]` for OpenAI-compatible,
  `message_stop` for Anthropic, stream end for Gemini).
- Hands each JSON payload to the adapter, which maps it to internal
  `ChatEvent`s: `TextDelta`, `ToolCallDelta`, `UsageUpdate`, `Done`, or
  `ProviderError`.

The parser is pure and separately unit-tested with recorded fixtures, including
split-chunk and malformed-line cases. A malformed payload mid-stream ends the
turn with an error event; text already received is kept in the message and
marked incomplete rather than discarded.

#### Capability variance

Providers differ in tool calling, vision, and streaming support — and support
varies by model within a provider. The adapter layer therefore treats
capabilities as advisory:

- If a request includes tools or images and the provider rejects it, the error
  is shown verbatim (mapped to a readable message) and the user can disable
  tools / remove the image / switch model. The app does not silently drop
  tools or images and pretend the request was the same.
- Tool-call deltas are accumulated by index/id until complete, because
  providers stream function arguments as partial JSON fragments.
- Usage reporting is optional per provider; when absent, the usage ledger
  records the request with unknown tokens rather than inventing numbers.

### Tool loop

Built-in tools:

| Tool | Effect | Approval |
| --- | --- | --- |
| `calculator` | Evaluates an arithmetic expression locally. | No |
| `current_datetime` | Returns the device's date/time and timezone. | No |
| `notes_search` / `notes_create` | Reads/writes local notes. | Create: yes (configurable) |
| `tasks_list` / `tasks_create` / `tasks_complete` | Reads/writes local tasks. | Mutations: yes (configurable) |
| `http_request` | Sends an HTTP request to a URL the model proposes. | **Always** — method, URL, headers, and body are shown first. |
| `web_search` | Queries a search API the user configured with their own key. | Yes (configurable); tool is absent until configured. |

The loop:

1. The adapter streams an assistant turn. If it ends with tool calls instead
   of (or in addition to) text, the calls are collected.
2. For each call, the approval policy is checked. Calls needing approval pause
   the loop and show an approval card in the chat; the user can approve, edit
   arguments (for HTTP), or reject. A rejection is returned to the model as a
   tool result saying the user declined, so the model can adapt.
3. Approved calls execute locally (or, for HTTP/search, directly from the
   device to the target). Results are appended as `tool` messages.
4. The conversation is sent again for the next assistant turn. The loop
   repeats until the model replies with plain text, the user cancels, an
   error occurs, or a safety cap on loop iterations (default 8) is reached —
   at which point the chat shows that the cap was hit instead of looping
   forever or spending the user's quota silently.

Tool definitions are declared once in a provider-neutral schema and translated
by each adapter (OpenAI `tools`, Anthropic `tools` with `input_schema`, Gemini
`functionDeclarations`).

### Storage layer

Two stores, with a hard boundary between them:

- **Secure storage** (Android Keystore-backed, via the platform secure-storage
  mechanism) holds API keys and any secret custom-header values, keyed by
  profile id. Keys are read into memory only at request time, are never
  written to logs, and are never included in exports. See
  [SECURITY.md](../SECURITY.md).
- **Local JSON / shared preferences** holds everything else: provider profile
  metadata (name, preset, base URL, non-secret headers), agents, chats and
  messages, folders, prompt library, notes, tasks, usage records, and app
  settings (theme, locale). Data is versioned with a schema field so future
  migrations can upgrade in place.

Export produces a single JSON file containing chats, agents, prompt library,
and settings. **Keys are excluded by default and there is no export option
that includes them**; importing on another device requires re-entering keys,
after which profiles re-link by name. Import validates the schema version and
rejects files it cannot understand rather than partially applying them.

History search runs locally over stored message text; folders are simple
labels on chats. Nothing is indexed or sent anywhere else.

### Platform layer

- **Voice input**: speech-to-text hook fills the composer; recognition runs
  through the platform speech service and the transcript is shown for editing
  before sending — audio is never sent to the AI provider.
- **Voice output**: text-to-speech hook reads an assistant message aloud on
  demand, using the platform TTS engine.
- **Images**: the image picker attaches photos to a user message; they are
  downscaled/re-encoded on device and sent inline (base64) only to the
  provider/model the user selected, and only when the user sends the message.

## Data flow: one message with a tool call

```
User types "What is 15% of my rent, 18,500? Save it as a note."
        |
        v
UI -> ChatController.send(text)
        |
        v
Domain: append user Message to Chat; resolve Agent
        -> ProviderProfile + model; read key from secure storage
        |
        v
Adapter.streamChat(system prompt + history + tool schemas)
        |
        v
SSE parser -> TextDelta... -> UI renders streaming Markdown
           -> ToolCallDelta(calculator) -> accumulated
        |
        v
Turn ends with tool call -> approval check (calculator: auto)
        -> execute locally -> result "2775"
        -> append tool Message
        |
        v
Adapter.streamChat(history + tool result)   [loop iteration 2]
        |
        v
Model calls notes_create -> approval card shown -> user approves
        -> note written to local storage -> tool result appended
        |
        v
Adapter.streamChat(...)  [loop iteration 3]
        |
        v
Model replies with text + usage -> message finalized,
UsageRecord written, chat persisted, UI settles
```

Every step after the first request is visible in the chat: tool calls appear
as expandable cards showing the tool name, arguments, approval state, and
result, so the user can always see what the agent did on their behalf.

## Error handling

Errors are typed at the adapter boundary and rendered with a plain-language
summary plus the provider's own message:

| Category | Examples | Behaviour |
| --- | --- | --- |
| Authentication | 401/403, invalid key | Message names the profile; link to profile settings. No retry with another key. |
| Rate limit / quota | 429, insufficient balance | Shows provider message; suggests waiting or checking the provider dashboard. |
| Model errors | Unknown model, model lacks vision/tools | Shows provider message; suggests model picker / manual entry. |
| Network | Offline, DNS, timeout, TLS failure | Distinguishes "no connection" from provider errors; partial streamed text is kept and marked incomplete. |
| Stream errors | Malformed SSE/JSON mid-stream | Turn ends, received text kept, error card appended. |
| Tool errors | Bad arguments, HTTP failure, user rejection | Returned to the model as a tool result (so it can recover) and shown on the tool card. |
| Storage errors | Corrupt import file, schema mismatch | Import is rejected whole; existing data untouched. |

Connection test uses the cheapest authenticated request the provider supports
(model list where available, otherwise a minimal completion) and reports
success, auth failure, or unreachable endpoint distinctly — "key rejected" and
"server not reachable" are different problems with different fixes.

## Testing strategy

- **Unit tests** for the pure parts: SSE parser (fixtures incl. split chunks,
  keep-alives, malformed lines), adapter request/response mapping (recorded
  JSON fixtures per provider family), tool argument validation, calculator,
  export/import round-trip (asserting keys are absent), usage aggregation, and
  cost estimation.
- **Widget tests** for chat rendering (streaming Markdown, code blocks, tool
  cards, approval flow), provider profile form validation, and the
  English/Bangla locale toggle.
- **Fake adapter** implementing the provider interface with scripted event
  streams, so the full tool loop — including approval, rejection, iteration
  cap, and mid-stream error — is tested without network or real keys.
- **No live-provider tests in CI.** Real keys never enter the repo or CI.
  Provider compatibility is verified manually with the connection test and a
  smoke chat per preset before release, and recorded in the release notes.
- `flutter analyze` and `flutter test` must pass before any release build.

## Non-goals

- No PocketAgent-hosted models, gateway, or key pool.
- No account system, sync service, analytics, or crash reporting that phones
  home. (Export/import files are the transfer mechanism.)
- No automation that bypasses a provider's terms: no scraping consumer chat
  UIs, no spoofing official app clients, no rotating keys to evade limits.

## Folder agent, CLI, connectors (v1.0.0)

- **Workspace layer** (`lib/workspace.dart`): `WorkspaceFs` abstraction with
  `LocalWorkspaceFs` (demo workspace, tests) and `SafWorkspaceFs`
  (MethodChannel `pocketagent/saf` to Android Storage Access Framework with
  persisted URI permission). All paths pass `sandboxPath()` traversal checks;
  secret/binary/oversized files are guarded. Writes produce unified diffs,
  undo snapshots and activity-log entries.
- **In-app CLI** (`lib/tools.dart`): sandboxed shell built-ins, embedded
  QuickJS (`run_js`), terminal sessions over `/system/bin/sh` with ANSI
  parsing, and the `pkg` package manager (JSON index, SHA-256 verified,
  script/tarball installs into the app prefix). No Termux, no external apps.
- **Built-in Git reading** (`lib/git.dart`): HEAD/branch, index v2 parsing,
  blob SHA-1 status, diff against loose objects, log walk, commit-message
  generator. Packed objects and local commit/clone are documented limits;
  commit/push go through the GitHub connector.
- **Connectors** (`lib/connectors.dart`): GitHub client (repos, contents,
  Git Data multi-file commits, issues, PRs, Actions, artifacts, releases,
  secrets payload), MCP streamable-HTTP client (initialize, tools/list,
  tools/call), REST/OpenAPI operations, preset templates, workflow
  templates and the build fix-loop state machine. Per-connector approval
  modes gate every write; tokens stay in secure storage.
