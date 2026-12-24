///|
pub let version : String = "0.1.2"

///|
pub fn usage_text() -> String {
  let s =
    #|ytctx v0.1.2 - Token-efficient YouTube CLI for coding agents (MoonBit)
    #|
    #|Usage:
    #|  ytctx <url|id|@handle>   Auto-dispatch (video URL/ID -> video, @handle/UC... -> channel)
    #|  ytctx video <url|id>     [--max-desc N] [--api]
    #|                           Fetch title, channel, stats, duration, chapters, captions, description
    #|  ytctx transcript <id>    [--lang ja,en] [--plain] [--list-langs] [--max-chars N]
    #|                           [--file PATH] (parse local timedtext XML offline)
    #|                           Fetch lossless timedtext captions as compact [MM:SS] lines
    #|  ytctx channel <ref>      [--limit N] [--shorts]
    #|                           Fetch channel latest videos/Shorts via official Atom feed as TSV
    #|  ytctx analytics <target> [--days N] [--start YYYY-MM-DD] [--end YYYY-MM-DD]
    #|                           [--metrics LIST] [--dimensions LIST] [--token-stdin]
    #|                           Query official YouTube Analytics API v2 (target: channel or video URL/ID)
    #|  ytctx version | help
    #|
    #|Auth (analytics only; no plaintext token files on disk):
    #|  --token-stdin            Recommended: pipe a short-lived yt-analytics.readonly token via stdin
    #|                           (e.g. from macOS Keychain or `op read`)
    #|  YOUTUBE_ACCESS_TOKEN     Optional: ephemeral per-command OAuth bearer token
    #|                           (inject at runtime via `op run` / `secret-run`; avoid shell export)
    #|  YOUTUBE_API_KEY          Optional: ephemeral Data API v3 key for `video --api` / `channel`
    #|
  s
}

///|
fn parse_nonneg_int(s : String) -> Int? {
  if s.is_empty() {
    return None
  }
  let mut acc = 0
  for ch in s {
    let c = ch.to_int()
    if c < 48 || c > 57 {
      return None
    }
    if acc > 200000000 {
      return None
    }
    acc = acc * 10 + (c - 48)
  }
  Some(acc)
}

///|
fn split_csv(s : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  for ch in s {
    if ch == ',' {
      let item = buf.to_string()
      if !item.is_empty() {
        out.push(item)
      }
      buf.reset()
    } else if ch != ' ' && ch != '\t' {
      buf.write_char(ch)
    }
  }
  let rem = buf.to_string()
  if !rem.is_empty() {
    out.push(rem)
  }
  out
}

///|
fn parse_digits_slice(chars : Array[Char], start : Int, len : Int) -> Int? {
  let mut acc = 0
  for i = start; i < start + len; i = i + 1 {
    let c = chars[i].to_int()
    if c < 48 || c > 57 {
      return None
    }
    acc = acc * 10 + (c - 48)
  }
  Some(acc)
}

