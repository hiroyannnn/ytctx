///|
test "parse_video_id supports raw IDs and all YouTube URL shapes" {
  assert_eq(@urlid.parse_video_id("dQw4w9WgXcQ"), Some("dQw4w9WgXcQ"))
  assert_eq(
    @urlid.parse_video_id("https://www.youtube.com/watch?v=dQw4w9WgXcQ&t=42s"),
    Some("dQw4w9WgXcQ"),
  )
  assert_eq(
    @urlid.parse_video_id("https://youtu.be/dQw4w9WgXcQ?si=abc"),
    Some("dQw4w9WgXcQ"),
  )
  assert_eq(
    @urlid.parse_video_id(
      "https://www.youtube.com/shorts/AbCdEfGhIjK?feature=share",
    ),
    Some("AbCdEfGhIjK"),
  )
  assert_eq(
    @urlid.parse_video_id(
      "https://studio.youtube.com/video/AbCdEfGhIjK/analytics/tab-reach",
    ),
    Some("AbCdEfGhIjK"),
  )
  assert_eq(@urlid.parse_video_id("invalid"), None)
  assert_eq(@urlid.parse_video_id("not/a/video"), None)
  // Unrelated domains and fragments must be rejected
  assert_eq(
    @urlid.parse_video_id("https://evil.example.com/watch?v=dQw4w9WgXcQ"),
    None,
  )
  assert_eq(
    @urlid.parse_video_id("https://www.youtube.com/about#?v=dQw4w9WgXcQ"),
    None,
  )
  // Non-YouTube or non-HTTPS URLs must be rejected by channel parser & allowlist
  assert_eq(@urlid.parse_channel_ref("https://169.254.169.254/latest"), None)
  assert_eq(
    @urlid.parse_channel_ref("http://www.youtube.com/@GoogleDevelopers"),
    None,
  )
  assert_true(
    @urlid.is_allowed_youtube_url("https://www.youtube.com/api/timedtext?v=abc"),
  )
  assert_false(@urlid.is_allowed_youtube_url("file:///etc/passwd"))
  assert_false(
    @urlid.is_allowed_youtube_url("https://evil.example.com/api/timedtext"),
  )
}

///|
test "parse_channel_ref supports UC IDs, handles, and URLs" {
  let uc = "UC_x5XG1OV2P6uZZ5FSM9Ttw"
  assert_eq(
    @urlid.parse_channel_ref(uc),
    Some(@urlid.ChannelRef::ChannelId(uc)),
  )
  assert_eq(
    @urlid.parse_channel_ref(
      "https://www.youtube.com/channel/UC_x5XG1OV2P6uZZ5FSM9Ttw/videos",
    ),
    Some(@urlid.ChannelRef::ChannelId(uc)),
  )
  assert_eq(
    @urlid.parse_channel_ref("@GoogleDevelopers"),
    Some(@urlid.ChannelRef::Handle("GoogleDevelopers")),
  )
  assert_eq(
    @urlid.parse_channel_ref("https://www.youtube.com/@GoogleDevelopers/shorts"),
    Some(@urlid.ChannelRef::Handle("GoogleDevelopers")),
  )
}
