///|
pub(all) struct TranscriptCue {
  start_ms : Int
  dur_ms : Int
  text : String
} derive(Eq, Debug)

///|
pub fn select_caption_track(
  tracks : Array[CaptionTrack],
  preferred_langs : Array[String],
) -> CaptionTrack? {
  for exact in [true, false] {
    for langs in preferred_langs {
      for raw in langs.split(",") {
        let lang = raw.trim().to_lower()
        if lang.is_empty() {
          continue
        }
        let mut auto = None
        for track in tracks {
          let code = track.lang_code.to_lower()
          let matches = if exact {
            code[:] == lang
          } else {
            code.has_prefix("\{lang}-") || lang.has_prefix("\{code}-")
          }
          if matches {
            if !track.is_auto {
              return Some(track)
            }
            if auto is None {
              auto = Some(track)
            }
          }
        }
        if auto is Some(_) {
          return auto
        }
      }
    }
  }
  tracks.get(0)
}

///|
fn seconds_to_ms(value : String) -> Int? {
  let (whole, fraction) = value.split_once(".").unwrap_or((value[:], ""))
  guard nonnegative(whole) is Some(seconds) &&
    fraction.all(c => c.is_ascii_digit()) else {
    return None
  }
  let mut ms = 0
  for i = 0; i < 3; i = i + 1 {
    ms = ms * 10 + (fraction.get_char(i).unwrap_or('0').to_int() - 48)
  }
  if fraction.get_char(3).unwrap_or('0') >= '5' {
    ms += 1
  }
  guard seconds <= (2147483647 - ms) / 1000 else { return None }
  Some(seconds * 1000 + ms)
}

///|
fn timing(name : StringView, attrs : Map[String, String]) -> (Int, Int)? {
  if name == "text" {
    guard attrs.get("start") is Some(start) &&
      seconds_to_ms(start) is Some(start_ms) &&
      seconds_to_ms(attrs.get("dur").unwrap_or("0")) is Some(dur_ms) else {
      return None
    }
    Some((start_ms, dur_ms))
  } else {
    guard attrs.get("t") is Some(start) &&
      nonnegative(start) is Some(start_ms) &&
      nonnegative(attrs.get("d").unwrap_or("0")) is Some(dur_ms) else {
      return None
    }
    Some((start_ms, dur_ms))
  }
}

///|
pub fn parse_transcript_xml(xml : String) -> Array[TranscriptCue] {
  let cues : Array[TranscriptCue] = []
  let text = StringBuilder()
  let mut active : (Int, Int, Int)? = None
  let valid = walk_xml(xml, fn(event, depth) {
    match event {
      Open(name, attrs) =>
        if active is None &&
          (name == "text" || name == "p") &&
          timing(name, attrs) is Some((start_ms, dur_ms)) {
          active = Some((depth, start_ms, dur_ms))
          text.reset()
        } else if active is Some(_) && name == "br" {
          text.write_char('\n')
        }
      Text(s) => if active is Some(_) { text.write_string(s) }
      Close(_) =>
        if active is Some((level, start_ms, dur_ms)) && depth == level {
          let value = text.to_string().trim()
          if !value.is_blank() {
            cues.push({ start_ms, dur_ms, text: value.to_owned(), })
          }
          active = None
        }
    }
  })
  if valid {
    cues
  } else {
    []
  }
}

///|
pub fn format_timestamp_ms(ms : Int) -> String {
  let seconds = ms.max(0) / 1000
  let ss = (seconds % 60).to_string().pad_start(2, '0')
  let mm = (seconds / 60 % 60).to_string().pad_start(2, '0')
  if seconds >= 3600 {
    "\{seconds / 3600}:\{mm}:\{ss}"
  } else {
    "\{mm}:\{ss}"
  }
}

///|
fn collapse_whitespace(s : String) -> String {
  let buf = StringBuilder()
  let mut space = false
  for c in s {
    if c.is_whitespace() {
      space = true
    } else {
      if space && !buf.is_empty() {
        buf.write_char(' ')
      }
      buf.write_char(c)
      space = false
    }
  }
  buf.to_string()
}

///|
pub fn format_transcript(
  video_id : String,
  track : CaptionTrack,
  cues : Array[TranscriptCue],
  plain? : Bool = false,
  max_chars? : Int = 0,
) -> String {
  let buf = StringBuilder()
  let mut chars = 0
  for cue in cues {
    let text = collapse_whitespace(cue.text)
    if text.is_empty() {
      continue
    }
    let line = if plain {
      text
    } else {
      "[\{format_timestamp_ms(cue.start_ms)}] \{text}"
    }
    if !buf.is_empty() {
      buf.write_char(if plain { ' ' } else { '\n' })
      chars += 1
    }
    buf.write_string(line)
    if max_chars > 0 {
      chars += line.char_length()
      if chars > max_chars {
        break
      }
    }
  }
  let body = buf.to_string()
  if max_chars <= 0 || chars <= max_chars {
    return body
  }
  let summary = "# truncated: \{cues.length()} cues total"
  let detail = "\{summary} id:\{tsv_cell(video_id)} lang:\{tsv_cell(track.lang_code)}"
  let footer = if detail.char_length() + 16 <= max_chars {
    detail
  } else if summary.char_length() + 16 <= max_chars {
    summary
  } else if max_chars >= 11 {
    "# truncated"
  } else {
    "…"
  }
  let budget = max_chars - footer.char_length() - 1
  if budget <= 0 {
    return footer
  }
  let end = body.offset_of_nth_char(budget).unwrap_or(body.length())
  let prefix = body[:end]
  if plain || body.get_char(end) == Some('\n') {
    return "\{prefix.trim_end()}\n\{footer}"
  }
  if prefix.rev_before("\n") is Some(lines) {
    return "\{lines}\n\{footer}"
  }
  if prefix.contains("] ") && !prefix.trim_end().has_suffix("]") {
    return "\{prefix.trim_end()}\n\{footer}"
  }
  footer
}
