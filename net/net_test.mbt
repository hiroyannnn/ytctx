///|
test "url_encode preserves unreserved and encodes reserved/UTF-8" {
  assert_eq(@net.url_encode("abc-123_4.5~"), "abc-123_4.5~")
  assert_eq(@net.url_encode("a b&c=d"), "a%20b%26c%3Dd")
  assert_eq(@net.url_encode("2026-01-01"), "2026-01-01")
}

///|
test "read_file_to_string returns None for missing file" {
  assert_eq(
    @net.read_file_to_string("/tmp/ytctx_nonexistent_file_12345.txt"),
    None,
  )
}
