# ytctx

**Token-efficient, single-shot YouTube CLI for coding agents — written in MoonBit.**

`ytctx` replaces multi-turn browser tab / AXTree / DOM scraping (`youtube.com` & `studio.youtube.com`, typically 15–35 KB per page load × multiple clicks) with a single native binary (~3–5 ms startup) that fetches lossless structured metadata, transcripts, channel feeds, and official YouTube Analytics tables in **1 command**.

> 日本語サマリ：コーディングエージェントが YouTube 動画・字幕・チャンネル一覧・YouTube Studio の指標を確認するために毎回ブラウザを開いてクリック巡回する無駄（1タブ 15〜35 KB × 複数往復）を、**1コマンド・欠損ゼロのコンパクト TSV / Markdown** に置き換える MoonBit 製ネイティブ CLI です。

---

## Why `ytctx`?

- **Lossless, not lossy summarization:** Unlike heuristic log/HTML summarizers that risk dropping key context and triggering retries, `ytctx` pulls structured data directly (public YouTube metadata, official Atom feeds, timedtext captions, official YouTube Data API v3, and official YouTube Analytics API v2).
- **Single-shot:** 1 CLI call replaces opening a browser tab, waiting for hydration, clicking tabs, and parsing 30 KB of AXTree noise.
- **Zero MoonBit package dependencies:** Compiles directly against `moonbitlang/core` + system `libcurl` (`-lcurl`).

---

## Installation

Requires [MoonBit](https://www.moonbitlang.com/download/) (`moon`) and `libcurl` (preinstalled on macOS; `libcurl4-openssl-dev` on Debian/Ubuntu).

```sh
git clone https://github.com/hiroyannnn/ytctx.git
cd ytctx
./install.sh
```

---

## Usage

### Zero-Auth Commands (work out of the box)

```sh
# Video metadata (title, channel, publish date, duration, views, chapters, caption tracks, description)
ytctx video "https://www.youtube.com/watch?v=dQw4w9WgXcQ"
ytctx video "https://www.youtube.com/shorts/<id>" --max-desc 1000
ytctx dQw4w9WgXcQ                                         # auto-dispatch!

# Lossless transcript with timestamps (prefers Japanese/English manual captions, falls back to ASR)
ytctx transcript dQw4w9WgXcQ --lang ja,en
ytctx transcript dQw4w9WgXcQ --plain                      # continuous text
ytctx transcript dQw4w9WgXcQ --list-langs                 # list available tracks
ytctx transcript --file captions.xml --plain              # parse local timedtext XML offline

# Note: YouTube restricts unauthenticated plain HTTP fetches to `api/timedtext` on some videos
# (returning an empty 200 body). In those cases `--list-langs` still shows available tracks,
# and `--file` parses any downloaded XML caption file offline without loss.

# Channel latest videos / Shorts via official public Atom feed (compact TSV)
ytctx channel @GoogleDevelopers --limit 10
ytctx channel UC_x5XG1OV2P6uZZ5FSM9Ttw --shorts
```

### Official API Commands (optional; zero plaintext token files on disk)

To prevent credential theft in coding-agent environments (infostealers, supply-chain scripts, or prompt-injected file reads), `ytctx` intentionally **does not read plaintext token files** (no `~/.config/ytctx/token.json` and no `--token-file`).

Use a short-lived, read-only OAuth access token (`https://www.googleapis.com/auth/yt-analytics.readonly`, 1-hour expiry, no refresh token) and pass it only at command invocation time via `--token-stdin` (recommended) or an ephemeral secret-injection wrapper (`op run`, `secret-run`, etc.):

```sh
# Recommended: pipe a short-lived yt-analytics.readonly token via stdin (nothing on disk or in shell env)
security find-generic-password -s ytctx-readonly -w | ytctx analytics channel --days 28 --token-stdin
op read "op://Private/ytctx/access_token" | ytctx analytics <video-url-or-id> --start 2026-01-01 --end 2026-01-28 --token-stdin

# Alternative: inject ephemeral YOUTUBE_ACCESS_TOKEN for a single process (avoid exporting in .zshrc)
op run -- ytctx analytics channel --days 28

# Optional: ephemeral Data API v3 key for `video --api` / `channel`
op run -- ytctx video dQw4w9WgXcQ --api
```

---

## Agent Integration (`AGENTS.md`)

Prefer a 2-line inline snippet in `AGENTS.md` over registering a separate `SKILL.md` (which adds an extra round-trip just to read the skill doc):

```markdown
- If `ytctx` is on PATH, inspect YouTube videos/transcripts/channels/Studio analytics via `ytctx` directly without browser tabs or `--help` round-trips:
  - `ytctx video <url|id> --max-desc 400` / `ytctx transcript <url|id> --lang ja,en` / `ytctx channel <@handle|UC...> --limit 10` / `ytctx analytics <channel|video_id> --days 28 --token-stdin`
```

---

## Live Payload Reduction (Public Endpoints)

Measured against public Google Developers YouTube pages (zero auth):

| Operation | Raw Payload | Browser AXTree (typical) | `ytctx` Output | Reduction |
|---|---:|---:|---:|---:|
| `ytctx video <id> --max-desc 400` (title, stats, 19 chapters, 22 caption summary, desc) | 1,687 KB HTML | ~25–33 KB | **1.67 KB** | **-99.9% vs HTML / -94% vs browser** |
| `ytctx channel @GoogleDevelopers --limit 10` (latest videos + Shorts TSV) | 33.9 KB Atom XML | ~25–30 KB | **0.98 KB** | **-97.1% vs XML / -96% vs browser** |

---

## Development

```sh
moon test --target native
moon fmt --check
moon build --target native --release
```

## License

Apache-2.0
