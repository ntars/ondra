[简体中文](README.md) | [English](README.en.md)

# Ondra (空谷)

**Let AI become anyone you long to see through Ondra — a lost loved one, someone out of reach, or any fictional character — with companionship that lasts and all data kept on your machine. Built for left-behind children, empty-nest elders and everyone who is lonely, Ondra is the answer to the companionship economy and the silver economy.**

Most "AI companion" products are a chat box plus a persona prompt. The persona is re-described every turn, memory means stuffing history into the context window, and emotion is an adjective. None of them accumulate, and all reset with a new session. Ondra is not another chatbot: it lets AI become the person you want to see, and that relationship grows with every conversation instead of starting over.

Technically, companionship is split into **separately engineered mechanisms**: emotion as a state variable with inertia, memory as a chained pipeline, and context as a budgeted assembly. The UI only reads state projected by plugins; capabilities, pages and services are all provided by plugins, and the implementations of emotion and memory can be replaced by third parties. All data stays on your machine — no account, no back end, no uploaded privacy.

That value is immediate for left-behind children, empty-nest elders and others who are lonely: a companion that understands you better over time, while the data stays at home. This is Ondra's answer to the loneliness economy, the companionship economy and the silver economy.

![Status](https://img.shields.io/badge/status-stable-2ea44f?style=flat-square)
[![Version](https://img.shields.io/badge/version-1.1.0-8957e5.svg?style=flat-square)](#)
[![GitHub license](https://img.shields.io/github/license/ntars/ondra?style=flat-square)](./LICENSE)
[![Flutter](https://img.shields.io/badge/Flutter-desktop-02569B.svg?style=flat-square&logo=flutter&logoColor=white)](https://flutter.dev/)
[![Local](https://img.shields.io/badge/data-local--only-2ea44f.svg?style=flat-square)](#)
[![Tests](https://img.shields.io/badge/tests-1071%20pass%20%2F%2064%20skip-2ea44f.svg?style=flat-square)](#)

---

## 1. Name and Positioning

**Name**: 空谷 Ondra. The application name (window title, web title, about page) uses the full form; the UI brand block uses the short form 空谷 because the sidebar is only 200 wide.

**One-line positioning**: Let AI become anyone you long to see through Ondra — a lost loved one, someone out of reach, or any fictional character — with lasting companionship and all data kept on your machine; for left-behind children, empty-nest elders and everyone who is lonely, Ondra is the answer to the loneliness economy, the companionship economy and the silver economy.

**Repository description**: `空谷 Ondra：让 AI 变成你想见的任何人——逝去的亲人、见不到的人或任意虚拟角色，长期陪伴且数据只留本机；面向留守儿童与空巢老人，孤独经济、陪伴经济与银发经济方案。 | Ondra: turn AI into anyone you long to see, with lasting companionship and all data kept on your own machine.`

**Topics** (20, English only): `affective-computing` `ai-companion` `ai-persona` `companionship` `dart` `desktop-app` `elderly-care` `emotional-ai` `emotion-model` `flutter` `llm` `local-first` `local-llm` `long-term-memory` `offline-ai` `plugin-architecture` `privacy-first` `silver-economy` `text-to-speech` `typescript`

| Item | Value |
|---|---|
| Version | 1.1.0 (tag `1.1.0`) |
| Status | Stable release; see "Direct download" and the Release page for installers |
| Platforms | macOS (`.dmg` / `.zip`) · Windows (installer / `.zip`, runtime bundled) · Android (`.apk`) · Web (builds, browser subprocess limits apply) |
| Repository | <https://github.com/ntars/ondra> |
| License | MIT |

**No back end, no invented data.** The list shows exactly as many plugins as exist; memory, sessions, backups and logs show empty states when there is no source, never a set of plausible-looking sample rows. The screenshots below use a fixed demo fixture that is off by default and documented as such.

---

## Screens

Every image below is a real render of the web build in **light mode** at a 1440×900 viewport: headless Chrome straight out of the page, no compositing, no retouching. The conversation, memories, sessions and backups in them are a **fixed demo fixture used only for screenshots** (`?demo=1`, off by default) — nobody's real data. The same code inside the desktop app shows real readings from `~/.ondra`.

Three columns are the shape of the interface: navigation (200) · current page (480+, the first is **chat**) · the **status panel** (280, fixed) — no matter which sidebar item is selected, the right column always answers "how is Ondra right now". The right column can be collapsed at any time; when collapsed the middle column widens, and when the left column is collapsed a rounded button in the top-left corner brings it back.

![Status: memory and session counts, vitals, three monitoring sources](docs/images/en/ui-status.png)

**Chat and status panel** — the default landing page. The middle column is where you talk to them (input box at the bottom with a usage bar); the right column is always the status panel, no matter which sidebar item is selected: memory points, sessions, backups, enabled plugins, plus vitals (memory settled rate, emotion intensity, context budget, backup freshness) and three monitoring sources (conversation, plugin events, host events). With no data source these counters show `0` and one line of explanation rather than invented numbers. "Kernel assembly: clean" counts degraded items in this boot — whether the kernel is up is a different question from which model provider you picked.

![Memory graph: memory points rendered as neurons](docs/images/en/ui-memory.png)

**Memory graph** — memory is not a search box but a graph: nodes are facts, edges are associations. With a node selected, "Memory chain" walks a read-only path from source quotes → the current fact → link basis (relation, weight, hits) → recall state, and each related fact can be opened to continue along the chain. With a node selected, "Memory chain" also shows the fact's event, stage and visible same-event members (clickable to switch); the header's "Recall timeline" lists each recent turn's selected and dropped memories with their injection block, drop reason, per-item weight, per-channel rank/raw/rrf paths and five/six-factor scores; tagged logs carry session/persona identifiers and are attributed strictly to the current persona and session, while legacy logs are labelled and degraded; entries jump back to the fact's memory chain. The page reads projection views only; when the store cannot be opened it says exactly that instead of drawing fake nodes. Details: [`docs/memory-chain.md`](docs/memory-chain.md).

![History: saved conversations](docs/images/en/ui-history.png)

**History** — session archives at a glance, one entry per conversation with message count and update time, replayable down to the original lines. An empty list stays empty and the copy tells you where the first session will come from.

![Plugins: the bundled plugin list, grouped by origin](docs/images/en/ui-plugins.png)

**Plugins** — the capability boundary lives here: 18 entries grouped by origin (`cordis/` host, `ondra-core/` UI layer, local models, web pages, chat column, persona, memory …), each with version, one-line responsibility and a "bundled" marker. What can be switched off and what cannot is stated on the page, not buried in a config file.

![Backup: local snapshots, timeline and deduplicated usage](docs/images/en/ui-backup.png)

**Backup** — local snapshots, never uploaded: a timeline grouped by day, a storage bar that separates on-disk from what dedupe saved and the raw total, auto backup with 12 / 24 / 48 retention (oldest go first), and an explicit list of what a backup holds and withholds (no plugin code, no kernel assembly layer, no keys). SQLite is copied consistently; a restore needs the maintenance flow that pauses the kernel.

![Transfer: four exits for memory, persona and preferences](docs/images/en/ui-transfer.png)

**Transfer** — memory, persona pack, preferences and full data, all as plaintext files you place yourself; the same memory never grows two copies, and a backup JSON is written before any import.

![Guide: how to use it in three minutes](docs/images/en/ui-guide.png)

**Guide** — five sections shipped in the product: what the three columns are, how to start a conversation, how memory forms, what plugins decide, and who holds the data.

![Logs: conversation log, the extraction chain line by line](docs/images/en/ui-log-dialog.png)

**Conversation log** — each turn's reasoning, tool calls and extraction results land line by line: how many lines came in, what extraction returned, which fact settled, how many parts and tokens the context assembly used. When a turn goes wrong, start here instead of guessing.

![Logs: plugin log, calls and timeouts](docs/images/en/ui-log-plugin.png)

**Plugin log** — every request, return and timeout, tagged with the plugin name. Which link is slow and which is degraded is visible without reading code.

![Logs: system log, boot and self-check](docs/images/en/ui-log-system.png)

**System log** — host and runtime state: which plugins the kernel assembled at boot, whether the store opened, whether the model gateway is ready, whether this boot degraded anything. On a clean start the page is quiet — which is exactly what it should look like.

---

## 2. Overview

### 2.1 Background

Most "AI companion" products are a chat box plus a persona prompt. The persona is re-described every turn, memory means stuffing history into the context window, and emotion is an adjective. None of them accumulate, and all reset with a new session.

### 2.2 The problem

Break companionship into **separately engineered mechanisms**: emotion as a state variable with inertia, memory as a pipeline, context as a budgeted assembly — and let third parties replace any of them as plugins.

### 2.3 Approach

The UI is a runtime client, not a plugin framework. There is exactly one plugin system (Cordis), and exactly one layer between UI and plugins: **projection**. Pages read projected state and never hold plugin internals.

### 2.4 Suitable for

- Local desktop companion apps whose data must not leave the machine;
- Architectures where third parties should be able to replace memory or emotion implementations;
- Reusing one plugin code base across desktop and mobile.

### 2.5 Not suitable for

- Multi-user accounts and cloud sync: data is local and there are no accounts;
- Turnkey public services: there is no back end;
- Running multiple personas in the background on a phone. Android keeps one connection open for the selected persona.

### 2.6 Strengths and limitations

| Strength | Evidence |
|---|---|
| Everything is a plugin | Capabilities, pages and services all come from plugins; the core cannot be disabled but its implementations can be replaced |
| Data provably local | Routes through the local gateway `127.0.0.1:3425` by default, with no key and no external calls |
| Content-addressed backups | A second snapshot with identical content adds 0 bytes (measured locally) |
| Single UI exit | Pages never hard-code colours or sizes; everything comes from `lib/design/` |
| Honest empty states | With no data it says "emotion has not settled yet", not "waiting for a data source" |

| Limitation | Scope | Mitigation |
|---|---|---|
| Sandbox disabled on macOS | Cannot ship on the Mac App Store | Distribute a `.dmg` directly; documented in README and build script |
| No subprocess on web | The middle-column chat cannot reach the local kernel and reports it honestly | Use the desktop build |
| Android kernel | The bundled Node runtime and native modules require ARM64 | Use the ARM64 APK on a compatible device |

---

## 3. Core Features

| Feature | Trigger | Result |
|---|---|---|
| Three-column shell | Launch | 200 sidebar + 480 content (chat first) + 280 status panel, 960×600 content area |
| [Desktop persona switching](docs/desktop-personas.md) | Select a name above the chat | Each reply returns to its original chat. Drafts, unread counts and background activity settings stay with each persona. Up to 10 personas can be active. |
| Android chat | Switch personas from the chat screen | The phone connects to the last persona selected and resumes that conversation. |
| Chat rhythm | Choose immediate delivery or wait 2 seconds (default) or 5 seconds | Messages sent in quick succession share one request. Drafts stay local. If you stop a reply, the bundled kernel keeps only the bubbles already shown. |
| [Developer mode](docs/developer-mode.md) | Enable it in About | View diagnostics in the chat and plugin pages. Off by default. |
| Chat | Send a message | Spawns `dsh --profile ondra`, JSON-RPC over stdio, routed to the local gateway |
| Plugin page | Open "Plugins" | Merges 18 bundled entries with the current assembly-layer entries; toggles apply on next kernel connection |
| Memory map | Open "Memory" | Reads read-only views such as `v_memory_active` / `v_link_all` / `v_event_members` from `~/.ondra/user/ondra.db`, laid out deterministically by id hash; "Memory chain" walks source → fact → event stage/association → recall; "Recall timeline" reads `inject.*` ledger lines from `~/.ondra/logs/ondra-code.log` (tagged logs carry session/persona; legacy logs degrade by visible memories) |
| History | Open "History" | Reads the kernel session store, titles from the first user message, newest activity first |
| Backups and timeline | Open "Backups" | Content-addressed snapshots; the timeline takes the window, wheel / arrow keys to travel, `⏎` restore, `esc` exit |
| Memory import/export | Open "Transfer" | Exports Markdown / JSON, imports really write to the database with id + text dedup |
| Status panel | Open "Status" | Three vitals, two emotion axes, three logs, gateway probe, kernel assembly check |
| Local deployment | Plugins → "Local model" config | Validates the `llama-server` runtime manifest, imports a local GGUF, starts/stops the process and polls `/v1/models` |
| Web browsing | Allow-listed open request | System WKWebView platform view, no sidebar entry |
| Settings write to kernel | Toggle any setting | Writes the changed field into the plugin's `config` block in `~/.ondra/dsh/profiles/ondra/cordis.patch.yml` (kebab-case); applies on next kernel launch. `settings.json` is a legacy shape and is not read by the kernel |
| System-side switches | Launch at login / prevent sleep / notifications | Drive the launchd login item, the `caffeinate` process and `osascript display notification` respectively |
| Continuous sending | Choose immediate, 2 s (default) or 5 s in "Chat rhythm" | Messages appear one by one; typing again extends the wait. Only sent messages are submitted together, never drafts |
| Continue while replying | Send another message directly | Supplements are answered together after the current reply. Manually stopping keeps what was already shown and pending supplements wait for the next send |
| Split replies | Choose one message or at most 2–4 messages in "Chat rhythm" | Default is at most 3. Overflow joins the last message; message interval and night-time speed are configurable |
| Enter to send | Press Enter in the input | Send on Enter when enabled; newline on Enter when disabled. Ctrl or ⌘ + Enter always sends |

---

### 3.8 Plugin inventory (two sides, each real)

#### 4.0.1 UI side (Flutter, `lib/plugins/`)

| Plugin | Responsibility | Status |
|---|---|---|
| ondra-ui | Three-column shell, registry, onboarding mount point | ✓ |
| ondra-onboarding | Five-step first-run setup (name, persona, channel, API, permissions); custom API can test the connection; automatic source states it needs the local Magpie gateway | ✓ |
| ondra-status | Status panel: reads ondra.db / logs / port probe | ✓ |
| ondra-memory | Memory graph: read-only views of memory_fact / memory_link / memory_event_member, including memory chain, event stage chain and per-turn recall timeline | ✓ |
| ondra-history | History plus a read-only detail overlay per session | ✓ |
| ondra-plugins | Plugin manager: 18 bundled entries + assembly layer; toggles really edit YAML | ✓ |
| ondra-backup | Backup and restore: real files + timeline + platform guard | ✓ |
| ondra-transfer | Import/export: real files + sqlite, with export read-back verification | ✓ |
| ondra-guide | In-app guide (five questions) | ✓ |
| ondra-logs | Three log views: transport / ondra-code / window.log | ✓ |
| ondra-chat | Middle-column chat: attachments reach the kernel, new conversation resets the session, offline banner + reconnect | ✓ |
| ondra-settings | Four settings categories (general / model connection / persona / about): model API writes `magpie-user-api.patch.yml` and `.credentials.yaml`; persona selection stays in preferences | ✓ |
| ondra-desktop-pet | Desktop pet window: native separate window + six-layer figure / offline poses / system TTS | ✓ |
| ondra-developer | Developer mode: per-turn diagnostics, advanced log and runtime details (off by default) | ✓ |
| ondra-diary / dream-scheduler / aliases | Kernel-side TS: daily raw diary / idle dream scheduler / key-name alias shim | ✓ |
| ondra-daily-life | Extension plugin: daily-life weekly schedule / today's plans / automatic supplements (closable) | ✓ |
| ondra-model | Model gateway (TS runtime side): provider / model resolution, validation and default model; no Dart page | ✓ |
| ondra-store / runtime | TS kernel implementations (`src/`), no Dart UI | ✓ |
| ondra-beichen-api / browser / voice / channel / emotion / relationship / font / locale | Kernel-side TS implementations (`src/`); browser allow-list is persisted | ✓ |

**Where settings land**: the effective place is the `config` block of each plugin entry in
`~/.ondra/dsh/profiles/ondra/cordis.patch.yml` (passed to `apply(ctx, config)` at kernel assembly).
Settings changes are written there and apply on the next kernel launch; `settings.json` is a legacy
shape and is not read by the kernel.

#### 4.0.2 Kernel side (TS, running in `plugin-profile/` `@ondra/*` packages)

Plugin packages are grouped by whether they share one state (memory / emotion / persona /
relationship / channel / voice / model / store / runtime …); the layout lives in
`lib/plugins/LAYOUT.md`. The chat chain declares `deepseek-official` and `magpie` routes in the
assembly layer; providers without a route are blocked with an explanation when set as default.

---

## 4. Core Characteristics

### 4.1 Everything is a plugin

The UI implements no capability. `ondra-core/` ships by default and cannot be disabled, `ondra-extensions/` can be toggled, `ondra-custom/` is user-installed; `cordis/` is the host, not a plugin.

### 4.2 Emotion is a state variable, not an adjective

Emotion carries inertia: the previous turn influences this one instead of being re-described. The two axes show settled values, and with no data they say "not settled yet".

### 4.3 Memory is a pipeline, not a vector store

Capture, distillation, deduplication, decay, recall and injection are one chain; every link is a separate plugin that can be replaced or disabled.

### 4.4 Context has a budget

Frozen prefix + incremental injection + budget packing. Reassembling the system prompt every turn multiplies cost, and freezing the prefix is the answer for the cost-sensitive part.

### 4.5 Content-addressed backups

`~/.ondra/backups` holds an object store and snapshot manifests only. Identical content is stored once: 32 files / 437 KB locally, with a second snapshot adding 0 bytes.

### 4.6 Boot-order self-healing

Kernel plugins turn "unavailable" when a dependency is missing, and the loader applies them concurrently. `ondra-boot-settle` restarts the ones that raced ahead once dependencies are truly ready; gate scripts live under `tool/`.

---

## 5. Design Details and Engineering Trade-offs

The full reasoning lives in [docs/design-notes.md](docs/design-notes.md) (Chinese); key decisions:

| Decision | Rationale |
|---|---|
| No system title bar, content exactly 960×600 | Each column has its own header; a system title bar would make two. `frameRect(forContentRect:)` converts content size to frame to avoid 32pt shrinkage |
| Paper with radius 12 and a 4px gap | The 4px gap is the entire sense of translucency: desktop shows through the seam. The paper must be opaque or seam and surface blur together |
| Four right-pane states on one width track | Collapse / expand / enter immersion / leave immersion can reverse mid-flight; the collapsed pane stays in the tree to keep scroll position and drafts, with `ExcludeFocus` blocking the keyboard |
| Local gateway magpie by default | No external calls; `apiKeyEnv` must be non-empty or the manual route fails at credential resolution |
| Toggle plugins by editing YAML comments | The assembly layer is the kernel's only entry; writes keep a `.bak` and rename a temp file into place |
| Restore overwrites but never deletes | "Not in the snapshot" may mean it did not exist or was out of scope; a `preRestore` snapshot is taken first |
| Font bundled in repo | The official unmodified MiSansVF.ttf is packed at build time; no subsetting or reformatting; rare glyphs fall back to system fonts |

---

## 6. Technology Stack and Dependencies

| Layer | Technology | Version constraint |
|---|---|---|
| UI | Flutter (desktop + web) | Dart SDK ^3.14.0 |
| Plugin framework | Cordis (`@deepseek-ai/cordis`) | 4.1.0, vendored, MIT |
| Kernel | dsh (`@deepseek-ai/dsh`) | Bundled runtime (Node 24.x + dsh + plugin profile); global install also works for development, subprocess JSON-RPC over stdio |
| Plugin source | TypeScript | Under `~/.ondra/dsh/profiles/ondra` |
| Local storage | SQLite (read through the resolved `sqlite3` CLI with `-json`: `ONDRA_SQLITE3` → bundled runtime → common platform locations → PATH) | No native package |
| Model gateway | magpie (OpenAI-compatible) | `127.0.0.1:3425` |
| Tests | `flutter test` | 1071 pass / 64 skip |

Full third-party disclosure (including fonts and icons) is in [THIRD-PARTY.md](THIRD-PARTY.md).

---

## 7. Installation and Deployment

### 7.1 Requirements

| Item | Requirement | Purpose |
|---|---|---|
| Flutter | stable (Dart 3.14+) | Desktop, Android and web builds |
| Xcode | Full install | macOS build |
| Node.js | 24.9+ | Kernel and plugins. Release builds use 24.x. |
| llama.cpp | Optional, `brew install llama.cpp` | Local model deployment |

### 7.2 Install and run

```sh
git clone https://github.com/ntars/ondra.git
cd Ondra && flutter pub get
flutter run -d macos
```

### 7.2.1 Android and desktop share the mainline

This section describes the current source. Released installers follow their release notes.

Windows, macOS and Android all use the Flutter app, `plugin-profile/` and the `DSH_VERSION`
selected by [Release build](.github/workflows/release.yml). In Actions choose
**Release build → Run workflow → main**, leaving `target_tag` and `notes_tag` blank.
Desktop, Android and plugin jobs check out the same triggering commit. Download the APK from the
`android` artifact after a successful run; that manual run only produces build artifacts.

Ordinary branch pushes run the existing checks. Pushing a numeric version tag triggers the full
release flow; `target_tag` rebuilds and publishes an existing tag, while `notes_tag` only updates
release notes.

Phones open on chat. Configure an OpenAI Chat Completions-compatible service under Model connection.
History is stored per persona and session. Importing personas, migrating data and restoring backup
ZIPs use the system file picker. Restoring a backup pauses chat and saves the current data first.
Desktop launch-at-login and local llama models are not offered on phones. Plugins that need native
dependencies such as node-pty, koffi or sharp still require a matching Android build.

**Android packaging order** (Linux build host; exact commands in the `android` job of the workflow):

1. Install the same dsh version and run `node tool/assemble_runtime.mjs --closure-only`.
2. Run `bash tool/build_android_addons.sh build/android-addons` with the NDK.
3. Install the workflow's pyelftools version and run `node tool/pack_android_kernel.mjs`
   to rebuild `jniLibs`. The packer adapts locks and session writes only in the temporary Android
   copy; if a kernel upgrade fails the compatibility check, verify the new write semantics.
4. Run `python3 tool/build_android_sqlite.py "$ANDROID_NDK_HOME"` with the same NDK, then build
   the APK. Verify with `apksigner verify` and `tool/verify_android_apk.py`. The APK unpacks the
   kernel into app-private storage and decides whether to re-extract on upgrade by the resource
   SHA-256.

The release package name is `cn.ntars.ai`. Signing secrets come from Actions and an in-place
upgrade requires the same package name, signature and an allowed version. For local acceptance,
assemble the Android runtime and set `ORG_GRADLE_PROJECT_ondraPreview=true` before building; the
package becomes `cn.ntars.ai.mobilepreview`, so both can coexist with separate data. Release builds
do not set this variable.

### 7.3 Direct download

Installers for all three platforms live under `1.1.0` in [Releases](https://github.com/ntars/ondra/releases/tag/1.1.0), with `SHA256SUMS.txt`:

| Platform | Asset | Notes |
|---|---|---|
| macOS (Apple Silicon) | Use the `.dmg` / `.zip` listed on the Release page | The `.zip` holds the same `.app` |
| Windows (x64) | Use the installer / `.zip` listed on the Release page | Run the installer, or extract the whole `.zip` then run `ondra.exe` |
| Android | Use the `.apk` listed on the Release page | arm64 for regular devices; `-universal` adds more ABIs |

Download `SHA256SUMS.txt` and verify with `shasum -a 256 -c SHA256SUMS.txt`. Follow the Release notes if your OS prompts about an unidentified developer.

### 7.4 Build and distribute

```sh
# macOS: a universal binary (x86_64 + arm64) straight from this machine
flutter build macos --release
# → build/macos/Build/Products/Release/空谷 Ondra.app
ditto -c -k --norsrc --noextattr --keepParent "空谷 Ondra.app" Ondra-macos.zip
hdiutil create -volname "空谷 Ondra" -srcfolder "空谷 Ondra.app" -ov -format UDZO Ondra-macos.dmg

# Android ARM64. Assemble the kernel and native libraries first as in .github/workflows/release.yml.
flutter build apk --release --target-platform android-arm64

# Web: static output, cannot reach the local kernel
flutter build web --release     # → build/web
```

`ditto` must use `--norsrc --noextattr`. `--sequesterRsrc` stuffs extended attributes into `__MACOSX/`,
which lands hundreds of `._*` leaf files on the unpacking side; WinRAR and some extractors then flag the archive as corrupt.

**Windows can only be built on Windows** (no MSVC cross-compilation), via `.github/workflows/release.yml`:
Actions → Release build → Run workflow, then grab `ondra-windows` from Artifacts.

Four hard constraints: App Sandbox off (needed to spawn a local subprocess), no native plugins, the GUI locates `dsh` itself, and a separate data directory (`DSH_HOME=~/.ondra/dsh`).

### 7.4.1 dsh-ondra and Ondra-web

- **dsh plugin**: `dsh-plugin/` is the `dsh-ondra` core chat plugin for DeepSeek Harness 0.2.2-rc.5. It injects the Ondra persona voice and minimal local memory and depends only on official cordis. Install with `sh dsh-plugin/install.sh`, or download `dsh-ondra-1.1.0.tgz` from this release and run `dsh plugin --profile <name> add dsh-ondra-1.1.0.tgz`. Market index: <https://raw.githubusercontent.com/ntars/ondra/main/dsh-plugin/market/index.json>.
- **Browser extension**: `web-extension/` provides `Ondra-web` in sidebar and new-tab forms, with a user-supplied OpenAI-compatible API and no local kernel dependency. `node web-extension/scripts/build.mjs --flutter --package` produces Chromium `.zip` / `.crx`, Firefox `.xpi` and a Safari project / zip, shipped as sideload packages with this release. Store listings, screenshots and privacy policy live in `web-extension/store/`.
- Both artifacts share `shared/persona/ondra-persona.json` and use the same version and release as Ondra; they do not create plugin- or extension-specific tags. Store submission, AMO signing, Apple notarisation and real-device acceptance are account or manual steps.

### 7.5 Upgrade and uninstall

Upgrade: replace the `.app`, leave the data directory alone. Uninstall: delete the app and `~/.ondra/` (sessions, memory, backups, logs) — irreversible, so export a backup first.

### 7.6 Containerisation

A desktop app is not containerised; the web build is static output that can be hosted anywhere, but cannot reach the local kernel.

---

## 8. Quick Start

```sh
flutter run -d macos            # desktop: can spawn dsh, the middle-column chat really talks
flutter run -d chrome           # browser preview: no subprocess, the middle-column chat reports it honestly
tool/dev.sh                     # dev preview on 9060 with hot reload (r / R / q)
```

To get real replies on desktop:

```sh
npm i -g @deepseek-ai/dsh       # kernel
export DEEPSEEK_API_KEY=sk-...  # model key
```

Expected result: the boot screen shows "空谷 · 记得住，也帮得上", then the three-column shell; ten sidebar items switch pages; the middle-column chat returns text and usage after sending a message.

The first launch opens a five-step guide. In step 4 ("Connect API"), a custom API has a **Test connection** button: it sends one minimal OpenAI-compatible completion request only to the address you entered (redirects are not followed, so the key cannot be forwarded elsewhere) and reports actionable reasons for bad keys, bad address/model, rate limits or timeouts. Choosing the automatic source now states explicitly that it uses the local Magpie gateway (`127.0.0.1:3425`, with Magpie installed and running) and offers a **Check local gateway** probe; if Magpie is not running, pick the custom API instead.

Debug parameters (web only): `?page=plugins`, `?settings=1`, `?boot=hold`.

### Desktop personas and relationships

In **Settings → Persona**, import a Markdown file or a `.skill`, `.zip` or `.ondra` pack. To include attachments, choose **Import Skill folder** and select the directory containing `SKILL.md`. Importing a single Markdown file reads only that file. Ondra keeps the author's section order within the prompt budget. Importing a pack never runs its scripts.

If `meta.json` lists a Markdown file under `references/` in `files` and the `References`, `按需读取` or `渐进披露` section in `SKILL.md` links to it or quotes its path in backticks, Ondra uses spare prompt space for complete `## Chat persona` and `## Chat voice` sections (also `## 聊天人格` and `## 聊天表达`). Disabling `includeExtras` skips this step. The model can still read other material on demand.

A successful import selects the new persona. To switch, click **Select** beside another persona. Open **Relationship**. Keep **Follow the Skill**, pick a relationship or enter a custom one. Click **Reconnect** to apply. The prompt asks the model to use the selected relationship only when the Skill leaves it open. Changing the relationship alone preserves the conversation and its progress.

The Skill defines the persona's character and voice. Ondra uses the current conversation, relationship progress and reason for reaching out to suggest how to respond, show care or share an experience. For example, if you select **Elder** and the Skill leaves that role open, Ondra suggests offering experience when wanted and leaving the decision to you. Existing Skills need no changes. The model decides which suggestions fit as it writes the reply, with no extra model call to check the Skill.

Use **Persona → Relationship and nickname** to change the relationship and your display name. **Status → Relationship progress** shows the current stage, days logged, familiarity, affection, trust and intimacy for the selected persona. Older saves show only the values they contain.

Story time and real time share the same relationship progress. Each persona counts only local dates when you chat. Returning after a long break counts as one visit. Older saves retain their recorded days and stage. Growth reflects how much you share and how long you actively chat. Splitting a message gives no extra credit. A gap of 20 minutes starts a new conversation segment. Ordinary conversations can take a persona through all five stages.

Memory extraction can identify a heart-to-heart during a regular chat. Once verified, a heart-to-heart earns at least four times the ordinary gain for the same part of the conversation, summed across all four dimensions. Each dimension displays up to 100%. Ordinary progress continues when extraction is unavailable.

Switching back to a persona resumes its last chat. On the first upgrade, the active persona inherits the unlabelled desktop conversation. The old files stay in place. Mixed histories cannot be split automatically. For packs without `meta.json`, the content determines the persona ID, so editing and reimporting creates a new persona. To keep the same conversation, export the pack first and preserve its `meta.json` and original `slug` when editing.

**Long-term memories are separate for each persona.** In an older save with a single persona, that persona inherits unlabelled private memories. With multiple personas, Ondra checks the original messages for ownership. Unresolved memories stay on the device and are excluded from automatic recall. Explicitly public memories remain shared.

Follow-ups like “What happened next?” can refer to the last event in the same session for up to two turns or ten minutes, whichever comes first. Changing the subject ends the link. Search terms help locate memories and stay out of the chat prompt. If you withdraw “I entered the Sea Breeze exhibition,” a separate “I won silver” can remain without drawing the exhibition name from the withdrawn entry.

On the desktop API, memory extraction defaults to an output limit of 4096 tokens for DeepSeek Flash and 1200 for other models. Manual limits take precedence. Chat limits stay unchanged. If output gets cut off, Ondra keeps the pending messages and retries a smaller batch at the next extraction.

---

## 9. Configuration

| Key | Type | Default | Required | Purpose |
|---|---|---|---|---|
| `DEEPSEEK_API_KEY` | env | none | yes for chat | Model key |
| `MAGPIE_API_KEY` | env | `local-loopback` injected by the app | no | Local gateway credential; empty breaks the manual route |
| `DSH_HOME` | env (injected into subprocess) | `~/.ondra/dsh` | no | Kernel data directory |
| `ONDRA_DSH_HOME` | env | none | no | Overrides `DSH_HOME` |
| `--dart-define` | build flag | none | no | Compile-time constants |

Locations: `~/.ondra/user/ondra.db` (memory), `~/.ondra/dsh/` (sessions and assembly), `~/.ondra/backups/` (snapshots), `~/.ondra/logs/transport.log`, `ondra-code.log`, `window.log`.

Hot update: plugin toggles take effect on the next kernel connection; a running process does not re-read YAML, and the UI says so.

---

## 10. API and Module Reference

| Interface | Form | Note |
|---|---|---|
| `plugin.json` | manifest | Fields: `id` / `name` / `version` / `kind` / `layer` / `closable` / `owner` / `summary` / `provides` / `depends` |
| Plugin id rule | naming | `ondra-` prefix with hyphens; Dart files stay snake_case |
| Injection | `ctx.inject([...], cb)` | Callback injection runs when all services are ready; plain `inject` does not block on unprovided services |
| Projection | `*_client.dart` | The only layer between UI and plugins |
| Module registration | `OndraModule` | One module = one sidebar item + one page, registered in `ondra-ui/ui/registry.dart` |
| Kernel protocol | JSON-RPC over stdio | Subprocess `dsh --profile ondra` with handshake and message stream |

---

## 11. Repository Layout

```text
Ondra/
├── lib/
│   ├── main.dart                 single entry: persona / plugin list → kernel → runApp
│   ├── app/                      root widget, window capability, version, debug port
│   ├── design/                   colours, radius, spacing, theme, page frame, primitives
│   └── plugins/                  every capability is a Cordis plugin
│       ├── cordis/               framework (4.1.0, vendored)
│       ├── dsh-base/             kernel
│       ├── ondra-core/           bundled, not closable (UI under ondra-ui/)
│       ├── ondra-extensions/     bundled, closable
│       └── ondra-custom/         user-installed
├── plugin-profile/               bundled plugin-package snapshot (build input, see 7.4)
├── dsh-plugin/                   DeepSeek Harness plugin dsh-ondra (persona + minimal memory)
├── web-extension/                Ondra-web sidebar + new-tab extension
├── shared/persona/               single source for persona and memory contracts
├── shared/window_geometry.h      shared native window geometry constants and pure math
├── macos/                        native window entry (no title bar, 960×600)
├── windows/                      native window entry (960×600 content, min same, centered)
├── linux/                        native window entry (960×600 content, min same, centered)
├── assets/                       brand, personas, icons
├── benchmarks/                   baseline JSON (from test/ondra_benchmark.dart)
├── docs/                         design-notes.md, platforms.md, performance.md
├── tool/                         dev.sh, icons.sh, typecheck_plugins.sh, benchmark.mjs
└── test/                         1071 pass / 64 skip (`flutter test`)
```

---

## 12. Performance

### 12.1 Local baseline (Dart headless scope)

Environment: macOS 27.3 (Darwin 27.3.0, arm64) · Apple M5 Max · 128 GiB RAM · Node.js v26.13.1 ·
Flutter 3.50.0 stable / Dart 3.14.0; measured 2026-12-31 (UTC 14:37:48) on branch `ntars/ondra-advance` @ `534bf6e`.
Command: `node tool/benchmark.mjs --iterations 5` (raw JSON: [`benchmarks/baseline.json`](benchmarks/baseline.json)).

| Metric | Samples | Min ms | Median ms | p95 ms | Max ms |
|---|---:|---:|---:|---:|---:|
| Pre-first-frame prefs read (`settingsClient.load`) | 1 | 5.697 | 5.697 | 5.697 | 5.697 |
| BootScreen first-frame build/layout | 5 | 9.973 | 11.410 | 11.906 | 11.906 |
| Boot screen to main shell first frame | 5 | 27.000 | 29.986 | 33.039 | 33.039 |
| Page-switch first frame (10 modules × 3 cycles) | 30 | 2.039 | 18.145 | 56.487 | 57.463 |

The configured 700ms boot-screen hold is fake-clock time and is not included above; the
`1000 / 18.145 ≈ 55.1` derived figure is the same debug headless metric, **not** real-device
or Release display FPS. Scope: Dart widget build/layout/frame scheduling of the real `OndraApp`
under `flutter test` / `flutter_tester`; excludes native process launch, engine init, GPU
rasterization/vsync and post-first-frame kernel/plugin loading. Method, per-module medians and
boundaries: [`docs/performance.md`](docs/performance.md).

### 12.2 Other measured results

| Item | Result | Condition |
|---|---|---|
| Gates and regression | 158 passed / 2 skipped / 160 gates (135 JS + 23 Python + 1 shell + 1 Dart) | Gate scripts under `tool/` |
| Backup deduplication | second snapshot added 0 bytes | 32 files / 437 KB, identical content |
| Memory import dedup | two imports added 0, skipped 10 | 10 memories / 55 source passages |
| Tests | 1071 pass / 64 skip | `flutter test --reporter expanded` |

Still unmeasured: real-device/Release cold-start wall time and GPU frame rate, memory footprint,
long-run stability (see the "still unmeasured / real device" section of `docs/performance.md`).

---

## 13. Security and Privacy

- **No external network by default**: chat routes through the local gateway `127.0.0.1:3425`.
- **Credentials excluded from backups**: `.credentials.yaml` is explicitly out of scope, as are `logs/`, `cache/`, `tmp/` and `node_modules/`.
- **Cost of a disabled sandbox**: spawning a local subprocess and reading the user directory requires it, so the app ships directly and not via the Mac App Store.
- **Allow-listed browsing**: `ondra-browser` opens only allow-listed addresses and has no sidebar entry.
- **Third-party plugins are trusted code**: they run in-process and are not sandboxed.
- **Reporting**: see [SECURITY.md](SECURITY.md).

---

## 14. Compatibility

| Platform | Status | Note |
|---|---|---|
| macOS | Stable `.dmg` / `.zip` | Sandbox off; no title bar; 960×600 |
| Windows | Stable installer / `.zip` | Runtime bundled; native entry opens 960×600 content centered with the same minimum (system title bar kept) |
| Android | Stable `.apk` | ARM64 local kernel, single-column chat and full-screen pages |
| Linux / iOS / HarmonyOS | Projects generated | No `1.1.0` installer; narrow-screen targets are non-goals |
| Web | builds | Full UI, no subprocess (browser limitation) |

Runtime: Flutter 3.50.0 stable / Dart 3.14.0; the kernel needs Node.js 24.9+. Missing fonts fall back to PingFang / Hiragino Sans GB / Microsoft YaHei / Source Han Sans.

---

## 15. Known Issues and Limitations

### 15.1 Known issues

| Issue | Scope | Workaround | Tracking |
|---|---|---|---|
| Web cannot reach the kernel | Right pane unusable in browsers | Use the desktop build | By design |
| One active connection on Android | Switching personas requires a reconnect | Use the desktop app for concurrent replies | [Persona guide](docs/desktop-personas.md) |

### 15.2 Unimplemented features

| Feature | Reason | Status |
|---|---|---|
| Group-chat lookback and member permissions | Read side, write side and channel bridge enabled. Read side: session metadata (bot-core `threadKey` / `chatType`+`chatId` / `groupId` / explicit `scope`) resolves to a window scope (group chat → `group:<group id>`; private/desktop → default three scopes) and is passed through `prompt-inject` to `memory-recall` as `request.scope`; `loadCorpus` puts the whitelist into the `listFacts` query condition and the index cache key carries the scope; group windows see their own group plus `private`/`owner`/`public`; non-group/unknown windows see no group memory; empty/bad group ids and conflicting metadata fall back to the default three scopes; hidden entries are counted in `hidden` and a `scope-hidden` degradation note. Write side: `memory-intake` resolves the window scope from session metadata (group chat → `group:<group id>`, private/desktop → `private`) and passes `scope`/`groupId` in the extraction request (persisted in the queue, batched by scope); `memory-extract` writes facts with `scope='group'` + `scopeGroup=<group id>` when `allowGroup=true` (`memory-core.addFact` accepts `scopeGroup` explicitly, non-group facts never store a group id); `allowGroup=false` still rejects extraction with `group-chatter`; missing/invalid/conflicting group ids are rejected with `group-scope-invalid` (never fall back to `private` or an empty-group `group`); dedupe and promise paths are scope-isolated too. Channel bridge (bot-core → dialogue): channel turns request injection for their window from `prompt-inject` (`Injection.plan/render` resolves scope from `request.context` with its own `windowScopeOf`, no second rule set) and merge the injected text into `tail` for `buildMessages` (the frozen prefix is untouched); `inject.*` still writes the new `session/persona` format (session is the channel conversation id `bot-<sha256(threadKey)[:60]>`, persona is the active persona; the recall timeline parses the same format and attributes strictly by session, keeping channel and desktop sessions separate). After a successful committed turn (not failed/aborted), the whole turn (user+assistant, turnId, messageId, threadKey metadata) is handed to `memory-intake.ingest` fire-and-forget; the same `threadKey+messageId` is never written twice; group chats still obey the `allowGroup` red line (default false rejects extraction), group facts land as `scope='group'` + `scopeGroup=<group id>` and private chats as `private`. Group-window channel consistency (round 20): `memory-vector` sync no longer excludes group records, `vector_doc` carries `scope`/`scope_group` columns and filters literal/hybrid/vector (including IVF) search by window scope; legacy persisted rows without scope degrade conservatively to `public` with log/stats notes (the old index never contained group records), and group records without a group id stay out of the index; `memory-recognition` caches indexes per `corpusKeyOf(windowScope)`, puts `visibleScopes()` into the `listFacts` query condition with a `recordVisible` recheck, and filters index blocks plus sync/async recognition by window scope; legacy rows without scope degrade to `public`, while group records without a group id stay invisible; `memory-humanlike` fixed recall pool, cue and ripple all filter through the window scope whitelist (prompt-inject passes `windowScope` to ripple): a group window sees its own group plus the default three scopes, while non-group/cross-group windows cannot see group memory; `memory-recall` passes the window scope through to the vector/recognition probes. Promises/todos: `memory_promise` and `working_todo` gain `scope`/`scope_group` columns (legacy tables get the columns with an empty default → degrade conservatively to `public`; old rows were default-three-scope), and group chats still do not collect promises/todos by default (`allowGroup=false` red line unchanged); when `allowGroup=true`, group promises/todos land with `scope='group'` + `scopeGroup=<group id>` (missing group ids are rejected explicitly), and `listOpen`/`listTodos`/`dueForReminder`/`dueDeadlines`/`overdue`/`promiseOf`/`todoOf`/`statusForFact`/`completeByText`/`remindThen` are isolated by window scope; desktop default windows and the `v_promise_deadlines` wake view exclude group promises, and prompt-inject block ① plus proactive-reason collection read by window scope. Remaining: `memory_fact` has no member/sender column, so member-level permissions are not implemented (safe default is group-level scope; sender is only used for thread isolation); `private` still cannot distinguish different private conversations; recall-timeline view for channel sessions; the group-window context factor still compares the coarse `scope` (no isolation impact); the humanlike fixed-recall `dice()` API accepts scope but has no production caller in this repo (triggered by the host schedule) | Done (read/write sides, group-level permissions, channel bridge, group-window vector/recognition/fixed recall and promise/todo isolation; member-level to extend) |
| Multi-event ownership | Enabled: event member table primary key is now `(fact_id, event_id)` with an `is_primary` marker; legacy single-PK SQLite databases migrate in a transaction during kernel ensure and the read-only views are rebuilt; the memory chain shows the primary event and additional events in separate sections; remaining: recall grouping still picks the primary event deterministically, event ids have no titles, the JSONL backend is not wired into the graph, and real-device legacy upgrades should be backed up first | Done (remaining items to extend) |
| Multi-user and cloud sync | Conflicts with the local-data positioning | Not planned |

---

## 16. Changelog

Follows Keep a Changelog and semantic versioning.

---

## 17. Roadmap

| Item | Target | Status |
|---|---|---|
| Windows package bundling the runtime and exe installer | `1.0.0` | Delivered |
| Native window sizing on Windows / Linux | Next stable release | Implemented |
| End-to-end memory pipeline visualisation | Next stable release | Chain view, per-turn recall timeline, strict persona/session attribution for tagged logs, per-item scoring plus per-channel path/factor persistence, event stage chain and multi-event ownership (composite key / migration / views / UI sections) done (remaining: primary-event recall grouping, event titles, real-device legacy upgrade check) |
| Group-chat lookback and member permissions | Next stable release | Group-window read path (prompt-inject session scope → memory-recall `loadCorpus` / scope-bearing index cache key), write-side group scope persistence (intake resolves session metadata → extract writes `scope='group'` + `scopeGroup` when `allowGroup` is enabled, rejects missing/invalid group ids, dedupe/promises inherit scope) and the bot-core/dialogue channel bridge (channel turns inject for their window into `tail`, then hand successful turns to intake fire-and-forget with per-turn dedupe and the `allowGroup` red line) plus group-window vector/recognition/fixed-recall support and promise/todo reminder-table scope isolation (`memory_promise`/`working_todo` gain `scope`/`scope_group` columns; desktop defaults and the wake view exclude group promises) done (remaining: member-level permissions, per-private-conversation scope inside `private`, recall-timeline view for channel sessions, coarse-scope comparison for the group-window context factor; the humanlike fixed-recall `dice()` API accepts scope but has no production caller in this repo) |
| Frame-rate and cold-start benchmarks | Next stable release | Baseline done (real-device FPS pending) |
| Real-user onboarding | Next stable release | Model connection test and gateway guidance done (first real-user walkthrough / installer check pending) |

All non-commitments.

---

## 18. Contributing

- Environment: Flutter stable / Dart 3.14+ / Node.js 24.9+.
- Three checks: `flutter analyze`, `flutter test`, `tool/typecheck_plugins.sh`.
- Branches: `main` stays buildable; work on `feat/` or `fix/`.
- Commit messages: `<type>(<scope>): <subject>`, scope from `ui` / `plugin` / `core` / `design` / `docs`.
- New plugins need `plugin.json` (fields in `docs/api.md`), a README and a dependency entry in the assembly layer; four-category layout, LAYOUT and manifest consistency are checked by `tool/check_layout.py`.
- Full process in [CONTRIBUTING.md](CONTRIBUTING.md); community expectations in [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
- Contributors and their scopes of responsibility: [CONTRIBUTORS.md](CONTRIBUTORS.md) (Chinese).

---

## 19. Copyright and License

Copyright © 2024-2026 星玖工作室 Ntarstudio. Licensed under the MIT License.

This project is licensed under the **MIT License**; see [LICENSE](LICENSE). It applies uniformly to all source code, plugins, documentation and build scripts — there is no per-directory split and no second licence.

| Scope | Handling |
|---|---|
| All original code, plugins, docs and build scripts | **MIT**, see [LICENSE](LICENSE) |
| `assets/brand/` `assets/personas/` `assets/icons/` and the brand UI | All rights reserved |
| Third-party components and fonts | See [THIRD-PARTY.md](THIRD-PARTY.md) |

Redistribution requires only retaining the copyright notice and the licence text. Commercial use, closed-source forks and modification are all permitted; the licence is **not copyleft**.

`lib/plugins/cordis/` is a vendored copy of Cordis 4.1.0, MIT licensed, copyright its authors.

The names 空谷, Ondra, 星玖工作室 and Ntarstudio belong to the studio; the code licence grants no trademark rights. Copyleft components (GPL / LGPL / AGPL / MPL) are not permitted.

---

## 20. Third-Party Components and Trademark Notice

Third-party summary:

| Component | Purpose | License |
|---|---|---|
| Cordis 4.1.0 | Plugin framework (vendored) | MIT |
| dsh kernel | Chat and tool calls | Per upstream |
| Flutter runtime dependencies | UI and rendering | BSD-3-Clause |
| lucide icons | UI icons | ISC |
| MiSans | Chinese glyphs (bundled, official) | MiSans font licence |

Full inventory, font restrictions and trademark terms are in [THIRD-PARTY.md](THIRD-PARTY.md).

---

## Related Files

- Platform support matrix: [`docs/platforms.md`](./docs/platforms.md)
- Feature list: [`docs/features.md`](./docs/features.md)
- Design notes: [`docs/design-notes.md`](./docs/design-notes.md)
- Architecture: [`docs/architecture.md`](./docs/architecture.md) · Naming: [`docs/naming.md`](./docs/naming.md)
- Release process: [`docs/release.md`](./docs/release.md) · API and module reference: [`docs/api.md`](./docs/api.md)
- Architecture decision records (from D-001, 10 in total): [`docs/decisions/D-001.md`](./docs/decisions/D-001.md)
- Contributing: [`CONTRIBUTING.md`](./CONTRIBUTING.md) · Contributors: [`CONTRIBUTORS.md`](./CONTRIBUTORS.md)
- Code of conduct: [`CODE_OF_CONDUCT.md`](./CODE_OF_CONDUCT.md) · Security policy: [`SECURITY.md`](./SECURITY.md)
- Licence text: [`LICENSE`](./LICENSE) · Third-party components and trademark: [`THIRD-PARTY.md`](./THIRD-PARTY.md)
- Chinese version: [`README.md`](./README.md)
