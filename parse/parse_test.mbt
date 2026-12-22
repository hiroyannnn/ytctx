///|
fn track_for(lang : String, auto? : Bool = false) -> @parse.CaptionTrack {
  {
    lang_code: lang,
    name: lang,
    base_url: "https://example.invalid/cc",
    is_auto: auto,
  }
}

///|
fn watch_page() -> String {
  let html =
    #|<script>var ytInitialPlayerResponse = {
    #|  "videoDetails": {
    #|    "videoId": "demoVideo01", "title": "動画 😀 \"{test}\"",
    #|    "author": "Example", "channelId": "UC0123456789abcdefghij_-",
    #|    "lengthSeconds": "3723", "viewCount": "9007199254740993", "likeCount": 0,
    #|    "shortDescription": "😀映像\n0:00 Intro\n01:23 Setup\n1:02:00 Wrap",
    #|    "keywords": ["a,b", "テスト", null], "isLiveContent": true
    #|  },
    #|  "microformat": {"playerMicroformatRenderer": {
    #|    "publishDate": "2026-01-02T12:00:00Z", "uploadDate": "2026-01-01"
    #|  }},
    #|  "captions": {"playerCaptionsTracklistRenderer": {"captionTracks": [
    #|    {"languageCode":"ja","name":{"simpleText":"日本語"},"baseUrl":"https://example.invalid/cc?a=1\u0026b=2"},
    #|    {"languageCode":"en","name":{"runs":[{"text":"Eng"},{"text":"lish"}]},"baseUrl":"https://example.invalid/en","kind":"asr"},
    #|    {"languageCode":"bad"}, null
    #|  ]}}
    #|}; var unrelated = {"title":"ignore"};</script>
  html
}

///|
test "extract_json_after_marker counts nested objects and skips escaped quotes and braces" {
  let obj =
    #|{"a":[{"v":"😀 } { \" } \\ \" {"}],"b":"ends with slash \\"}
  let html = "前置き marker = \n " + obj + "; const x = {};"
  assert_eq(@parse.extract_json_after_marker(html, "marker = "), Some(obj))
}

///|
test "extract_json_after_marker rejects incomplete strings, missing objects and unrelated assignments" {
  assert_eq(@parse.extract_json_after_marker("x = {\"a\":\"}\"", "x = "), None)
  assert_eq(
    @parse.extract_json_after_marker("x = null; other = {}", "x = "),
    None,
  )
  assert_eq(@parse.extract_json_after_marker("nothing", "marker"), None)
  assert_eq(@parse.extract_json_after_marker("{}", ""), None)
  assert_eq(
    @parse.extract_json_after_marker("x = false; x = {}", "x = "),
    Some("{}"),
  )
}

///|
test "parse_watch_html keeps metadata, dates and counts with their original precision" {
  let info = @parse.parse_watch_html(watch_page(), "ignored").unwrap()
  assert_eq(info.video_id, "demoVideo01")
  assert_eq(info.title, "動画 😀 \"{test}\"")
  assert_eq(info.channel, "Example")
  assert_eq(info.channel_id, "UC0123456789abcdefghij_-")
  assert_eq(info.publish_date, "2026-01-02")
  assert_eq(info.duration_sec, 3723)
  assert_eq(info.views, "9007199254740993")
  assert_eq(info.likes, "0")
  assert_true(info.is_live)
  assert_false(info.is_short)
  assert_eq(info.keywords, ["a,b", "テスト"])
  assert_eq(info.chapters.length(), 3)
  assert_eq(info.chapters[2].title, "Wrap")
}

///|
test "parse_watch_html reads simpleText and runs, decodes URLs and skips invalid tracks" {
  let tracks = @parse.parse_watch_html(watch_page(), "fallback").unwrap().captions
  assert_eq(tracks.length(), 2)
  assert_eq(tracks[0].lang_code, "ja")
  assert_eq(tracks[0].name, "日本語")
  assert_eq(tracks[0].base_url, "https://example.invalid/cc?a=1&b=2")
  assert_false(tracks[0].is_auto)
  assert_eq(tracks[1].name, "English")
  assert_true(tracks[1].is_auto)
}

