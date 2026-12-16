# Connectors

PocketAgent connectors work like Muse's: add a connector in-app, see its
status and scopes, enable/disable it for agent tools, and choose an approval
mode per connector (**Always ask**, **Auto-approve reads**, **Auto-approve
all**). Every connector write goes through approval (unless you chose
auto-all) and lands in the activity log. Secrets live in secure storage on
the phone and are sent only to that connector's own host.

## GitHub (built-in, first-class)

Connect with a personal access token:

1. GitHub → Settings → Developer settings → Personal access tokens.
2. Fine-grained token scoped to the repositories you want, with
   **Contents: read/write**, **Issues: read/write**, **Pull requests:
   read/write**, **Actions: read/write**, **Workflows: read/write**,
   **Administration** only if you want repo creation.
   A classic token needs `repo` + `workflow`.
3. Paste it in PocketAgent → Connectors → Add connector → GitHub.

The token is stored in Android Keystore-backed secure storage and sent only
to `api.github.com`. PocketAgent never asks for your GitHub password.

**Device flow / OAuth:** GitHub device flow needs a registered OAuth app
client ID. PocketAgent is a local app with no backend secret, so token
connect is the supported path today; device flow with a user-supplied
client ID is on the roadmap. This is documented honestly rather than faked.

### Coding through GitHub

Agent tools (source label "GitHub connector"): `github_list_repos`,
`github_search_code`, `github_read_file`, `github_create_repo`,
`github_push` (multi-file single commit via the Git Data API, diff
approval), `github_create_branch`, `github_issues`,
`github_create_issue`, `github_pulls`, `github_create_pull`,
`actions_dispatch`, `actions_watch`, `actions_logs`, `actions_rerun`,
`artifact_download`, `release_create`. Issue comments, PR review comments
and merge are available in the client API with approval.

### App building through GitHub

See [BUILDING.md](BUILDING.md): scaffold a Flutter/Kotlin/Expo/web app,
dispatch the workflow, watch runs and logs in-app, let the agent fix
failures, download the APK artifact and install it — all from the phone.

## MCP servers

Add any MCP server by streamable-HTTP/SSE URL with an optional auth header.
PocketAgent runs `initialize`, discovers tools with `tools/list`, and
exposes them to the agent with the connector name as source label. MCP
tools are treated as writes (approval by default) because their side
effects are unknown.

## REST / OpenAPI connectors

Base URL + API key + optional OpenAPI document URL (paths become callable
operations) or manual endpoints. Requests go only to the base URL host.

## Preset templates

Vercel, Cloudflare, Supabase, Telegram Bot, Gmail and Google Drive presets
are configuration templates for your own API token. Gmail/Drive full OAuth
sign-in needs a backend client secret, so PocketAgent accepts an access
token you generated yourself and says so in the UI — it never pretends to
run an OAuth flow it cannot complete locally.
