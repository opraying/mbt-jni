///|
fn boom() -> Int32 {
  let xs = [1]
  xs[3]
}

///|
fn build(_activity : @AndroidApp.Activity) -> Unit {
  ignore(boom())
}

///|
fn init {
  @JniRuntime.app(@AndroidApp.life(on_create=build))
}