///|
test "parse_watch_html accepts compact assignments and fallback metadata" {
  let html =
    #|window["ytInitialPlayerResponse"]={"videoDetails":{"title":"Short","lengthSeconds":45},
    #|"microformat":{"playerMicroformatRenderer":{"ownerChannelName":"Example","viewCount":12,
    #|"description":{"simpleText":"0:00 First"},"canonicalUrl":"https://www.youtube.com/shorts/demoVideo01",
    #|"uploadDate":"2026-03-05","externalChannelId":"UC0123456789abcdefghij_-"}}}
  let info = @parse.parse_watch_html(html, "demoVideo01").unwrap()
  assert_eq(info.video_id, "demoVideo01")
  assert_eq(info.channel, "Example")
  assert_eq(info.channel_id, "UC0123456789abcdefghij_-")
  assert_eq(info.publish_date, "2026-03-05")
  assert_eq(info.views, "12")
  assert_eq(info.likes, "")
  assert_eq(info.duration_sec, 45)
  assert_true(info.is_short)
  assert_eq(info.description, "0:00 First")
  assert_eq(info.chapters.length(), 1)
  assert_true(info.captions.is_empty())
}

///|
test "parse_watch_html tolerates multiple markers and no spaces" {
  let html =
    #|ytInitialPlayerResponse = {}; ytInitialPlayerResponse={"videoDetails":{"title":"A","lengthSeconds":"9","isLive":true}};
  let info = @parse.parse_watch_html(html, "demoVideo01").unwrap()
  assert_eq(info.title, "A")
  assert_true(info.is_live)
  assert_false(info.is_short)
  let embedded =
    #|{"ytInitialPlayerResponse" : {"videoDetails": {"title": "B"}}}
  assert_eq(
    @parse.parse_watch_html(embedded, "demoVideo01").unwrap().title,
    "B",
  )
}

///|
test "parse_watch_html rejects missing, blocked or broken player data" {
  for
    html in [
      "", "<html>nothing</html>", "ytInitialPlayerResponse = {bad}", "ytInitialPlayerResponse = {\"videoDetails\":{}",
      "ytInitialPlayerResponse = {\"playabilityStatus\":{\"status\":\"ERROR\"}}",
    ] {
    assert_eq(@parse.parse_watch_html(html, "demoVideo01"), None)
  }
}

///|
test "parse_oembed_json populates available fields and leaves unavailable counts blank" {
  let data =
    #|{"title":"Public example","author_name":"Example","author_url":"https://www.youtube.com/channel/UC0123456789abcdefghij_-"}
  let info = @parse.parse_oembed_json(data, "demoVideo01").unwrap()
  assert_eq(info.title, "Public example")
  assert_eq(info.video_id, "demoVideo01")
  assert_eq(info.channel, "Example")
  assert_eq(info.channel_id, "UC0123456789abcdefghij_-")
  assert_eq(info.views, "")
  assert_eq(info.likes, "")
  assert_eq(info.duration_sec, 0)
  assert_true(info.captions.is_empty())
  let handle =
    #|{"title":"A","author_url":"https://www.youtube.com/@example"}
  assert_eq(
    @parse.parse_oembed_json(handle, "demoVideo01").unwrap().channel_id,
    "",
  )
  for
    bad in [
      "{}", "null", "malformed", "{\"title\":false}", "{\"title\":\"  \"}",
    ] {
    assert_eq(@parse.parse_oembed_json(bad, "demoVideo01"), None)
  }
}

///|
test "parse_chapters_from_description reads minute and hour forms with CRLF and separators" {
  let result = @parse.parse_chapters_from_description(
    "  0:00 Intro\r\n01:23\t- Setup\n[1:02:30] — Wrap\n 123:45　内容 😀  \n",
  )
  assert_eq(result, [
    { timestamp: "0:00", title: "Intro", },
    { timestamp: "01:23", title: "Setup", },
    { timestamp: "1:02:30", title: "Wrap", },
    { timestamp: "123:45", title: "内容 😀", },
  ])
}

///|
test "parse_chapters_from_description excludes invalid fields and unrelated prose" {
  let result = @parse.parse_chapters_from_description(
    "See 1:23 link\n1:2 Bad\n2:60 Bad\n0:62:33 Bad\n-1:00 Bad\n2:03\n0:00no\n[0:00 Bad\n1:02:03:04 Bad\nhttps://example.invalid\n",
  )
  assert_true(result.is_empty())
  assert_true(@parse.parse_chapters_from_description("").is_empty())
}

