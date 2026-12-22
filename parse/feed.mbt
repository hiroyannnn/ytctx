///|
pub(all) struct FeedVideo {
  video_id : String
  title : String
  published : String
  views : String
  likes : String
  link : String
  is_short : Bool
} derive(Eq, Debug)

///|
pub(all) struct ChannelFeed {
  channel_id : String
  channel_title : String
  videos : Array[FeedVideo]
} derive(Eq, Debug)

///|
pub fn extract_channel_id_from_html(html : String) -> String? {
  for marker in ["channel_id=", "\"externalId\"", "\"browseId\"", "/channel/"] {
    let mut rest = html[:]
    while rest.find(marker) is Some(pos) {
      let embedded = marker == "channel_id=" && in_identifier(rest, pos)
      rest = rest[pos + marker.length():]
      if embedded {
        continue
      }
      let mut candidate = rest
      if marker.has_prefix("\"") {
        guard rest.trim_start().strip_prefix(":") is Some(value) &&
          value.trim_start().strip_prefix("\"") is Some(id) else {
          continue
        }
        candidate = id
      }
      guard candidate.has_prefix("UC") && candidate.length() >= 24 else {
        continue
      }
      let next = candidate.get_char(24)
      if marker.has_prefix("\"") {
        guard next == Some('"') else { continue }
      } else if next is Some(c) &&
        !c.is_whitespace() &&
        !"/?#&\"'<>\\".contains_char(c) {
        continue
      }
      let id = candidate[:24].to_owned()
      if @urlid.is_valid_channel_id(id) {
        return Some(id)
      }
    }
  }
  None
}

///|
fn feed_video(fields : Map[String, String]) -> FeedVideo? {
  let mut video_id = fields.get("yt:videoId").unwrap_or("")
  if video_id.is_empty() &&
    fields.get("id") is Some(id) &&
    id.strip_prefix("yt:video:") is Some(suffix) {
    video_id = suffix.to_owned()
  }
  let mut link = fields.get("link").unwrap_or("")
  if video_id.is_empty() {
    video_id = @urlid.parse_video_id(link).unwrap_or("")
  }
  guard !video_id.is_empty() else { return None }
  if link.is_empty() {
    link = "https://www.youtube.com/watch?v=\{video_id}"
  }
  Some({
    video_id,
    title: fields
    .get("title")
    .unwrap_or(fields.get("media:title").unwrap_or("")),
    published: date_part(fields.get("published").unwrap_or("")),
    views: fields.get("views").unwrap_or(""),
    likes: fields.get("likes").unwrap_or(""),
    link,
    is_short: is_short_link(link, video_id),
  })
}

///|
pub fn parse_channel_feed_xml(xml : String) -> ChannelFeed? {
  let header : Map[String, String] = Map([])
  let videos : Array[FeedVideo] = []
  let mut entry : Map[String, String] = Map([])
  let mut in_feed = false
  let mut in_entry = false
  let mut capture = 0
  let text = StringBuilder()
  let valid = walk_xml(xml, fn(event, depth) {
    match event {
      Open(name, attrs) =>
        if depth == 1 {
          in_feed = name == "feed"
        } else if depth == 2 && name == "entry" {
          entry = Map([])
          in_entry = true
        } else if in_entry && name == "media:statistics" {
          entry["views"] = attrs.get("views").unwrap_or("")
        } else if in_entry && name == "media:starRating" {
          entry["likes"] = attrs.get("count").unwrap_or("")
        } else if in_entry &&
          depth == 3 &&
          name == "link" &&
          attrs.get("rel").unwrap_or("alternate") == "alternate" &&
          attrs.get("href") is Some(href) {
          entry["link"] = href
        } else if (
            !in_entry && depth == 2 && name is ("id" | "title" | "yt:channelId")
          ) ||
          (!in_entry && depth == 3 && name == "name") ||
          (
            in_entry &&
            depth == 3 &&
            name is ("id" | "title" | "published" | "yt:videoId")
          ) ||
          (in_entry && name == "media:title") {
          capture = depth
          text.reset()
        }
      Text(value) => if capture > 0 { text.write_string(value) }
      Close(name) => {
        if depth == capture {
          let fields = if in_entry { entry } else { header }
          fields[name.to_owned()] = text.to_string().trim().to_owned()
          capture = 0
        }
        if depth == 2 && name == "entry" {
          if feed_video(entry) is Some(video) {
            videos.push(video)
          }
          in_entry = false
        }
      }
    }
  })
  guard valid && in_feed else { return None }
  let mut channel_id = header.get("yt:channelId").unwrap_or("")
  if channel_id.is_empty() &&
    header.get("id") is Some(id) &&
    id.strip_prefix("yt:channel:") is Some(suffix) {
    channel_id = suffix.to_owned()
  }
  let channel_title = header
    .get("title")
    .unwrap_or(header.get("name").unwrap_or(""))
  Some({ channel_id, channel_title, videos, })
}

///|
pub fn format_channel_feed(
  feed : ChannelFeed,
  limit? : Int = 15,
  shorts_only? : Bool = false,
) -> String {
  let buf = StringBuilder()
  buf.write_string("published\tvideo_id\tviews\tlikes\ttype\ttitle\n")
  let mut count = 0
  for v in feed.videos {
    if shorts_only && !v.is_short {
      continue
    }
    let kind = if v.is_short { "short" } else { "video" }
    let cells = [v.published, v.video_id, v.views, v.likes, kind, v.title]
    buf.write_string(cells.map(tsv_cell).join("\t"))
    buf.write_char('\n')
    count += 1
    if limit > 0 && count >= limit {
      break
    }
  }
  buf.to_string()
}
