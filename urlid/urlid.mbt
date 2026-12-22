///|
pub(all) enum ChannelRef {
  ChannelId(String) // UC... (24 chars)
  Handle(String) // without leading '@'
  CustomUrl(String) // validated https YouTube channel URL only
} derive(Eq, Debug)

///|
fn ascii_lower(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    let c = ch.to_int()
    if c >= 65 && c <= 90 {
      buf.write_char((c + 32).unsafe_to_char())
    } else {
      buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn is_video_id_char(ch : Char) -> Bool {
  let c = ch.to_int()
  (c >= 65 && c <= 90) ||
  (c >= 97 && c <= 122) ||
  (c >= 48 && c <= 57) ||
  ch == '-' ||
  ch == '_'
}

///|
/// Return true if `s` is a valid 11-character YouTube video ID.
pub fn is_valid_video_id(s : String) -> Bool {
  let chars = s.to_array()
  if chars.length() != 11 {
    return false
  }
  for ch in chars {
    if !is_video_id_char(ch) {
      return false
    }
  }
  true
}

///|
fn trim_spaces(s : String) -> String {
  let chars = s.to_array()
  let mut start = 0
  let mut end = chars.length()
  while start < end &&
        (
          chars[start] == ' ' ||
          chars[start] == '\t' ||
          chars[start] == '\n' ||
          chars[start] == '\r'
        ) {
    start += 1
  }
  while end > start &&
        (
          chars[end - 1] == ' ' ||
          chars[end - 1] == '\t' ||
          chars[end - 1] == '\n' ||
          chars[end - 1] == '\r'
        ) {
    end -= 1
  }
  let buf = StringBuilder()
  for i = start; i < end; i = i + 1 {
    buf.write_char(chars[i])
  }
  buf.to_string()
}

///|
fn extract_https_host(url : String) -> String? {
  if !url.has_prefix("https://") {
    return None
  }
  let chars = url.to_array()
  let buf = StringBuilder()
  for i = 8; i < chars.length(); i = i + 1 {
    let ch = chars[i]
    if ch == '/' || ch == '?' || ch == '#' {
      break
    }
    if ch == '@' || ch == '\\' || ch.to_int() <= 32 {
      return None
    }
    buf.write_char(ch)
  }
  let raw = ascii_lower(buf.to_string())
  let host = if raw.has_suffix(":443") {
    let rchars = raw.to_array()
    let hb = StringBuilder()
    for i = 0; i < rchars.length() - 4; i = i + 1 {
      hb.write_char(rchars[i])
    }
    hb.to_string()
  } else {
    raw
  }
  if host.is_empty() {
    None
  } else {
    Some(host)
  }
}

///|
/// Return true iff `url` is an HTTPS URL pointing strictly to an approved YouTube host.
/// Prevents SSRF via arbitrary `file://`, `http://`, or third-party URLs.
pub fn is_allowed_youtube_url(url : String) -> Bool {
  match extract_https_host(url) {
    Some(h) =>
      h == "www.youtube.com" ||
      h == "youtube.com" ||
      h == "m.youtube.com" ||
      h == "music.youtube.com" ||
      h == "youtu.be" ||
      h == "studio.youtube.com"
    None => false
  }
}

///|
fn is_youtube_http_or_https(url : String) -> Bool {
  let normalized = if url.has_prefix("http://") {
    let chars = url.to_array()
    let b = StringBuilder()
    b.write_string("https://")
    for i = 7; i < chars.length(); i = i + 1 {
      b.write_char(chars[i])
    }
    b.to_string()
  } else {
    url
  }
  is_allowed_youtube_url(normalized)
}

///|
fn strip_fragment(s : String) -> String {
  let buf = StringBuilder()
  for ch in s {
    if ch == '#' {
      break
    }
    buf.write_char(ch)
  }
  buf.to_string()
}

///|
fn take_until_delim(chars : Array[Char], start : Int) -> String {
  let buf = StringBuilder()
  let mut i = start
  while i < chars.length() {
    let ch = chars[i]
    if ch == '?' || ch == '&' || ch == '#' || ch == '/' {
      break
    }
    buf.write_char(ch)
    i += 1
  }
  buf.to_string()
}

///|
fn find_substring(haystack : Array[Char], needle : Array[Char]) -> Int {
  if needle.is_empty() || needle.length() > haystack.length() {
    return -1
  }
  let limit = haystack.length() - needle.length()
  for i = 0; i <= limit; i = i + 1 {
    let mut ok = true
    for j = 0; j < needle.length(); j = j + 1 {
      if haystack[i + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      return i
    }
  }
  -1
}

///|
/// Extract an 11-character YouTube video ID from a raw ID or approved YouTube URL.
pub fn parse_video_id(input : String) -> String? {
  let s = trim_spaces(input)
  if is_valid_video_id(s) {
    return Some(s)
  }
  if !is_youtube_http_or_https(s) {
    return None
  }
  let no_frag = strip_fragment(s)
  let chars = no_frag.to_array()

  // Check query params: ?v= or &v=
  let q_patterns = ["?v=", "&v="]
  for pat in q_patterns {
    let pat_chars = pat.to_array()
    let idx = find_substring(chars, pat_chars)
    if idx >= 0 {
      let cand = take_until_delim(chars, idx + pat_chars.length())
      if is_valid_video_id(cand) {
        return Some(cand)
      }
    }
  }

  // Check path segments: youtu.be/, /shorts/, /embed/, /live/, /video/
  let p_patterns = ["youtu.be/", "/shorts/", "/embed/", "/live/", "/video/"]
  for pat in p_patterns {
    let pat_chars = pat.to_array()
    let idx = find_substring(chars, pat_chars)
    if idx >= 0 {
      let cand = take_until_delim(chars, idx + pat_chars.length())
      if is_valid_video_id(cand) {
        return Some(cand)
      }
    }
  }

  None
}

///|
/// Return true if `s` looks like a canonical `UC...` YouTube channel ID (24 chars).
pub fn is_valid_channel_id(s : String) -> Bool {
  if !s.has_prefix("UC") {
    return false
  }
  let chars = s.to_array()
  if chars.length() != 24 {
    return false
  }
  for ch in chars {
    if !is_video_id_char(ch) {
      return false
    }
  }
  true
}

///|
/// Parse a channel ID, `@handle`, or approved HTTPS YouTube channel URL into a normalized `ChannelRef`.
pub fn parse_channel_ref(input : String) -> ChannelRef? {
  let s = trim_spaces(input)
  if s.is_empty() {
    return None
  }
  if is_valid_channel_id(s) {
    return Some(ChannelRef::ChannelId(s))
  }
  if s.has_prefix("@") {
    let chars = s.to_array()
    let h = take_until_delim(chars, 1)
    if !h.is_empty() {
      return Some(ChannelRef::Handle(h))
    }
    return None
  }
  if !is_allowed_youtube_url(s) {
    return None
  }
  let no_frag = strip_fragment(s)
  let chars = no_frag.to_array()
  let ch_pat = "/channel/".to_array()
  let ci = find_substring(chars, ch_pat)
  if ci >= 0 {
    let id = take_until_delim(chars, ci + ch_pat.length())
    if is_valid_channel_id(id) {
      return Some(ChannelRef::ChannelId(id))
    }
  }
  let at_pat = "/@".to_array()
  let ai = find_substring(chars, at_pat)
  if ai >= 0 {
    let h = take_until_delim(chars, ai + at_pat.length())
    if !h.is_empty() {
      return Some(ChannelRef::Handle(h))
    }
  }
  // Allow only https YouTube custom channel paths (/c/..., /user/...)
  if no_frag.contains("/c/") || no_frag.contains("/user/") {
    return Some(ChannelRef::CustomUrl(no_frag))
  }
  None
}
