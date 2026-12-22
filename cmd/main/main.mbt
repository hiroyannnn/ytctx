///|
fn main {
  let raw = @env.args()
  let args : Array[String] = []
  for i = 1; i < raw.length(); i = i + 1 {
    args.push(raw[i])
  }
  let (code, output) = @lib.run_cli(args)
  if code != 0 {
    if !output.is_empty() {
      @net.write_stderr(output)
    }
    @net.exit_process(code)
  }
  if !output.is_empty() {
    if output.has_suffix("\n") {
      let chars = output.to_array()
      let buf = StringBuilder()
      for i = 0; i < chars.length() - 1; i = i + 1 {
        buf.write_char(chars[i])
      }
      println(buf.to_string())
    } else {
      println(output)
    }
  }
}
