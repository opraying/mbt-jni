///|
/// port-status: smoke
test "media player starts with no video" {
  if !@JniHarness.on_device() {
    return
  }
  let player = @AndroidMedia.MediaPlayer::new()
  assert_eq(player.get_video_width(), 0)
  assert_eq(player.get_video_height(), 0)
}