///|
test "format_video_info preserves metadata and full description without printing caption URLs" {
  let info = @parse.parse_watch_html(watch_page(), "fallback").unwrap()
  let text = @parse.format_video_info(info, max_desc=0)
  for
    part in [
      "demoVideo01",
      info.title,
      info.channel_id,
      "3723",
      "9007199254740993",
      "likes\t0",
      "a,b",
      "01:23\tSetup",
      "captions\tmanual:ja | asr:en (2 tracks)",
      info.description,
    ] {
    assert_true(text.contains(part))
  }
  assert_false(text.contains("example.invalid"))
  assert_false(text.contains("truncated"))
}

///|
test "format_video_info caps Unicode scalars at the requested boundary" {
  let info = @parse.parse_watch_html(watch_page(), "fallback").unwrap()
  let short = @parse.format_video_info(info, max_desc=2)
  assert_true(short.contains("## Description\n😀映\n# truncated"))
  assert_false(short.contains("😀映像"))
  let exact = @parse.format_video_info(
    info,
    max_desc=info.description.char_length(),
  )
  assert_false(exact.contains("truncated"))
  let long = { ..info, description: "あ".repeat(2001), }
  assert_true(@parse.format_video_info(long).contains("2000/2001"))
}

///|
test "select_caption_track prefers manual exact matches within language priority" {
  let ja = track_for("ja")
  let auto = track_for("ja", auto=true)
  let en = track_for("en")
  assert_eq(@parse.select_caption_track([auto, en, ja], ["ja", "en"]), Some(ja))
  assert_eq(@parse.select_caption_track([en, auto], ["ja", "en"]), Some(auto))
  assert_eq(@parse.select_caption_track([en, auto, ja], [" JA, en "]), Some(ja))
}

///|
test "select_caption_track prioritizes exact codes before locale prefixes and preserves fallback order" {
  let regional = track_for("en-US")
  let auto = track_for("en-GB", auto=true)
  let ja = track_for("ja")
  assert_eq(
    @parse.select_caption_track([auto, regional, ja], ["en", "ja"]),
    Some(ja),
  )
  assert_eq(
    @parse.select_caption_track([auto, regional, ja], ["EN"]),
    Some(regional),
  )
  assert_eq(@parse.select_caption_track([auto, ja], ["ja-JP"]), Some(ja))
  assert_eq(@parse.select_caption_track([auto, ja], ["fr"]), Some(auto))
  assert_eq(@parse.select_caption_track([auto, ja], []), Some(auto))
  assert_eq(@parse.select_caption_track([], ["ja"]), None)
}

///|
test "decode_xml_entities decodes predefined characters and Unicode scalar references" {
  assert_eq(
    @parse.decode_xml_entities("&amp;&lt;&gt;&quot;&#39;&apos;"),
    "&<>\"''",
  )
  assert_eq(
    @parse.decode_xml_entities("&#26085;&#x672c;&#X8A9E; &#x1F600;"),
    "日本語 😀",
  )
  assert_eq(
    @parse.decode_xml_entities("先頭😀&amp;末尾"),
    "先頭😀&末尾",
  )
  assert_eq(@parse.decode_xml_entities("&amp;lt;"), "&lt;")
  assert_eq(@parse.decode_xml_entities("&#10;&nbsp;"), "\n\u00a0")
}

///|
test "decode_xml_entities preserves unknown malformed and out-of-range references" {
  let original = "A&B &bogus; &#; &#x; &#xD800; &#1114112; &#0; &#123456789123; &#xyz; &"
  assert_eq(@parse.decode_xml_entities(original), original)
  assert_eq(
    @parse.decode_xml_entities("&&amp; &bad&amp; &amp"),
    "&& &bad& &amp",
  )
  assert_eq(@parse.decode_xml_entities(""), "")
}

///|
test "parse_transcript_xml parses classic seconds independently of attribute order" {
  let xml =
    #|<?xml version="1.0" encoding="utf-8"?>
    #|<transcript>
    #|  <text dur='2.5' start = "1.23">A &amp; B &#x65E5;&#26412;</text>
    #|  <text start="2.001" dur="1.005">two<br/>lines</text>
    #|  <text start='3'>end</text>
    #|</transcript>
  assert_eq(@parse.parse_transcript_xml(xml), [
    { start_ms: 1230, dur_ms: 2500, text: "A & B 日本", },
    { start_ms: 2001, dur_ms: 1005, text: "two\nlines", },
    { start_ms: 3000, dur_ms: 0, text: "end", },
  ])
}