///|
fn is_leap_year(y : Int) -> Bool {
  (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
}

///|
fn days_in_month(y : Int, m : Int) -> Int {
  match m {
    1 | 3 | 5 | 7 | 8 | 10 | 12 => 31
    4 | 6 | 9 | 11 => 30
    2 => if is_leap_year(y) { 29 } else { 28 }
    _ => 0
  }
}

///|
fn is_valid_iso_date(s : String) -> Bool {
  let chars = s.to_array()
  if chars.length() != 10 {
    return false
  }
  if chars[4] != '-' || chars[7] != '-' {
    return false
  }
  let y = match parse_digits_slice(chars, 0, 4) {
    Some(v) => v
    None => return false
  }
  let m = match parse_digits_slice(chars, 5, 2) {
    Some(v) => v
    None => return false
  }
  let d = match parse_digits_slice(chars, 8, 2) {
    Some(v) => v
    None => return false
  }
  if y < 2005 || m < 1 || m > 12 {
    return false
  }
  let max_d = days_in_month(y, m)
  d >= 1 && d <= max_d
}

///|
fn is_valid_bearer_token(tok : String) -> Bool {
  if tok.is_empty() {
    return false
  }
  for ch in tok {
    let c = ch.to_int()
    // Disallow whitespace, control characters, and non-ASCII to prevent header injection
    if c <= 32 || c >= 127 {
      return false
    }
  }
  true
}

///|
/// Strip ANSI/terminal escape sequences (CSI/OSC/bare ESC), C0/C1 control chars
/// (keeping '\t' and '\n'), Bidi override/isolate chars, and Unicode Tag chars
/// (U+E0000..U+E007F) from untrusted external content before emitting to stdout.
pub fn sanitize_untrusted_text(s : String) -> String {
  let chars = s.to_array()
  let n = chars.length()
  let buf = StringBuilder()
  let mut i = 0
  while i < n {
    let ch = chars[i]
    let c = ch.to_int()
    if c == 0x1B {
      if i + 1 < n {
        let next = chars[i + 1].to_int()
        if next == 0x5B {
          i += 2
          while i < n {
            let b = chars[i].to_int()
            i += 1
            if b >= 0x40 && b <= 0x7E {
              break
            }
          }
          continue
        } else if next == 0x5D {
          i += 2
          while i < n {
            let b = chars[i].to_int()
            if b == 0x07 {
              i += 1
              break
            }
            if b == 0x1B && i + 1 < n && chars[i + 1].to_int() == 0x5C {
              i += 2
              break
            }
            i += 1
          }
          continue
        }
      }
      i += 1
      continue
    }
    if ch == '\r' {
      i += 1
      continue
    }
    if ch == '\t' || ch == '\n' {
      buf.write_char(ch)
      i += 1
      continue
    }
    let is_ctl = c < 0x20 || (c >= 0x7F && c <= 0x9F)
    let is_bidi = c == 0x061C ||
      c == 0x200E ||
      c == 0x200F ||
      (c >= 0x202A && c <= 0x202E) ||
      (c >= 0x2066 && c <= 0x2069)
    let is_tag = c >= 0xE0000 && c <= 0xE007F
    if !is_ctl && !is_bidi && !is_tag {
      buf.write_char(ch)
    }
    i += 1
  }
  buf.to_string()
}

///|
fn sanitize_err_snippet(s : String) -> String {
  let buf = StringBuilder()
  let mut count = 0
  for ch in s {
    if count >= 200 {
      buf.write_string("...")
      break
    }
    let c = ch.to_int()
    if ch == '\n' || ch == '\r' || ch == '\t' {
      buf.write_char(' ')
    } else if c >= 32 {
      buf.write_char(ch)
    }
    count += 1
  }
  buf.to_string()
}

///|
fn fetch_watch_info(video_id : String) -> Result[@parse.VideoInfo, String] {
  let url = "https://www.youtube.com/watch?v=\{video_id}&hl=en"
  let resp = @net.http_get(url, headers=[
    "Accept-Language: ja,en-US;q=0.9,en;q=0.8",
  ])
  if resp.status >= 200 && resp.status < 300 {
    match @parse.parse_watch_html(resp.body, video_id) {
      Some(info) => return Ok(info)
      None => ()
    }
  }
  // Fallback to official public oEmbed endpoint
  let watch_enc = @net.url_encode("https://www.youtube.com/watch?v=\{video_id}")
  let oembed_url = "https://www.youtube.com/oembed?url=\{watch_enc}&format=json"
  let oresp = @net.http_get(oembed_url)
  if oresp.status >= 200 && oresp.status < 300 {
    match @parse.parse_oembed_json(oresp.body, video_id) {
      Some(info) => return Ok(info)
      None => ()
    }
  }
  Err(
    "error: failed to fetch metadata for video \{video_id} (http=\{resp.status})\n",
  )
}

///|
fn fetch_video_via_data_api(
  video_id : String,
  api_key : String,
) -> Result[@parse.VideoInfo, String] {
  let key_enc = @net.url_encode(api_key)
  let url = "https://www.googleapis.com/youtube/v3/videos?part=snippet,statistics,contentDetails&id=\{video_id}&key=\{key_enc}"
  let resp = @net.http_get(url)
  if resp.status < 200 || resp.status >= 300 {
    return Err("error: YouTube Data API request failed (http=\{resp.status})\n")
  }
  match @parse.parse_data_api_video(resp.body) {
    Some(info) => Ok(info)
    None =>
      Err("error: video not found in YouTube Data API response: \{video_id}\n")
  }
}

///|
fn run_video(args : Array[String]) -> (Int, String) {
  let positional : Array[String] = []
  let mut max_desc = 2000
  let mut force_api = false
  let mut end_of_flags = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if end_of_flags {
      positional.push(a)
      i += 1
      continue
    }
    match a {
      "-h" | "--help" => return (0, usage_text())
      "--" => end_of_flags = true
      "--api" => force_api = true
      "--max-desc" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-desc requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_desc = v
          None => return (2, "error: invalid --max-desc value: \{args[i]}\n")
        }
      }
      _ =>
        // Valid 11-char video IDs may begin with '-' (e.g. `-AbCdEfGhIj`)
        if a.has_prefix("-") && !@urlid.is_valid_video_id(a) {
          return (2, "error: unknown flag for video: \{a}\n")
        } else {
          positional.push(a)
        }
    }
    i += 1
  }

  if positional.length() != 1 {
    return (2, "error: video requires exactly one <url|id>\n")
  }
  let video_id = match @urlid.parse_video_id(positional[0]) {
    Some(id) => id
    None => return (2, "error: invalid YouTube video URL or ID\n")
  }

  let api_key = match @env.get_env_var("YOUTUBE_API_KEY") {
    Some(k) => k
    None => ""
  }
  if force_api && api_key.is_empty() {
    return (2, "error: --api requires YOUTUBE_API_KEY environment variable\n")
  }

  let res = if !api_key.is_empty() {
    match fetch_video_via_data_api(video_id, api_key) {
      Ok(info) => Ok(info)
      Err(e) => if force_api { Err(e) } else { fetch_watch_info(video_id) }
    }
  } else {
    fetch_watch_info(video_id)
  }

  match res {
    Ok(info) => (0, @parse.format_video_info(info, max_desc~))
    Err(msg) => (1, msg)
  }
}

