///|
test "Canvas scoped helpers typecheck cleanly for raising and non-raising closures" {
  let check_non_raising = fn(c : @AndroidGraphics.Canvas) -> Int32 {
    c.with_save(() => 42)
  }
  let check_raising = fn(c : @AndroidGraphics.Canvas) -> Int32 raise {
    c.with_translate(1.0F, 2.0F, () => {
      c.with_clip_rect(0.0F, 0.0F, 10.0F, 10.0F, () => {
        if false {
          fail("unreachable")
        }
        7
      })
    })
  }
  ignore(check_non_raising)
  ignore(check_raising)
}
