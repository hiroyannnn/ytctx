///|
pub(all) struct CaptionTrack {
  lang_code : String
  name : String
  base_url : String
  is_auto : Bool
} derive(Eq, Debug)

///|
pub(all) struct Chapter {
  timestamp : String
  title : String
} derive(Eq, Debug)

///|
pub(all) struct VideoInfo {
  video_id : String
  title : String
  channel : String
  channel_id : String
  publish_date : String
  duration_sec : Int
  views : String
  likes : String
  is_live : Bool
  is_short : Bool
  keywords : Array[String]
  description : String
  chapters : Array[Chapter]
  captions : Array[CaptionTrack]
} derive(Eq, Debug)

///|
fn json_object_prefix(s : StringView) -> String? {
  guard s.has_prefix("{") else { return None }
  let mut depth = 0
  let mut quoted = false
  let mut escaped = false
  let mut end = 0
  for ch in s {
    end += ch.utf16_len()
    if escaped {
      escaped = false
    } else if quoted && ch == '\\' {
      escaped = true
    } else if ch == '"' {
      quoted = !quoted
    } else if !quoted {
      if ch == '{' {
        depth += 1
      } else if ch == '}' {
        depth -= 1
        if depth == 0 {
          return Some(s[:end].to_owned())
        }
      }
    }
  }
  None
}

///|
pub fn extract_json_after_marker(html : String, marker : String) -> String? {
  guard !marker.is_empty() else { return None }
  let mut tail = html[:]
  while tail.find(marker) is Some(pos) {
    tail = tail[pos + marker.length():].trim_start()
    if tail.has_prefix("=") || tail.has_prefix(":") {
      tail = tail[1:].trim_start()
    }
    if tail.has_prefix("{") {
      return json_object_prefix(tail)
    }
  }
  None
}

///|
fn youtube_text(value : Json) -> String {
  match value {
    String(s) | { "simpleText": String(s), .. } => s
    { "runs": Array(runs), .. } =>
      runs.map(run => string_field(run, "text")).join("")
    _ => ""
  }
}

///|
fn caption_tracks(player : Json) -> Array[CaptionTrack] {
  guard player
    is {
      "captions": {
        "playerCaptionsTracklistRenderer": {
          "captionTracks": Array(tracks),
          ..
        },
        ..
      },
      ..
    } else {
    return []
  }
  let out : Array[CaptionTrack] = []
  for track in tracks {
    let lang_code = string_field(track, "languageCode")
    let base_url = string_field(track, "baseUrl")
    if !lang_code.is_blank() && !base_url.is_blank() {
      let name = first_nonempty(youtube_text(field(track, "name")), lang_code)
      out.push({
        lang_code,
        name,
        base_url,
        is_auto: string_field(track, "kind") == "asr",
      })
    }
  }
  out
}

///|
fn watch_info(player : Json, fallback_id : String) -> VideoInfo? {
  let details = field(player, "videoDetails")
  let micro = field(field(player, "microformat"), "playerMicroformatRenderer")
  let title = first_nonempty(
    string_field(details, "title"),
    youtube_text(field(micro, "title")),
  )
  guard !title.is_blank() else { return None }
  let video_id = first_nonempty(string_field(details, "videoId"), fallback_id)
  let description = first_nonempty(
    string_field(details, "shortDescription"),
    youtube_text(field(micro, "description")),
  )
  let published = first_nonempty(
    string_field(micro, "publishDate"),
    string_field(micro, "uploadDate"),
  )
  let duration = first_nonempty(
    count_field(details, "lengthSeconds"),
    count_field(micro, "lengthSeconds"),
  )
  Some({
    video_id,
    title,
    channel: first_nonempty(
      string_field(details, "author"),
      string_field(micro, "ownerChannelName"),
    ),
    channel_id: first_nonempty(
      string_field(details, "channelId"),
      string_field(micro, "externalChannelId"),
    ),
    publish_date: date_part(published),
    duration_sec: nonnegative(duration).unwrap_or(0),
    views: first_nonempty(
      count_field(details, "viewCount"),
      count_field(micro, "viewCount"),
    ),
    likes: first_nonempty(
      count_field(details, "likeCount"),
      count_field(micro, "likeCount"),
    ),
    is_live: field(details, "isLiveContent") is True ||
    field(details, "isLive") is True ||
    field(field(micro, "liveBroadcastDetails"), "isLiveNow") is True,
    is_short: field(details, "isShort") is True ||
    field(details, "isShorts") is True ||
    field(micro, "isShort") is True ||
    is_short_link(string_field(micro, "canonicalUrl"), video_id),
    keywords: string_list(field(details, "keywords")),
    description,
    chapters: parse_chapters_from_description(description),
    captions: caption_tracks(player),
  })
}

///|
pub fn parse_watch_html(html : String, fallback_id : String) -> VideoInfo? {
  let marker = "ytInitialPlayerResponse"
  let mut rest = html[:]
  while rest.find(marker) is Some(pos) {
    let embedded = in_identifier(rest, pos)
    rest = rest[pos + marker.length():].trim_start()
    if embedded {
      continue
    }
    if rest.has_prefix("\"]") || rest.has_prefix("']") {
      rest = rest[2:].trim_start()
    } else if rest.has_prefix("\"") {
      rest = rest[1:].trim_start()
    }
    if !rest.has_prefix("=") && !rest.has_prefix(":") {
      continue
    }
    rest = rest[1:].trim_start()
    if json_object_prefix(rest) is Some(obj) {
      if parse_json(obj) is Some(player) &&
        watch_info(player, fallback_id) is Some(info) {
        return Some(info)
      }
      rest = rest[obj.length():]
    }
  }
  None
}

