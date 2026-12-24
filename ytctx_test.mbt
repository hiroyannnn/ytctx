///|
test "run_cli version, help, and argument validation" {
  let (c1, o1) = @ytctx.run_cli(["version"])
  assert_eq(c1, 0)
  assert_true(o1.contains("ytctx 0.1.2"))

  let (c2, o2) = @ytctx.run_cli(["help"])
  assert_eq(c2, 0)
  assert_true(o2.contains("ytctx video"))
  assert_true(o2.contains("ytctx transcript"))
  assert_true(o2.contains("ytctx channel"))
  assert_true(o2.contains("ytctx analytics"))

  let (e1, _) = @ytctx.run_cli(["video", "not-valid"])
  assert_eq(e1, 2)

  let (e2, _) = @ytctx.run_cli(["transcript", "dQw4w9WgXcQ", "--lang"])
  assert_eq(e2, 2)

  let (e3, _) = @ytctx.run_cli(["channel", "--limit", "abc", "@handle"])
  assert_eq(e3, 2)

  let (e4, _) = @ytctx.run_cli(["analytics", "--start", "2026/01/01"])
  assert_eq(e4, 2)

  let (e5, o5) = @ytctx.run_cli([
    "analytics", "--token-file", "/tmp/ytctx_missing_token_file_xyz.json",
  ])
  assert_eq(e5, 2)
  assert_true(o5.contains("--token-stdin"))
  assert_true(o5.contains("plaintext"))
}

///|
test "parse_oauth_token_input handles raw token, JSON token, and rejects injection" {
  assert_eq(
    @ytctx.parse_oauth_token_input("ya29.test-token_123\r\n"),
    Some("ya29.test-token_123"),
  )
  assert_eq(
    @ytctx.parse_oauth_token_input("{\"access_token\":\"ya29.json-token\"}\n"),
    Some("ya29.json-token"),
  )
  assert_eq(@ytctx.parse_oauth_token_input(""), None)
  assert_eq(@ytctx.parse_oauth_token_input("   \n"), None)
  assert_eq(@ytctx.parse_oauth_token_input("ya29.a\nX-Evil: 1"), None)
  assert_eq(@ytctx.parse_oauth_token_input("ya29.a b"), None)
}

///|
test "sanitize_untrusted_text strips ANSI escapes, Bidi overrides, and Unicode Tag chars" {
  let dirty = "hello\u{001B}[31m world\u{001B}[0m\t\u{202E}bidi\u{E0001}\u{E0041}\n🎶\u{001B}]52;c;abc\u{0007}ok"
  assert_eq(@ytctx.sanitize_untrusted_text(dirty), "hello world\tbidi\n🎶ok")
}

///|
test "run_cli transcript --file missing path returns exit code 1" {
  let (c, out) = @ytctx.run_cli([
    "transcript", "--file", "/tmp/ytctx_missing_captions_xyz.xml",
  ])
  assert_eq(c, 1)
  assert_true(out.contains("cannot read transcript file"))
}

///|
test "run_cli rejects impossible calendar dates, reversed ranges, extra analytics args, and SSRF URLs" {
  let (c1, _) = @ytctx.run_cli(["analytics", "--start", "2026-02-30"])
  assert_eq(c1, 2)
  let (c2, _) = @ytctx.run_cli([
    "analytics", "--start", "2026-03-10", "--end", "2026-03-01",
  ])
  assert_eq(c2, 2)
  let (c3, _) = @ytctx.run_cli(["analytics", "channel", "extra_target"])
  assert_eq(c3, 2)
  let (c4, _) = @ytctx.run_cli(["channel", "https://169.254.169.254/latest"])
  assert_eq(c4, 2)
  let (c5, _) = @ytctx.run_cli([
    "video", "https://evil.example.com/watch?v=dQw4w9WgXcQ",
  ])
  assert_eq(c5, 2)
}

///|
test "net http_get rejects non-https URLs and header injection" {
  let r1 = @net.http_get("file:///etc/passwd")
  assert_eq(r1.status, -105)
  let r2 = @net.http_get("http://www.youtube.com/")
  assert_eq(r2.status, -105)
  let r3 = @net.http_get("https://www.youtube.com/", headers=["X-A: 1\nX-B: 2"])
  assert_eq(r3.status, -106)
}

///|
test "run_cli accepts subcommand --help" {
  let (c1, o1) = @ytctx.run_cli(["channel", "--help"])
  assert_eq(c1, 0)
  assert_true(o1.contains("ytctx channel"))
  let (c2, o2) = @ytctx.run_cli(["video", "--help"])
  assert_eq(c2, 0)
  assert_true(o2.contains("ytctx video"))
}