///|
fn run_transcript(args : Array[String]) -> (Int, String) {
  let positional : Array[String] = []
  let mut preferred_langs : Array[String] = ["ja", "en"]
  let mut plain = false
  let mut list_langs = false
  let mut max_chars = 0
  let mut local_file = ""
  let mut end_of_flags = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if end_of_flags {
      positional.push(a)
      i += 1
      continue
    }
    match a {
      "-h" | "--help" => return (0, usage_text())
      "--" => end_of_flags = true
      "--plain" => plain = true
      "--list-langs" => list_langs = true
      "--file" | "-f" => {
        if i + 1 >= args.length() {
          return (2, "error: --file requires a path to a timedtext XML file\n")
        }
        i += 1
        local_file = args[i]
      }
      "--lang" | "-l" => {
        if i + 1 >= args.length() {
          return (2, "error: --lang requires comma-separated language codes\n")
        }
        i += 1
        let parsed = split_csv(args[i])
        if parsed.is_empty() {
          return (2, "error: --lang value cannot be empty\n")
        }
        preferred_langs = parsed
      }
      "--max-chars" => {
        if i + 1 >= args.length() {
          return (2, "error: --max-chars requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => max_chars = v
          None => return (2, "error: invalid --max-chars value: \{args[i]}\n")
        }
      }
      _ =>
        if a.has_prefix("-") && !@urlid.is_valid_video_id(a) {
          return (2, "error: unknown flag for transcript: \{a}\n")
        } else {
          positional.push(a)
        }
    }
    i += 1
  }

  if !local_file.is_empty() {
    let xml = match @net.read_file_to_string(local_file) {
      Some(s) => s
      None => return (1, "error: cannot read transcript file: \{local_file}\n")
    }
    let cues = @parse.parse_transcript_xml(xml)
    if cues.is_empty() {
      return (1, "error: transcript XML contained 0 cues: \{local_file}\n")
    }
    let label = if positional.is_empty() { local_file } else { positional[0] }
    let track : @parse.CaptionTrack = {
      lang_code: if preferred_langs.is_empty() {
        "local"
      } else {
        preferred_langs[0]
      },
      name: local_file,
      base_url: "",
      is_auto: false,
    }
    return (0, @parse.format_transcript(label, track, cues, plain~, max_chars~))
  }

  if positional.length() != 1 {
    return (
      2, "error: transcript requires exactly one <url|id> (or --file <path>)\n",
    )
  }
  let video_id = match @urlid.parse_video_id(positional[0]) {
    Some(id) => id
    None => return (2, "error: invalid YouTube video URL or ID\n")
  }

  let info = match fetch_watch_info(video_id) {
    Ok(v) => v
    Err(msg) => return (1, msg)
  }

  if info.captions.is_empty() {
    return (
      1,
      "error: no public caption tracks available for video \{video_id}\n",
    )
  }

  if list_langs {
    let buf = StringBuilder()
    buf.write_string(
      "# YT-CAPTIONS id:\{video_id} tracks:\{info.captions.length()}\n",
    )
    buf.write_string("lang\tkind\tname\n")
    for t in info.captions {
      let kind = if t.is_auto { "asr" } else { "manual" }
      buf.write_string("\{t.lang_code}\t\{kind}\t\{t.name}\n")
    }
    return (0, buf.to_string())
  }

  let track = match
    @parse.select_caption_track(info.captions, preferred_langs) {
    Some(t) => t
    None => return (1, "error: no matching caption track for \{video_id}\n")
  }
  if !@urlid.is_allowed_youtube_url(track.base_url) {
    return (
      1,
      "error: caption track URL rejected (must be an approved https YouTube host) for \{video_id}\n",
    )
  }

  let resp = @net.http_get(track.base_url)
  if resp.status == 200 && resp.body.is_empty() {
    return (
      1,
      "error: YouTube returned an empty timedtext body for \{video_id} (unauthenticated timedtext is restricted on this video). Use --list-langs to inspect tracks, or parse a downloaded XML file via --file <path>.\n",
    )
  }
  if resp.status < 200 || resp.status >= 300 || resp.body.is_empty() {
    return (
      1,
      "error: failed to fetch caption track (http=\{resp.status}) for \{video_id}\n",
    )
  }
  let cues = @parse.parse_transcript_xml(resp.body)
  if cues.is_empty() {
    return (1, "error: caption track XML contained 0 cues for \{video_id}\n")
  }
  (0, @parse.format_transcript(video_id, track, cues, plain~, max_chars~))
}

