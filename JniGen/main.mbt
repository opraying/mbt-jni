///|
fn main {
  let code = @JniTools.run_generate(@env.args())
  if code != 0 {
    @env.exit(code)
  }
}