///|
test "parse_transcript_xml rounds sub-millisecond values and rejects overflow" {
  let xml =
    #|<transcript>
    #|<text start="0.0015" dur="1.9999">rounded</text>
    #|<text start="2147483.647">limit</text>
    #|<text start="2147483.648">outside</text>
    #|<text start="-1">negative</text>
    #|<text start="bad" dur="1">invalid</text>
    #|<text start="1" dur="bad">invalid</text>
    #|<text>missing</text><text start="3"> </text>
    #|</transcript>
  assert_eq(@parse.parse_transcript_xml(xml), [
    { start_ms: 2, dur_ms: 2000, text: "rounded", },
    { start_ms: 2147483647, dur_ms: 0, text: "limit", },
  ])
}

///|
test "parse_transcript_xml reads srv3 paragraphs without losing adjacent segment spaces" {
  let xml =
    #|<timedtext format="3"><head><pen id="1"/></head><body>
    #|<p t="1230" d="2500" w="1"><s>one</s><s t="120"> &amp; two</s></p>
    #|<p d="500" t="3730"><s>こん</s><s>にちは</s>！</p>
    #|<p t="4300" d="1">untagged</p>
    #|<p t="4500" d="5"/><p t="-1">ignored</p>
    #|</body></timedtext>
  assert_eq(@parse.parse_transcript_xml(xml), [
    { start_ms: 1230, dur_ms: 2500, text: "one & two", },
    { start_ms: 3730, dur_ms: 500, text: "こんにちは！", },
    { start_ms: 4300, dur_ms: 1, text: "untagged", },
  ])
}

///|
test "parse_transcript_xml skips comments, preserves CDATA and handles greater-than in quotes" {
  let xml =
    #|<transcript><!-- <text start="1">not a cue</text> -->
    #|<text data-note="a > b" start="0"><![CDATA[<x>&amp;]]> &lt;end&gt;</text></transcript>
  assert_eq(@parse.parse_transcript_xml(xml), [
    { start_ms: 0, dur_ms: 0, text: "<x>&amp; <end>", },
  ])
}

///|
test "parse_transcript_xml rejects malformed, truncated and non-caption documents" {
  for
    bad in [
      "", "bad", "<p>", "<transcript><text start='1'>x</transcript>", "<transcript><text start='1>bad</text></transcript>",
      "<timedtext><!--", "<html><p>not timed</p></html>", "<!DOCTYPE x><text start='1'>no</text>",
      "<x><![CDATA[unfinished</x>", "<transcript/><transcript/>",
    ] {
    assert_true(@parse.parse_transcript_xml(bad).is_empty())
  }
}

///|
test "format_timestamp_ms changes shape at one hour and clamps negative values" {
  assert_eq(@parse.format_timestamp_ms(-1234), "00:00")
  assert_eq(@parse.format_timestamp_ms(0), "00:00")
  assert_eq(@parse.format_timestamp_ms(59999), "00:59")
  assert_eq(@parse.format_timestamp_ms(60000), "01:00")
  assert_eq(@parse.format_timestamp_ms(3599999), "59:59")
  assert_eq(@parse.format_timestamp_ms(3600000), "1:00:00")
  assert_eq(@parse.format_timestamp_ms(3723999), "1:02:03")
  assert_eq(@parse.format_timestamp_ms(360000000), "100:00:00")
}

///|
test "format_transcript collapses whitespace, skips empty cues and retains word order" {
  let cues : Array[@parse.TranscriptCue] = [
    { start_ms: 1000, dur_ms: 2, text: "   A \n\t B \r", },
    { start_ms: 2000, dur_ms: 2, text: " \n", },
    { start_ms: 3723900, dur_ms: 3, text: "日　 本 😀", },
  ]
  let track = track_for("ja")
  assert_eq(
    @parse.format_transcript("v", track, cues),
    "[00:01] A B\n[1:02:03] 日 本 😀",
  )
  assert_eq(
    @parse.format_transcript("v", track, cues, plain=true),
    "A B 日 本 😀",
  )
  assert_eq(@parse.format_transcript("v", track, []), "")
}