///|
fn resolve_channel_id(cref : @urlid.ChannelRef) -> Result[String, String] {
  match cref {
    @urlid.ChannelRef::ChannelId(id) => Ok(id)
    @urlid.ChannelRef::Handle(handle) => {
      // Try official Data API v3 first if YOUTUBE_API_KEY is available
      match @env.get_env_var("YOUTUBE_API_KEY") {
        Some(api_key) =>
          if !api_key.is_empty() {
            let h_enc = @net.url_encode(handle)
            let k_enc = @net.url_encode(api_key)
            let api_url = "https://www.googleapis.com/youtube/v3/channels?part=id&forHandle=\{h_enc}&key=\{k_enc}"
            let r = @net.http_get(api_url)
            if r.status >= 200 && r.status < 300 {
              match @parse.parse_data_api_channel_id(r.body) {
                Some(id) => return Ok(id)
                None => ()
              }
            }
          }
        None => ()
      }
      let h_enc = @net.url_encode(handle)
      let page_url = "https://www.youtube.com/@\{h_enc}"
      let resp = @net.http_get(page_url, follow_redirects=true)
      if resp.status >= 200 && resp.status < 300 {
        match @parse.extract_channel_id_from_html(resp.body) {
          Some(id) => return Ok(id)
          None => ()
        }
      }
      Err(
        "error: could not resolve channel ID for @\{handle} (http=\{resp.status})\n",
      )
    }
    @urlid.ChannelRef::CustomUrl(u) => {
      if !@urlid.is_allowed_youtube_url(u) {
        return Err("error: rejected non-YouTube channel URL\n")
      }
      let resp = @net.http_get(u, follow_redirects=true)
      if resp.status >= 200 && resp.status < 300 {
        match @parse.extract_channel_id_from_html(resp.body) {
          Some(id) => return Ok(id)
          None => ()
        }
      }
      Err(
        "error: could not resolve channel ID from YouTube channel URL (http=\{resp.status})\n",
      )
    }
  }
}

