///|
fn entity_char(name : StringView) -> Char? {
  match name {
    "amp" => Some('&')
    "lt" => Some('<')
    "gt" => Some('>')
    "quot" => Some('"')
    "apos" => Some('\'')
    "nbsp" => Some('\u00a0')
    _ => {
      guard name.has_prefix("#") else { return None }
      let hex = name.has_prefix("#x") || name.has_prefix("#X")
      let base = if hex { 16 } else { 10 }
      let digits = if hex { name[2:] } else { name[1:] }
      guard !digits.is_empty() else { return None }
      let mut value = 0
      for c in digits {
        let digit = if c.is_ascii_digit() {
          c.to_int() - 48
        } else if hex && c.is_ascii_hexdigit() {
          c.to_ascii_lowercase().to_int() - 87
        } else {
          return None
        }
        value = value * base + digit
        if value > 0x10ffff {
          return None
        }
      }
      if value == 0 || (value >= 0xd800 && value <= 0xdfff) {
        return None
      }
      value.to_char()
    }
  }
}

///|
pub fn decode_xml_entities(s : String) -> String {
  if !s.contains_char('&') {
    return s
  }
  let buf = StringBuilder()
  let mut rest = s[:]
  while rest.find("&") is Some(pos) {
    buf.write_view(rest[:pos])
    rest = rest[pos + 1:]
    if rest.find_by(c => c == ';' || c == '&' || c.is_whitespace()) is Some(end) &&
      rest.get_char(end) == Some(';') &&
      entity_char(rest[:end]) is Some(decoded) {
      buf.write_char(decoded)
      rest = rest[end + 1:]
    } else {
      buf.write_char('&')
    }
  }
  buf.write_view(rest)
  buf.to_string()
}

///|
priv enum XmlEvent {
  Open(StringView, Map[String, String])
  Text(String)
  Close(StringView)
}

///|
fn xml_attributes(s : StringView) -> Map[String, String]? {
  let result : Map[String, String] = Map([])
  let mut rest = s.trim_start()
  while !rest.is_empty() {
    guard rest.split_once("=") is Some((key, after)) else { return None }
    let name = key.trim_end()
    let quoted = after.trim_start()
    guard !name.is_empty() &&
      !name.any(c => c.is_whitespace()) &&
      quoted.get_char(0) is Some(q) &&
      (q == '"' || q == '\'') else {
      return None
    }
    let body = quoted[1:]
    guard body.find_by(c => c == q) is Some(end) else { return None }
    result[name.to_owned()] = decode_xml_entities(body[:end].to_owned())
    rest = body[end + 1:].trim_start()
  }
  Some(result)
}

///|
fn tag_end(s : StringView) -> Int? {
  let mut quote : Char? = None
  s.find_by(fn(c) {
    if quote == Some(c) {
      quote = None
    } else if quote is None {
      if c == '"' || c == '\'' {
        quote = Some(c)
      } else if c == '>' {
        return true
      }
    }
    false
  })
}

///|
fn walk_xml(xml : String, visit : (XmlEvent, Int) -> Unit) -> Bool {
  let stack : Array[StringView] = []
  let mut rest = xml.trim_start(chars="\uFEFF \t\r\n")
  let mut root = false
  while !rest.is_empty() {
    if !rest.has_prefix("<") {
      let end = rest.find("<").unwrap_or(rest.length())
      let text = rest[:end]
      if !stack.is_empty() {
        visit(Text(decode_xml_entities(text.to_owned())), stack.length())
      } else if !text.is_blank() {
        return false
      }
      rest = rest[end:]
      continue
    }
    if rest.has_prefix("<!--") {
      guard rest[4:].after("-->") is Some(tail) else { return false }
      rest = tail
      continue
    }
    if rest.has_prefix("<?") {
      guard rest[2:].after("?>") is Some(tail) else { return false }
      rest = tail
      continue
    }
    if rest.has_prefix("<![CDATA[") {
      guard !stack.is_empty() &&
        rest[9:].split_once("]]>") is Some((text, tail)) else {
        return false
      }
      visit(Text(text.to_owned()), stack.length())
      rest = tail
      continue
    }
    guard !rest.has_prefix("<!") && tag_end(rest) is Some(end) else {
      return false
    }
    let tag = rest[1:end].trim_end()
    rest = rest[end + 1:]
    if tag.has_prefix("/") {
      let name = tag[1:]
      guard stack.last() == Some(name) else { return false }
      visit(Close(name), stack.length())
      ignore(stack.pop())
      continue
    }
    if stack.is_empty() {
      guard !root else { return false }
      root = true
    }
    let empty = tag.has_suffix("/")
    let full = if empty { tag[:tag.length() - 1].trim_end() } else { tag }
    let split = full.find_by(c => c.is_whitespace()).unwrap_or(full.length())
    let name = full[:split]
    guard !name.is_empty() && xml_attributes(full[split:]) is Some(attrs) else {
      return false
    }
    stack.push(name)
    visit(Open(name, attrs), stack.length())
    if empty {
      visit(Close(name), stack.length())
      ignore(stack.pop())
    }
  }
  root && stack.is_empty()
}