///|
test "format_transcript enforces the character cap including the summary" {
  let cues : Array[@parse.TranscriptCue] = [
    { start_ms: 0, dur_ms: 500, text: "😀はじめ", },
    { start_ms: 1000, dur_ms: 500, text: "続き".repeat(60), },
  ]
  let track = track_for("ja")
  let short = @parse.format_transcript("v", track, cues, max_chars=40)
  assert_true(short.has_prefix("[00:00] 😀はじめ\n"))
  assert_true(short.contains("truncated"))
  let plain = @parse.format_transcript(
    "v",
    track,
    cues,
    plain=true,
    max_chars=80,
  )
  assert_true(plain.has_prefix("😀はじめ "))
  assert_true(plain.contains("truncated"))
  let body = @parse.format_transcript("v", track, cues)
  assert_eq(
    @parse.format_transcript("v", track, cues, max_chars=body.char_length()),
    body,
  )
  for n = 1; n <= body.char_length(); n = n + 1 {
    let result = @parse.format_transcript("v", track, cues, max_chars=n)
    assert_true(result.char_length() <= n)
    assert_false(result.contains("�"))
  }
}

///|
test "extract_channel_id_from_html resolves each supported marker with whitespace and delimiters" {
  let id = "UC0123456789abcdefghij_-"
  for
    html in [
      "feed?channel_id=\{id}&amp;format=xml",
      "{\"externalId\" : \"\{id}\"}",
      "{\"browseId\":\"\{id}\"}",
      "https://www.youtube.com/channel/\{id}/videos",
      "\"externalId\":\"bad\", \"externalId\":\"\{id}\"",
    ] {
    assert_eq(@parse.extract_channel_id_from_html(html), Some(id))
  }
  let earlier = "UCaaaaaaaaaaaaaaaaaaaaaa"
  let mixed = "\"browseId\":\"\{earlier}\" channel_id=\{id}"
  assert_eq(@parse.extract_channel_id_from_html(mixed), Some(id))
}

///|
test "extract_channel_id_from_html rejects short, long, invalid and unmarked identifiers" {
  for
    html in [
      "", "UC0123456789abcdefghij_-", "channel_id=UCshort", "channel_id=UC0123456789abcdefghij_-Z",
      "/channel/XY0123456789abcdefghij_-", "/channel/UC0123456789abcdefghi!_-", "\"externalId\":\"UCにほんご\"",
    ] {
    assert_eq(@parse.extract_channel_id_from_html(html), None)
  }
}

///|
fn example_feed() -> String {
  let xml =
    #|<?xml version="1.0"?>
    #|<feed xmlns="http://www.w3.org/2005/Atom" xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/">
    #|  <link rel="self" href="https://example.invalid/feed"/>
    #|  <yt:channelId>UC0123456789abcdefghij_-</yt:channelId>
    #|  <title>Example &amp; Co</title>
    #|  <author><name>Other</name></author>
    #|  <published>2020-05-01T00:00:00Z</published>
    #|  <entry>
    #|    <id>yt:video:demoVideo01</id><yt:videoId>demoVideo01</yt:videoId>
    #|    <title>one &#x65E5; &amp; two</title>
    #|    <link href="https://www.youtube.com/watch?v=demoVideo01&amp;feature=feed" rel="alternate"/>
    #|    <link href="https://example.invalid/self" rel="self"/>
    #|    <published>2026-02-01T11:23:12+00:00</published>
    #|    <media:group>
    #|      <media:title>Fallback</media:title>
    #|      <media:community>
    #|        <media:starRating average="5.00" count="7"/>
    #|        <media:statistics views='111222333444555666'/>
    #|      </media:community>
    #|    </media:group>
    #|  </entry>
    #|  <entry>
    #|    <yt:videoId>demoVideo02</yt:videoId>
    #|    <title><![CDATA[短い <動画>]]></title>
    #|    <link rel='alternate' href='https://www.youtube.com/shorts/demoVideo02'/>
    #|    <published>2026-01-31T12:00:00Z</published>
    #|    <media:group><media:community><media:statistics views="0"/></media:community></media:group>
    #|  </entry>
    #|  <entry>
    #|    <id>yt:video:demoVideo03</id>
    #|    <media:group><media:title>three&#9;parts&#10;here</media:title></media:group>
    #|  </entry>
    #|  <entry><title>no ID</title></entry>
    #|</feed>
  xml
}