///|
fn run_channel(args : Array[String]) -> (Int, String) {
  let positional : Array[String] = []
  let mut limit = 15
  let mut shorts_only = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    match a {
      "-h" | "--help" => return (0, usage_text())
      "--shorts" => shorts_only = true
      "--limit" | "-n" => {
        if i + 1 >= args.length() {
          return (2, "error: --limit requires a non-negative integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) => limit = v
          None => return (2, "error: invalid --limit value: \{args[i]}\n")
        }
      }
      _ =>
        if a.has_prefix("-") {
          return (2, "error: unknown flag for channel: \{a}\n")
        } else {
          positional.push(a)
        }
    }
    i += 1
  }

  if positional.length() != 1 {
    return (2, "error: channel requires exactly one <UC...|@handle|url>\n")
  }
  let cref = match @urlid.parse_channel_ref(positional[0]) {
    Some(r) => r
    None =>
      return (
        2, "error: invalid YouTube channel reference (expected UC..., @handle, or https://www.youtube.com/... URL)\n",
      )
  }
  let channel_id = match resolve_channel_id(cref) {
    Ok(id) => id
    Err(msg) => return (1, msg)
  }

  let feed_url = "https://www.youtube.com/feeds/videos.xml?channel_id=\{channel_id}"
  let resp = @net.http_get(feed_url)
  if resp.status < 200 || resp.status >= 300 {
    return (
      1,
      "error: failed to fetch channel Atom feed for \{channel_id} (http=\{resp.status})\n",
    )
  }
  match @parse.parse_channel_feed_xml(resp.body) {
    Some(feed) => (0, @parse.format_channel_feed(feed, limit~, shorts_only~))
    None =>
      (1, "error: failed to parse channel Atom feed XML for \{channel_id}\n")
  }
}

///|
/// Parse and validate an OAuth bearer token supplied via `--token-stdin` or `YOUTUBE_ACCESS_TOKEN`.
/// Accepts either a raw token (trimmed of leading/trailing ASCII whitespace) or a JSON object
/// containing `{"access_token":"..."}`, and rejects embedded whitespace/control characters.
pub fn parse_oauth_token_input(raw : String) -> String? {
  let trimmed = raw.trim().to_owned()
  if trimmed.is_empty() {
    return None
  }
  let candidate = if trimmed.has_prefix("{") {
    match @parse.parse_token_file_json(trimmed) {
      Some(t) => t
      None => return None
    }
  } else {
    trimmed
  }
  if is_valid_bearer_token(candidate) {
    Some(candidate)
  } else {
    None
  }
}

///|
fn load_oauth_token(token_from_stdin : Bool) -> String? {
  if token_from_stdin {
    match @net.read_stdin_secret() {
      Some(txt) => return parse_oauth_token_input(txt)
      None => return None
    }
  }
  match @env.get_env_var("YOUTUBE_ACCESS_TOKEN") {
    Some(t) => if is_valid_bearer_token(t) { Some(t) } else { None }
    None => None
  }
}

