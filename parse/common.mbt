///|
fn parse_json(text : String) -> Json? {
  Some(@json.parse(text)) catch {
    _ => None
  }
}

///|
fn field(value : Json, key : String) -> Json {
  match value {
    Object(obj) => obj.get(key).unwrap_or(Json::null())
    _ => Json::null()
  }
}

///|
fn string_field(value : Json, key : String) -> String {
  match field(value, key) {
    String(s) => s
    _ => ""
  }
}

///|
fn count_field(value : Json, key : String) -> String {
  match field(value, key) {
    String(s) => s
    Number(_, ..) as n => n.stringify()
    _ => ""
  }
}

///|
fn string_list(value : Json) -> Array[String] {
  match value {
    Array(items) =>
      items.filter_map(fn(item) {
        match item {
          String(s) => Some(s)
          _ => None
        }
      })
    _ => []
  }
}

///|
fn nonnegative(s : StringView) -> Int? {
  guard !s.is_empty() else { return None }
  let mut n = 0
  for c in s {
    guard c.is_ascii_digit() else { return None }
    let digit = c.to_int() - 48
    guard n <= (2147483647 - digit) / 10 else { return None }
    n = n * 10 + digit
  }
  Some(n)
}

///|
fn date_part(s : String) -> String {
  if s.length() >= 10 &&
    s.get_char(4) == Some('-') &&
    s.get_char(7) == Some('-') {
    s[:10].to_owned()
  } else {
    s
  }
}

///|
fn tsv_cell(s : String) -> String {
  if !s.contains_any(chars="\\\t\r\n") {
    return s
  }
  let buf = StringBuilder()
  for ch in s {
    match ch {
      '\\' => buf.write_string("\\\\")
      '\t' => buf.write_string("\\t")
      '\r' => buf.write_string("\\r")
      '\n' => buf.write_string("\\n")
      _ => buf.write_char(ch)
    }
  }
  buf.to_string()
}

///|
fn in_identifier(s : StringView, pos : Int) -> Bool {
  pos > 0 &&
  s.get_char(pos - 1) is Some(c) &&
  (c.is_ascii_alphabetic() || c.is_ascii_digit() || c == '_' || c == '$')
}

///|
fn is_short_link(link : String, video_id : String) -> Bool {
  let end = link.find_by(c => c == '?' || c == '#').unwrap_or(link.length())
  !video_id.is_empty() &&
  link[:end].trim_end(chars="/").has_suffix("/shorts/\{video_id}")
}

///|
fn first_nonempty(a : String, b : String) -> String {
  if a.is_empty() {
    b
  } else {
    a
  }
}