///|
test "parse_channel_feed_xml isolates feed fields, entry links and media counts" {
  let feed = @parse.parse_channel_feed_xml(example_feed()).unwrap()
  assert_eq(feed.channel_id, "UC0123456789abcdefghij_-")
  assert_eq(feed.channel_title, "Example & Co")
  assert_eq(feed.videos.length(), 3)
  assert_eq(feed.videos[0], {
    video_id: "demoVideo01",
    title: "one 日 & two",
    published: "2026-02-01",
    views: "111222333444555666",
    likes: "7",
    link: "https://www.youtube.com/watch?v=demoVideo01&feature=feed",
    is_short: false,
  })
  assert_true(feed.videos[1].is_short)
  assert_eq(feed.videos[1].title, "短い <動画>")
  assert_eq(feed.videos[1].published, "2026-01-31")
  assert_eq(feed.videos[1].views, "0")
  assert_eq(feed.videos[1].likes, "")
  assert_eq(feed.videos[2].video_id, "demoVideo03")
  assert_eq(feed.videos[2].link, "https://www.youtube.com/watch?v=demoVideo03")
  assert_eq(feed.videos[2].views, "")
  assert_eq(feed.videos[2].published, "")
  assert_eq(feed.videos[2].title, "three\tparts\nhere")
}

///|
test "parse_channel_feed_xml handles empty feeds and rejects partial or non-Atom documents" {
  let xml = "<feed><id>yt:channel:UC0123456789abcdefghij_-</id><author><name>Example</name></author></feed>"
  let empty = @parse.parse_channel_feed_xml(xml).unwrap()
  assert_eq(empty.channel_id, "UC0123456789abcdefghij_-")
  assert_eq(empty.channel_title, "Example")
  assert_true(empty.videos.is_empty())
  for
    bad in [
      "", "no feed", "<html/>", "<feed>", "<feed></oops>", "<feed><entry></feed>",
      "<feed invalid='broken></feed>",
    ] {
    assert_eq(@parse.parse_channel_feed_xml(bad), None)
  }
}

///|
test "format_channel_feed filters before applying limit and escapes TSV separators" {
  let feed = @parse.parse_channel_feed_xml(example_feed()).unwrap()
  let header = "published\tvideo_id\tviews\tlikes\ttype\ttitle\n"
  let first = "2026-02-01\tdemoVideo01\t111222333444555666\t7\tvideo\tone 日 & two\n"
  let short = "2026-01-31\tdemoVideo02\t0\t\tshort\t短い <動画>\n"
  let last = "\tdemoVideo03\t\t\tvideo\tthree\\tparts\\nhere\n"
  assert_eq(@parse.format_channel_feed(feed, limit=1), header + first)
  assert_eq(
    @parse.format_channel_feed(feed, limit=1, shorts_only=true),
    header + short,
  )
  assert_eq(
    @parse.format_channel_feed(feed, limit=0),
    header + first + short + last,
  )
  assert_eq(@parse.format_channel_feed({ ..feed, videos: [], }), header)
}

///|
test "format_channel_feed defaults to at most fifteen items" {
  let feed = @parse.parse_channel_feed_xml(example_feed()).unwrap()
  let many = { ..feed, videos: Array::make(18, feed.videos[1]), }
  let text = @parse.format_channel_feed(many)
  assert_eq(text.trim_end().split("\n").to_array().length(), 16)
  assert_eq(
    @parse.format_channel_feed(many, limit=0)
    .trim_end()
    .split("\n")
    .to_array()
    .length(),
    19,
  )
}

///|
test "parse_data_api_video maps snippet fields, precise counts and chapters" {
  let data =
    #|{"items":[{"id":"demoVideo01",
    #| "snippet":{"title":"Test","channelTitle":"Example","channelId":"UC0123456789abcdefghij_-",
    #| "description":"0:00 Start\n1:02:03 Wrap","publishedAt":"2026-02-03T14:00:00Z",
    #| "tags":["A","あ"],"liveBroadcastContent":"live"},
    #| "statistics":{"viewCount":9007199254740993,"likeCount":"123"},
    #| "contentDetails":{"duration":"PT1H2M3S"}},{"id":"demoVideo02"}]}
  let info = @parse.parse_data_api_video(data).unwrap()
  assert_eq(info.video_id, "demoVideo01")
  assert_eq(info.title, "Test")
  assert_eq(info.channel, "Example")
  assert_eq(info.channel_id, "UC0123456789abcdefghij_-")
  assert_eq(info.publish_date, "2026-02-03")
  assert_eq(info.duration_sec, 3723)
  assert_eq(info.views, "9007199254740993")
  assert_eq(info.likes, "123")
  assert_true(info.is_live)
  assert_false(info.is_short)
  assert_eq(info.keywords, ["A", "あ"])
  assert_eq(info.chapters.length(), 2)
  assert_eq(info.chapters[1].timestamp, "1:02:03")
  assert_true(info.captions.is_empty())
}