///|
fn run_analytics(args : Array[String]) -> (Int, String) {
  let positional : Array[String] = []
  let mut days = 28
  let mut start_date = ""
  let mut end_date = ""
  let mut metrics = "views,estimatedMinutesWatched,averageViewDuration,averageViewPercentage,likes,subscribersGained"
  let mut dimensions = "day"
  let mut token_from_stdin = false
  let mut end_of_flags = false

  let mut i = 0
  while i < args.length() {
    let a = args[i]
    if end_of_flags {
      positional.push(a)
      i += 1
      continue
    }
    match a {
      "-h" | "--help" => return (0, usage_text())
      "--" => end_of_flags = true
      "--days" => {
        if i + 1 >= args.length() {
          return (2, "error: --days requires a positive integer\n")
        }
        i += 1
        match parse_nonneg_int(args[i]) {
          Some(v) =>
            if v <= 0 {
              return (2, "error: --days must be > 0\n")
            } else {
              days = v
            }
          None => return (2, "error: invalid --days value: \{args[i]}\n")
        }
      }
      "--start" => {
        if i + 1 >= args.length() {
          return (2, "error: --start requires YYYY-MM-DD\n")
        }
        i += 1
        if !is_valid_iso_date(args[i]) {
          return (
            2,
            "error: invalid --start calendar date (expected YYYY-MM-DD): \{args[i]}\n",
          )
        }
        start_date = args[i]
      }
      "--end" => {
        if i + 1 >= args.length() {
          return (2, "error: --end requires YYYY-MM-DD\n")
        }
        i += 1
        if !is_valid_iso_date(args[i]) {
          return (
            2,
            "error: invalid --end calendar date (expected YYYY-MM-DD): \{args[i]}\n",
          )
        }
        end_date = args[i]
      }
      "--metrics" => {
        if i + 1 >= args.length() {
          return (2, "error: --metrics requires comma-separated metric names\n")
        }
        i += 1
        metrics = args[i]
      }
      "--dimensions" => {
        if i + 1 >= args.length() {
          return (
            2, "error: --dimensions requires comma-separated dimension names\n",
          )
        }
        i += 1
        dimensions = args[i]
      }
      "--token-stdin" => token_from_stdin = true
      "--token-file" =>
        return (
          2, "error: --token-file is not supported (avoid storing plaintext OAuth tokens on disk).\nPipe a short-lived yt-analytics.readonly token via --token-stdin or inject ephemeral YOUTUBE_ACCESS_TOKEN at runtime.\n",
        )
      _ =>
        if a.has_prefix("-") && !@urlid.is_valid_video_id(a) {
          return (2, "error: unknown flag for analytics: \{a}\n")
        } else {
          positional.push(a)
        }
    }
    i += 1
  }

  if positional.length() > 1 {
    return (
      2, "error: analytics accepts at most one target ('channel' or video URL/ID)\n",
    )
  }
  let target = if positional.is_empty() { "channel" } else { positional[0] }

  let eff_end = if end_date.is_empty() {
    @net.utc_date_days_ago(1)
  } else {
    end_date
  }
  let eff_start = if start_date.is_empty() {
    @net.utc_date_days_ago(days)
  } else {
    start_date
  }
  if eff_start > eff_end {
    return (
      2,
      "error: --start (\{eff_start}) must be on or before --end (\{eff_end})\n",
    )
  }

  let token = match load_oauth_token(token_from_stdin) {
    Some(t) => t
    None =>
      return (
        2, "error: YouTube Analytics API requires a valid OAuth access token (scope: https://www.googleapis.com/auth/yt-analytics.readonly).\nPass a short-lived token via --token-stdin (e.g. from Keychain or `op read`) or ephemeral runtime-injected YOUTUBE_ACCESS_TOKEN.\n",
      )
  }

  let ids_enc = @net.url_encode("channel==MINE")
  let m_enc = @net.url_encode(metrics)
  let d_enc = @net.url_encode(dimensions)
  let mut url = "https://youtubeanalytics.googleapis.com/v2/reports?ids=\{ids_enc}&startDate=\{eff_start}&endDate=\{eff_end}&metrics=\{m_enc}"
  if !dimensions.is_empty() {
    url = "\{url}&dimensions=\{d_enc}"
  }
  let mut target_label = "channel==MINE"
  if target != "channel" && target != "mine" {
    match @urlid.parse_video_id(target) {
      Some(vid) => {
        let filt_enc = @net.url_encode("video==\{vid}")
        url = "\{url}&filters=\{filt_enc}"
        target_label = "video==\{vid}"
      }
      None =>
        return (
          2, "error: analytics target must be 'channel' or a valid YouTube video URL/ID\n",
        )
    }
  }

  let resp = @net.http_get(url, headers=["Authorization: Bearer \{token}"])
  if resp.status < 0 {
    return (
      1,
      "error: YouTube Analytics API transport failure (code=\{resp.status})\n",
    )
  }
  match
    @parse.format_analytics_report(resp.body, target_label, eff_start, eff_end) {
    Ok(report) => (0, report)
    Err(err_msg) => {
      let clean = sanitize_err_snippet(err_msg)
      (1, "error: YouTube Analytics API (http=\{resp.status}): \{clean}\n")
    }
  }
}

///|
/// Execute CLI with `args` (excluding argv[0]).
/// Returns `(exit_code, output_text)`.
pub fn run_cli(args : Array[String]) -> (Int, String) {
  if args.is_empty() {
    return (0, usage_text())
  }
  let cmd = args[0]
  let rest : Array[String] = []
  for i = 1; i < args.length(); i = i + 1 {
    rest.push(args[i])
  }
  let (code, output) = match cmd {
    "video" | "v" => run_video(rest)
    "transcript" | "tr" | "sub" => run_transcript(rest)
    "channel" | "ch" => run_channel(rest)
    "analytics" | "an" => run_analytics(rest)
    "version" | "--version" | "-V" => (0, "ytctx \{version}\n")
    "help" | "--help" | "-h" => (0, usage_text())
    _ =>
      // Auto-dispatch if first arg is a YouTube video URL/ID or channel handle/UC ID
      match @urlid.parse_video_id(cmd) {
        Some(_) => run_video(args)
        None =>
          match @urlid.parse_channel_ref(cmd) {
            Some(_) => run_channel(args)
            None => (2, "error: unknown subcommand '\{cmd}'\n\n" + usage_text())
          }
      }
  }
  (code, sanitize_untrusted_text(output))
}
