# Pocket CLI — the in-app terminal

PocketAgent ships its own CLI environment inside the app. **No Termux, no
external apps to install.** The terminal UI, shell built-ins and package
manager are implemented in this repository (MIT); no GPL Termux source is
copied. Android's own `/system/bin/sh` (toybox utilities) provides the real
shell session in the app sandbox.

## Terminal

- ANSI colors, scrollback, multiple tabbed sessions, extra-keys row
  (ESC/TAB/CTRL-C/CTRL-D/ALT/arrows/HOME/END), copy/paste via long-press,
  adjustable font size.
- `HOME` and `PREFIX` live in app storage; `PATH` is
  `$PREFIX/bin:/system/bin:/system/xbin`; `~/.pocketrc` is your shell
  profile (aliases, exports).
- Built-in commands (work everywhere, sandboxed to the granted workspace):
  `ls tree cat grep find mkdir touch cp mv rm wc head tail zip unzip pwd
  cd echo date validate help`. Write commands ask for approval first.
- The agent shares this CLI through the `cli_run` tool (approval +
  activity log + output in the console view).

## JavaScript runtime

`run_js` executes JavaScript in the embedded QuickJS engine
(flutter_js, MIT-licensed bindings; QuickJS itself is MIT). Console output
and the last expression value come back to the agent and the console.

Python: an embedded CPython (e.g. Chaquopy) is on the roadmap; it is not
shipped until it builds reliably in CI. PocketAgent will never fall back
to Termux for it.

## pkg — custom package manager

Termux-style package management, implemented in-app:

```text
pkg list
pkg search [query]
pkg install <name>
pkg remove <name>
pkg update
```

### Index format

A JSON document (default: `packages/index.json` in this repo; change the
index URL in Settings):

```json
{
  "packages": [
    {
      "name": "pocket-hello",
      "version": "1.0.0",
      "description": "Starter hello package",
      "url": "https://raw.githubusercontent.com/rafixbo/pocketagent/main/packages/pocket-hello",
      "sha256": "<hex sha256 of the file>",
      "type": "script"
    }
  ]
}
```

- `type: "script"` installs the file into `$PREFIX/bin/<name>` and makes it
  executable; run it by name in the terminal.
- `type: "tarball"` downloads a `.tar.gz`, verifies the checksum, and
  extracts it into the prefix (paths are sandbox-checked).
- Checksums are **always verified**; a mismatch refuses the install.
- PocketAgent never fakes a package: if it is not in the index, install
  says so.

### Starter packages (in this repo, honestly built)

| Package | What it does |
| --- | --- |
| `pocket-hello` | Proves pkg install + PATH with a shell script |
| `jsonfmt` | Pretty-prints JSON with shell tools |
| `wordcount` | Line/word/byte counter wrapper |

Bigger native packages (git, python, node, curl, jq, ripgrep-style tools)
need permissively-licensed prebuilt binaries packaged in CI; the index
format above is ready for them and each addition must document its license
and checksum. Until a binary is actually built and hosted, it is not
listed — no fake entries.

### Adding a package

1. Add the script/tarball to `packages/` (or host it anywhere HTTPS).
2. Compute its SHA-256.
3. Add an entry to `packages/index.json` and open a PR.

## Honest limits

- Android sandbox: no root, no full Linux distribution, no kernel access.
- The granted SAF folder is not a real filesystem path, so shell sessions
  start in app `HOME`; workspace file operations go through the sandboxed
  built-ins and agent tools. The in-app demo workspace is a real directory.
- Full native toolchains (Flutter/Android SDK builds) cannot run inside
  the app; app building happens through GitHub Actions
  ([BUILDING.md](BUILDING.md)).