///|
fn video_duration(iso : String) -> Int {
  let data =
    $|{"items":[{"id":"demoVideo01","snippet":{"title":"Example"},"contentDetails":{"duration":"\{iso}"}}]}
  @parse.parse_data_api_video(data).unwrap().duration_sec
}

///|
test "parse_data_api_video handles each duration component, days and skipped units" {
  for
    pair in [
      ("PT45S", 45),
      ("PT12M5S", 725),
      ("PT1H2M3S", 3723),
      ("PT1H4S", 3604),
      ("PT2H", 7200),
      ("PT1M", 60),
      ("PT0S", 0),
      ("P1D", 86400),
      ("P2DT1M3S", 172863),
      ("PT2147483647S", 2147483647),
    ] {
    let (iso, expected) = pair
    assert_eq(video_duration(iso), expected)
  }
}

///|
test "parse_data_api_video does not invent partial or overflowing durations" {
  for
    invalid in [
      "", "3M", "PT", "P1M", "P1DT", "PT1H2H", "PT1S2M", "PT2M3", "PT-9S", "PT99999999999H",
      "PT2147483648S", "P24856DT23H",
    ] {
    assert_eq(video_duration(invalid), 0)
  }
}

///|
test "parse_data_api_video rejects invalid responses and distinguishes hidden statistics" {
  for
    bad in [
      "{}", "bad json", "{\"items\":[]}", "{\"items\":[{}]}", "{\"error\":{\"message\":\"no\"}}",
    ] {
    assert_eq(@parse.parse_data_api_video(bad), None)
  }
  let data =
    #|{"items":[{"id":"demoVideo01","snippet":{"title":"Example","liveBroadcastContent":"none"},"contentDetails":{"duration":"PT45S"},"statistics":{"viewCount":"0"}}]}
  let info = @parse.parse_data_api_video(data).unwrap()
  assert_false(info.is_live)
  assert_false(info.is_short)
  assert_eq(info.views, "0")
  assert_eq(info.likes, "")
}

///|
test "parse_data_api_channel_id accepts only canonical IDs" {
  let data =
    #|{"items":[{"id":"UCshort"},{"id":"UC0123456789abcdefghij_-"}]}
  assert_eq(
    @parse.parse_data_api_channel_id(data),
    Some("UC0123456789abcdefghij_-"),
  )
  for
    bad in [
      "?", "{}", "{\"items\":[]}", "{\"items\":[{\"id\":\"UCshort\"}]}", "{\"items\":[{\"id\":\"XX0123456789abcdefghij_-\"}]}",
    ] {
    assert_eq(@parse.parse_data_api_channel_id(bad), None)
  }
}

///|
test "format_analytics_report preserves header order, decimal metrics and null cells" {
  let data =
    #|{"columnHeaders":[{"name":"day"},{"name":"views"},{"name":"averageViewPercentage"}],
    #|"rows":[["2026-01-01",100,12.5],["2026-01-02",9007199254740993,null]]}
  let expected = "# YT-ANALYTICS target:channel range:2026-01-01..2026-01-02 rows:2\n" +
    "day\tviews\taverageViewPercentage\n2026-01-01\t100\t12.5\n2026-01-02\t9007199254740993\t\n"
  assert_eq(
    @parse.format_analytics_report(data, "channel", "2026-01-01", "2026-01-02"),
    Ok(expected),
  )
}

///|
test "format_analytics_report escapes controls and accepts empty or omitted rows" {
  let controls =
    #|{"columnHeaders":[{"name":"term"},{"name":"flag"}],"rows":[["a\tb\nc\\d",true]]}
  assert_eq(
    @parse.format_analytics_report(controls, "video\none", "a", "b"),
    Ok(
      "# YT-ANALYTICS target:video\\none range:a..b rows:1\nterm\tflag\na\\tb\\nc\\\\d\ttrue\n",
    ),
  )
  for
    payload in [
      "{\"columnHeaders\":[{\"name\":\"views\"}]}", "{\"columnHeaders\":[{\"name\":\"views\"}],\"rows\":[]}",
    ] {
    assert_eq(
      @parse.format_analytics_report(payload, "x", "a", "b"),
      Ok("# YT-ANALYTICS target:x range:a..b rows:0\nviews\n"),
    )
  }
}

