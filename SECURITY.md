# Security Policy

PocketAgent is a BYOK (bring your own key) Android app: users supply their own
third-party API keys, and the app talks directly from the device to the
provider the user configured. This document describes the key-storage model,
what the app does and does not do with your data, the main threats to be aware
of, and how to report a vulnerability.

## Key storage model

- **On-device secure storage only.** API keys — and any custom-header values
  the user marks secret — are stored in Android secure storage backed by the
  Android Keystore. They are not stored in shared preferences, plain JSON,
  files in shared storage, or anywhere off the device.
- **Read only at request time.** A key is loaded into memory when a request to
  its provider is made, used to authenticate that request, and not kept in
  long-lived app state. Profile metadata kept in regular local storage
  (name, preset, base URL, non-secret headers) never includes the key.
- **Never displayed in full after saving.** The UI shows at most a masked hint
  so the user can tell profiles apart.
- **Never logged.** Keys and secret header values must not appear in logs,
  error messages, crash output, analytics (there is none), or diagnostics.
  Provider error text is shown to the user, but the app does not echo the
  credential it sent.
- **Deleted with the profile.** Deleting a provider profile deletes its stored
  key. Uninstalling the app removes its secure-storage entries with the app's
  data.

## Where keys and data are sent

- A key is sent **only to the provider endpoint the user configured for that
  profile** (preset base URL or the user's custom base URL), over HTTPS for
  hosted providers, as that provider's official API requires (for example an
  `Authorization: Bearer` header, `x-api-key`, or the Gemini key header).
- Chat content, system prompts, tool schemas/results, and attached images are
  sent only to the provider/model the user selected for that agent/message.
  What that provider does with the data is governed by the provider's own
  privacy policy and terms — review them before sending sensitive content.
- **No backend, no account, no telemetry.** PocketAgent operates no server.
  There is no analytics, advertising SDK, remote config, or crash reporting
  that transmits data. The app makes network requests only to:
  1. provider endpoints the user configured,
  2. a web-search API the user configured with their own key (if enabled),
  3. URLs in HTTP-request tool calls the user explicitly approved, and
  4. a local server the user configured (for example Ollama on their LAN).
- Voice input uses the platform speech service and fills the composer with
  text for review; audio is not sent to the AI provider. Voice output uses
  the platform text-to-speech engine. (Platform speech services have their
  own privacy behaviour, controlled by the device/OS settings.)

## Export and import

- Exports (chats, agents, prompt library, folders, notes/tasks, settings)
  **exclude API keys by default — and there is no option to include them.**
  Moving to a new device always requires re-entering keys, after which
  profiles re-link by name.
- Export files still contain chat history and system prompts. Treat them as
  private documents: store and transfer them accordingly.
- Import validates the file's schema before applying anything; a file the app
  cannot understand is rejected whole, leaving existing data untouched.

## Official APIs only

PocketAgent uses providers' official APIs with the user's own keys. It does
not ship shared keys, pool or resell access, scrape consumer chat products,
spoof official app clients, or rotate keys/identities to evade rate limits or
other restrictions. Users are responsible for complying with each provider's
terms of service for their own account and keys.

## Threat notes

Things PocketAgent's design does **not** protect against — plan accordingly:

- **A compromised or unlocked device.** Anyone with your unlocked phone (or
  malware with sufficient access, or a rooted device) may be able to use the
  app — and therefore your keys through the app — even if they cannot read the
  keys directly. Use a strong screen lock; consider provider-side spend limits
  and per-key restrictions where the provider offers them.
- **A malicious or mistaken custom endpoint.** If you point a profile at a
  base URL you do not trust, that server receives your key and your chats.
  Only enter endpoints from provider documentation you trust. The same applies
  to approving HTTP-request tool calls: check the method, URL, headers, and
  body shown on the approval card before approving.
- **Prompt injection via tool results.** Web pages, HTTP responses, and search
  results fed back to the model can contain text that tries to steer the
  agent. Approval cards and the tool-loop cap limit the blast radius, but
  review tool calls that follow untrusted content with extra care.
- **Provider-side exposure.** Once data reaches a provider, its retention and
  security are the provider's responsibility. Do not send secrets (passwords,
  other API keys, private documents) to a model unless you accept that
  provider holding them.
- **Local-network servers.** An Ollama-style server exposed on your LAN
  typically has no authentication. Expose it only on networks you trust,
  never port-forward it to the internet, and stop it when done. Cleartext
  HTTP to a local server is not encrypted; anyone on that network segment
  could observe traffic.
- **Backups and exports.** Device backups and export files may contain chat
  history (never keys). Protect them like the chats themselves.
- **Key leakage outside the app.** If you paste a key into a chat, issue
  tracker, screenshot, or another app, treat it as compromised: revoke/rotate
  it in the provider dashboard immediately, then update the profile.

## Good practice for users

- Create a **separate API key for PocketAgent** per provider, so you can
  revoke it without affecting other tools.
- Set **spend/usage limits** in provider dashboards where available.
- Prefer providers/models whose data policies you accept for the content you
  send.
- Keep Android and PocketAgent updated.

## Reporting a vulnerability

Please report security issues **privately** rather than opening a public
issue:

- Use the repository's private vulnerability reporting feature if enabled
  (GitHub: Security tab → Report a vulnerability), or
- contact the maintainer through the channel listed on the repository profile.

Include: affected version, Android version, steps to reproduce, and impact.
**Do not include real API keys** in a report; use a throwaway key or redact.
We will acknowledge reports, investigate, and credit reporters in the release
notes unless they prefer anonymity. Please allow reasonable time for a fix
before public disclosure.

## Supported versions

Security fixes are applied to the latest release. Users should update to the
newest version; older versions may not receive patches.
