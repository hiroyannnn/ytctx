///|
fn duration_seconds(s : String) -> Int? {
  guard s.has_prefix("P") else { return None }
  let mut tail = s[1:]
  let mut total = 0
  let mut time = false
  let mut previous = 86401
  while !tail.is_empty() {
    if tail.has_prefix("T") && !time {
      time = true
      tail = tail[1:]
      guard !tail.is_empty() else { return None }
    }
    guard tail.find_by(c => !c.is_ascii_digit()) is Some(end) &&
      nonnegative(tail[:end]) is Some(value) else {
      return None
    }
    let scale = match (time, tail.get_char(end)) {
      (false, Some('D')) => 86400
      (true, Some('H')) => 3600
      (true, Some('M')) => 60
      (true, Some('S')) => 1
      _ => return None
    }
    guard scale < previous && value <= (2147483647 - total) / scale else {
      return None
    }
    total += value * scale
    previous = scale
    tail = tail[end + 1:]
  }
  if previous == 86401 {
    None
  } else {
    Some(total)
  }
}

///|
pub fn parse_data_api_video(json_text : String) -> VideoInfo? {
  guard parse_json(json_text) is Some({ "items": [item, ..], .. }) else {
    return None
  }
  let video_id = string_field(item, "id")
  guard !video_id.is_blank() else { return None }
  let snippet = field(item, "snippet")
  let stats = field(item, "statistics")
  let content = field(item, "contentDetails")
  let description = string_field(snippet, "description")
  Some({
    video_id,
    title: string_field(snippet, "title"),
    channel: string_field(snippet, "channelTitle"),
    channel_id: string_field(snippet, "channelId"),
    publish_date: date_part(string_field(snippet, "publishedAt")),
    duration_sec: duration_seconds(string_field(content, "duration")).unwrap_or(
      0,
    ),
    views: count_field(stats, "viewCount"),
    likes: count_field(stats, "likeCount"),
    is_live: string_field(snippet, "liveBroadcastContent") == "live",
    is_short: field(content, "isShort") is True ||
    field(snippet, "isShort") is True,
    keywords: string_list(field(snippet, "tags")),
    description,
    chapters: parse_chapters_from_description(description),
    captions: [],
  })
}

///|
pub fn parse_data_api_channel_id(json_text : String) -> String? {
  guard parse_json(json_text) is Some({ "items": Array(items), .. }) else {
    return None
  }
  for item in items {
    let id = string_field(item, "id")
    if @urlid.is_valid_channel_id(id) {
      return Some(id)
    }
  }
  None
}

///|
pub fn format_analytics_report(
  json_text : String,
  target_label : String,
  start_date : String,
  end_date : String,
) -> Result[String, String] {
  guard parse_json(json_text) is Some(data) else {
    return Err("Invalid Analytics JSON")
  }
  match field(data, "error") {
    Null => ()
    String(msg) => return Err(msg)
    error =>
      return Err(
        first_nonempty(string_field(error, "message"), "Analytics API error"),
      )
  }
  guard data is { "columnHeaders": Array(headers), .. } && !headers.is_empty() else {
    return Err("Missing Analytics column headers")
  }
  let columns : Array[String] = []
  for header in headers {
    let name = string_field(header, "name")
    guard !name.is_blank() else { return Err("Invalid Analytics column name") }
    columns.push(tsv_cell(name))
  }
  let rows = match data {
    { "rows": Array(values), .. } => values
    { "rows": _, .. } => return Err("Invalid Analytics rows")
    _ => []
  }
  let buf = StringBuilder()
  buf.write_string(
    "# YT-ANALYTICS target:\{tsv_cell(target_label)} range:\{tsv_cell(start_date)}..\{tsv_cell(end_date)} rows:\{rows.length()}\n",
  )
  buf.write_string(columns.join("\t"))
  buf.write_char('\n')
  for row in rows {
    guard row is Array(cells) && cells.length() == columns.length() else {
      return Err("Analytics row does not match column headers")
    }
    for i, cell in cells {
      if i > 0 {
        buf.write_char('\t')
      }
      match cell {
        String(s) => buf.write_string(tsv_cell(s))
        Null => ()
        Number(_, ..) | True | False => buf.write_string(cell.stringify())
        _ => return Err("Invalid Analytics cell")
      }
    }
    buf.write_char('\n')
  }
  Ok(buf.to_string())
}

///|
pub fn parse_token_file_json(json_text : String) -> String? {
  guard parse_json(json_text) is Some({ "access_token": String(value), .. }) else {
    return None
  }
  if value.is_empty() || value.any(c => c.is_whitespace() || c.is_control()) {
    return None
  }
  Some(value)
}