///|
test "format_analytics_report returns the API error and rejects malformed reports" {
  let error =
    #|{"error":{"code":403,"message":"Example restriction"}}
  assert_eq(
    @parse.format_analytics_report(error, "x", "a", "b"),
    Err("Example restriction"),
  )
  for
    bad in [
      "{}", "broken", "{\"columnHeaders\":[]}", "{\"columnHeaders\":[{}]}", "{\"columnHeaders\":[{\"name\":\"x\"}],\"rows\":[[1,2]]}",
      "{\"columnHeaders\":[{\"name\":\"x\"}],\"rows\":{}}", "{\"columnHeaders\":[{\"name\":\"x\"}],\"rows\":[[{}]]}",
    ] {
    assert_true(@parse.format_analytics_report(bad, "x", "a", "b") is Err(_))
  }
}

///|
test "parse_token_file_json extracts only a nonempty single-line top-level string" {
  let example =
    #|{"access_token":"SYNTHETIC_EXAMPLE","expires_in":30}
  assert_eq(@parse.parse_token_file_json(example), Some("SYNTHETIC_EXAMPLE"))
  for
    bad in [
      "bad", "{}", "{\"refresh_token\":\"EXAMPLE\"}", "{\"access_token\":1}", "{\"access_token\":null}",
      "{\"access_token\":\"\"}", "{\"access_token\":\"   \"}", "{\"access_token\":\"bad\\nheader\"}",
      "{\"nested\":{\"access_token\":\"ignore\"}}",
    ] {
    assert_eq(@parse.parse_token_file_json(bad), None)
  }
}

///|
test "extract_channel_id_from_html requires the complete channel ID value" {
  let id = "UC0123456789abcdefghij_-"
  assert_eq(
    @parse.extract_channel_id_from_html("{\"externalId\":\"\{id}.bad\"}"),
    None,
  )
  assert_eq(@parse.extract_channel_id_from_html("/channel/\{id}!extra"), None)
  assert_eq(
    @parse.extract_channel_id_from_html("?other_channel_id=\{id}"),
    None,
  )
  assert_eq(
    @parse.extract_channel_id_from_html("?channel_id=\{id}#feed"),
    Some(id),
  )
}

///|
test "parse_channel_feed_xml only treats an actual Shorts path as a short" {
  let xml =
    #|<feed><title>Example</title>
    #|<entry><yt:videoId>demoVideo01</yt:videoId><link href="https://www.youtube.com/watch?v=demoVideo01&amp;next=/shorts/demoVideo02"/></entry>
    #|<entry><yt:videoId>demoVideo02</yt:videoId><link href="/shorts/demoVideo02?feature=feed"/></entry>
    #|</feed>
  let videos = @parse.parse_channel_feed_xml(xml).unwrap().videos
  assert_false(videos[0].is_short)
  assert_true(videos[1].is_short)
}

///|
test "parse_watch_html avoids unrelated variable names and parses direct Short metadata" {
  let html =
    #|other_ytInitialPlayerResponse = {"videoDetails":{"title":"unrelated"}};
    #|ytInitialPlayerResponse = {"videoDetails":{"title":"wanted","isShort":true}};
  let info = @parse.parse_watch_html(html, "demoVideo01").unwrap()
  assert_eq(info.title, "wanted")
  assert_true(info.is_short)
}

///|
test "format_transcript retains every complete cue that fits before the footer" {
  let cues : Array[@parse.TranscriptCue] = [
    { start_ms: 0, dur_ms: 500, text: "A", },
    { start_ms: 1000, dur_ms: 500, text: "B", },
    { start_ms: 2000, dur_ms: 500, text: "long".repeat(15), },
  ]
  let expected = "[00:00] A\n[00:01] B\n# truncated"
  let rendered = @parse.format_transcript(
    "v",
    track_for("ja"),
    cues,
    max_chars=expected.char_length(),
  )
  assert_eq(rendered, expected)
}

///|
test "extract_json_after_marker supports a bare variable before an assignment" {
  assert_eq(
    @parse.extract_json_after_marker("var value \n = {\"ok\":1};", "value"),
    Some("{\"ok\":1}"),
  )
  assert_eq(
    @parse.extract_json_after_marker("var value = null; other = {};", "value"),
    None,
  )
}