///|
pub fn parse_oembed_json(json_text : String, video_id : String) -> VideoInfo? {
  guard parse_json(json_text) is Some(data) else { return None }
  let title = string_field(data, "title")
  guard !title.is_blank() else { return None }
  let author_url = string_field(data, "author_url")
  Some({
    video_id,
    title,
    channel: string_field(data, "author_name"),
    channel_id: extract_channel_id_from_html(author_url).unwrap_or(""),
    publish_date: "",
    duration_sec: 0,
    views: "",
    likes: "",
    is_live: false,
    is_short: false,
    keywords: [],
    description: "",
    chapters: [],
    captions: [],
  })
}

///|
fn valid_timestamp(stamp : StringView) -> Bool {
  let fields = stamp.split(":").to_array()
  guard fields.length() == 2 || fields.length() == 3 else { return false }
  for i, part in fields {
    guard nonnegative(part) is Some(n) else { return false }
    if i > 0 && (part.length() != 2 || n >= 60) {
      return false
    }
  }
  true
}

///|
pub fn parse_chapters_from_description(desc : String) -> Array[Chapter] {
  let chapters : Array[Chapter] = []
  for raw in desc.split("\n") {
    let line = raw.trim()
    let bracket = line.has_prefix("[")
    let part = if bracket { line[1:] } else { line }
    guard part.find_by(c => !c.is_ascii_digit() && c != ':') is Some(end) else {
      continue
    }
    let stamp = part[:end]
    let tail = part[end:]
    guard valid_timestamp(stamp) else { continue }
    if bracket && !tail.has_prefix("]") {
      continue
    }
    if !bracket &&
      !tail.has_prefix("-") &&
      !tail.has_prefix("–") &&
      !tail.has_prefix("—") &&
      !(tail.get_char(0) is Some(c) && c.is_whitespace()) {
      continue
    }
    let title = (if bracket { tail[1:] } else { tail }).trim_start(
      chars=" \t-–—　",
    )
    if !title.is_empty() {
      chapters.push({ timestamp: stamp.to_owned(), title: title.to_owned(), })
    }
  }
  chapters
}

///|
pub fn format_video_info(info : VideoInfo, max_desc? : Int = 2000) -> String {
  let buf = StringBuilder()
  buf.write_string("# YT-VIDEO \{tsv_cell(info.video_id)}\n")
  buf.write_string("title\t\{tsv_cell(info.title)}\n")
  buf.write_string(
    "channel\t\{tsv_cell(info.channel)}\nchannel_id\t\{tsv_cell(info.channel_id)}\n",
  )
  buf.write_string(
    "published\t\{tsv_cell(info.publish_date)}\nduration_sec\t\{info.duration_sec}\n",
  )
  buf.write_string(
    "views\t\{tsv_cell(info.views)}\nlikes\t\{tsv_cell(info.likes)}\n",
  )
  buf.write_string("is_live\t\{info.is_live}\nis_short\t\{info.is_short}\n")
  if !info.keywords.is_empty() {
    let kw_json = Json::array(info.keywords.map(fn(s) { Json::string(s) })).stringify()
    buf.write_string("keywords\t\{kw_json}\n")
  }
  if !info.captions.is_empty() {
    let manual : Array[String] = []
    let asr : Array[String] = []
    for track in info.captions {
      let code = tsv_cell(track.lang_code)
      if track.is_auto {
        asr.push(code)
      } else {
        manual.push(code)
      }
    }
    let cbuf = StringBuilder()
    if !manual.is_empty() {
      cbuf.write_string("manual:")
      for i = 0; i < manual.length(); i = i + 1 {
        if i > 0 {
          cbuf.write_char(',')
        }
        cbuf.write_string(manual[i])
      }
    }
    if !asr.is_empty() {
      if !manual.is_empty() {
        cbuf.write_string(" | ")
      }
      cbuf.write_string("asr:")
      let cap = if asr.length() > 8 { 8 } else { asr.length() }
      for i = 0; i < cap; i = i + 1 {
        if i > 0 {
          cbuf.write_char(',')
        }
        cbuf.write_string(asr[i])
      }
      if asr.length() > cap {
        cbuf.write_string(",+\{asr.length() - cap}")
      }
    }
    buf.write_string(
      "captions\t\{cbuf.to_string()} (\{info.captions.length()} tracks)\n",
    )
  }
  if !info.chapters.is_empty() {
    buf.write_string("## Chapters\n")
    for ch in info.chapters {
      buf.write_string("\{tsv_cell(ch.timestamp)}\t\{tsv_cell(ch.title)}\n")
    }
  }
  if !info.description.is_empty() {
    buf.write_string("## Description\n")
    if max_desc > 0 &&
      info.description.offset_of_nth_char(max_desc) is Some(end) {
      buf.write_view(info.description[:end])
      buf.write_string(
        "\n# truncated: \{max_desc}/\{info.description.char_length()} chars\n",
      )
    } else {
      buf.write_string(info.description)
      if !info.description.has_suffix("\n") {
        buf.write_char('\n')
      }
    }
  }
  buf.to_string()
}
