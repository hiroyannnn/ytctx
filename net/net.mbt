///|
pub(all) struct HttpResponse {
  status : Int
  body : String
}

///|
fn to_cstr(s : String) -> Bytes {
  @utf8.encode(s) + Bytes::make(1, (0).to_byte())
}

///|
#borrow(url, headers_lf, out_status)
extern "C" fn c_http_get(
  url : Bytes,
  headers_lf : Bytes,
  timeout_sec : Int,
  follow_redirects : Int,
  out_status : FixedArray[Int],
) -> Bytes = "ytctx_http_get"

///|
#borrow(path, out_ok)
extern "C" fn c_read_file(path : Bytes, out_ok : FixedArray[Int]) -> Bytes = "ytctx_read_file"

///|
#borrow(out_ok)
extern "C" fn c_read_stdin_secret(out_ok : FixedArray[Int]) -> Bytes = "ytctx_read_stdin_secret"

///|
#borrow(data)
extern "C" fn c_write_stderr(data : Bytes, len : Int) -> Unit = "ytctx_write_stderr"

///|
extern "C" fn c_utc_date_offset(days_ago : Int) -> Bytes = "ytctx_utc_date_offset"

///|
extern "C" fn c_exit(code : Int) -> Unit = "ytctx_exit"

///|
fn has_header_ctl(s : String) -> Bool {
  for ch in s {
    let c = ch.to_int()
    if ch == '\r' || ch == '\n' || c == 0 {
      return true
    }
  }
  false
}

///|
/// Perform an HTTPS-only GET request.
/// Rejects non-https URLs and headers containing CR/LF/NUL to prevent SSRF & header injection.
/// `status >= 200` is the HTTP response status; `status < 0` indicates a transport/validation error.
pub fn http_get(
  url : String,
  headers? : Array[String] = [],
  timeout_sec? : Int = 20,
  follow_redirects? : Bool = false,
) -> HttpResponse {
  if !url.has_prefix("https://") || has_header_ctl(url) {
    return { status: -105, body: "", }
  }
  let hbuf = StringBuilder()
  for i = 0; i < headers.length(); i = i + 1 {
    if has_header_ctl(headers[i]) {
      return { status: -106, body: "", }
    }
    if i > 0 {
      hbuf.write_char('\n')
    }
    hbuf.write_string(headers[i])
  }
  let status : FixedArray[Int] = [0]
  let raw = c_http_get(
    to_cstr(url),
    to_cstr(hbuf.to_string()),
    timeout_sec,
    if follow_redirects { 1 } else { 0 },
    status,
  )
  { status: status[0], body: @utf8.decode_lossy(raw), }
}

///|
pub fn read_file_to_string(path : String) -> String? {
  let ok : FixedArray[Int] = [0]
  let raw = c_read_file(to_cstr(path), ok)
  if ok[0] != 0 {
    Some(@utf8.decode_lossy(raw))
  } else {
    None
  }
}

///|
/// Read a bounded secret (<= 8 KiB) from stdin (e.g. piped from Keychain / 1Password CLI).
pub fn read_stdin_secret() -> String? {
  let ok : FixedArray[Int] = [0]
  let raw = c_read_stdin_secret(ok)
  if ok[0] != 0 {
    Some(@utf8.decode_lossy(raw))
  } else {
    None
  }
}

///|
pub fn write_stderr(msg : String) -> Unit {
  let data = @utf8.encode(msg)
  c_write_stderr(data, data.length())
}

///|
pub fn utc_date_days_ago(days_ago : Int) -> String {
  @utf8.decode_lossy(c_utc_date_offset(days_ago))
}

///|
pub fn exit_process(code : Int) -> Unit {
  c_exit(code)
}

///|
/// URL percent-encoding for query parameter values (RFC 3986 unreserved chars kept).
pub fn url_encode(s : String) -> String {
  let bytes = @utf8.encode(s)
  let hex = "0123456789ABCDEF".to_array()
  let buf = StringBuilder()
  for i = 0; i < bytes.length(); i = i + 1 {
    let b = bytes[i].to_int()
    let is_unreserved = (b >= 65 && b <= 90) ||
      (b >= 97 && b <= 122) ||
      (b >= 48 && b <= 57) ||
      b == 45 ||
      b == 95 ||
      b == 46 ||
      b == 126
    if is_unreserved {
      buf.write_char(b.unsafe_to_char())
    } else {
      buf.write_char('%')
      buf.write_char(hex[(b >> 4) & 0xF])
      buf.write_char(hex[b & 0xF])
    }
  }
  buf.to_string()
}
