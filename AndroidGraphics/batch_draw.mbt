///|
/// - **Overlay**: builder-values

///|
pub const DRAW_OP_SAVE : Int32 = 1

///|
pub const DRAW_OP_RESTORE : Int32 = 2

///|
pub const DRAW_OP_TRANSLATE : Int32 = 3

///|
pub const DRAW_OP_SCALE : Int32 = 4

///|
pub const DRAW_OP_ROTATE : Int32 = 5

///|
pub const DRAW_OP_CLIP_RECT : Int32 = 6

///|
pub const DRAW_OP_CLIP_ROUND_RECT : Int32 = 7

///|
pub const DRAW_OP_FILL_RECT : Int32 = 16

///|
pub const DRAW_OP_STROKE_RECT : Int32 = 17

///|
pub const DRAW_OP_FILL_ROUND_RECT : Int32 = 18

///|
pub const DRAW_OP_STROKE_ROUND_RECT : Int32 = 19

///|
pub const DRAW_OP_DRAW_LINE : Int32 = 20

///|
pub const DRAW_OP_DRAW_CIRCLE : Int32 = 21

///|
pub const DRAW_OP_CLEAR_RECT : Int32 = 22

///|
pub const DRAW_OP_DRAW_TEXT : Int32 = 32

///|
pub const DRAW_OP_DRAW_BITMAP_RGBA : Int32 = 33

///|
pub const FONT_FLAG_REGULAR : Int32 = 0

///|
pub const FONT_FLAG_BOLD : Int32 = 1

///|
pub const FONT_FLAG_ITALIC : Int32 = 2

///|
pub const FONT_FAMILY_SANS : Int32 = 0

///|
pub const FONT_FAMILY_SERIF : Int32 = 4

///|
pub const FONT_FAMILY_MONO : Int32 = 8

///|
pub const TEXT_METRICS_STRIDE_BYTES : Int32 = 36

///|
fn push_u8(buf : Array[Byte], v : Int32) -> Unit {
  buf.push((v & 0xFF).to_byte())
}

///|
fn push_i32_le(buf : Array[Byte], v : Int32) -> Unit {
  let u = v.reinterpret_as_uint()
  buf.push((u & 0xFFU).to_byte())
  buf.push(((u >> 8) & 0xFFU).to_byte())
  buf.push(((u >> 16) & 0xFFU).to_byte())
  buf.push(((u >> 24) & 0xFFU).to_byte())
}

///|
fn push_f32_le(buf : Array[Byte], v : Float) -> Unit {
  let u = v.reinterpret_as_uint()
  buf.push((u & 0xFFU).to_byte())
  buf.push(((u >> 8) & 0xFFU).to_byte())
  buf.push(((u >> 16) & 0xFFU).to_byte())
  buf.push(((u >> 24) & 0xFFU).to_byte())
}

///|
fn encode_utf8_bytes(s : String) -> Array[Byte] {
  let out : Array[Byte] = []
  for c in s {
    let cp = c.to_int()
    if cp < 0x80 {
      out.push(cp.to_byte())
    } else if cp < 0x800 {
      out.push((0xC0 | (cp >> 6)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else if cp < 0x10000 {
      out.push((0xE0 | (cp >> 12)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    } else {
      out.push((0xF0 | (cp >> 18)).to_byte())
      out.push((0x80 | ((cp >> 12) & 0x3F)).to_byte())
      out.push((0x80 | ((cp >> 6) & 0x3F)).to_byte())
      out.push((0x80 | (cp & 0x3F)).to_byte())
    }
  }
  out
}

///|
fn push_utf8_len_prefixed(buf : Array[Byte], s : String) -> Unit {
  let utf8 = encode_utf8_bytes(s)
  push_i32_le(buf, utf8.length())
  for b in utf8 {
    buf.push(b)
  }
}

///|
fn read_i32_le(bytes : Bytes, offset : Int32) -> Int32 {
  let b0 = bytes[offset].to_int().reinterpret_as_uint()
  let b1 = bytes[offset + 1].to_int().reinterpret_as_uint() << 8
  let b2 = bytes[offset + 2].to_int().reinterpret_as_uint() << 16
  let b3 = bytes[offset + 3].to_int().reinterpret_as_uint() << 24
  (b0 | b1 | b2 | b3).reinterpret_as_int()
}

///|
fn read_f32_le(bytes : Bytes, offset : Int32) -> Float {
  let b0 = bytes[offset].to_int().reinterpret_as_uint()
  let b1 = bytes[offset + 1].to_int().reinterpret_as_uint() << 8
  let b2 = bytes[offset + 2].to_int().reinterpret_as_uint() << 16
  let b3 = bytes[offset + 3].to_int().reinterpret_as_uint() << 24
  Float::reinterpret_from_uint(b0 | b1 | b2 | b3)
}

///|
/// Little-endian binary command buffer for single-JNI-crossing Canvas drawing.
pub struct DrawBatch {
  priv buf : Array[Byte]
  priv mut ops : Int32
}

///|
/// Creates an empty `DrawBatch` command encoder.
pub fn DrawBatch::new(initial_capacity~ : Int32 = 256) -> DrawBatch {
  let cap = if initial_capacity > 0 { initial_capacity } else { 64 }
  { buf: Array(capacity=cap), ops: 0, }
}

///|
/// Resets the command buffer for reuse on the next frame without reallocating.
pub fn DrawBatch::clear(self : DrawBatch) -> Unit {
  self.buf.clear()
  self.ops = 0
}

///|
/// Current encoded byte length.
pub fn DrawBatch::byte_length(self : DrawBatch) -> Int32 {
  self.buf.length()
}

///|
/// Number of draw/state commands encoded since construction or `clear()`.
pub fn DrawBatch::op_count(self : DrawBatch) -> Int32 {
  self.ops
}

///|
/// Copies the encoded command stream into an immutable `Bytes`.
pub fn DrawBatch::to_bytes(self : DrawBatch) -> Bytes {
  Bytes::from_array(self.buf[:])
}

///|
/// Writes the encoded commands into `dst` starting at offset `0` and returns the
/// byte count, or `-1` if `dst.capacity()` is smaller than `self.byte_length()`.
pub fn DrawBatch::write_to_direct_buffer(
  self : DrawBatch,
  dst : @JniRuntime.DirectBuffer,
) -> Int32 {
  let n = self.buf.length()
  if n == 0 {
    return 0
  }
  if n > dst.capacity() {
    return -1
  }
  let bytes = self.to_bytes()
  if dst.write_bytes(0, bytes) {
    n
  } else {
    -1
  }
}

///|
pub fn DrawBatch::save(self : DrawBatch) -> Unit {
  push_u8(self.buf, DRAW_OP_SAVE)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::restore(self : DrawBatch) -> Unit {
  push_u8(self.buf, DRAW_OP_RESTORE)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::translate(self : DrawBatch, dx : Float, dy : Float) -> Unit {
  push_u8(self.buf, DRAW_OP_TRANSLATE)
  push_f32_le(self.buf, dx)
  push_f32_le(self.buf, dy)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::scale(self : DrawBatch, sx : Float, sy : Float) -> Unit {
  push_u8(self.buf, DRAW_OP_SCALE)
  push_f32_le(self.buf, sx)
  push_f32_le(self.buf, sy)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::rotate(
  self : DrawBatch,
  degrees : Float,
  px~ : Float = 0.0,
  py~ : Float = 0.0,
) -> Unit {
  push_u8(self.buf, DRAW_OP_ROTATE)
  push_f32_le(self.buf, degrees)
  push_f32_le(self.buf, px)
  push_f32_le(self.buf, py)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::clip_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
) -> Unit {
  push_u8(self.buf, DRAW_OP_CLIP_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::clip_round_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
  rx : Float,
  ry : Float,
) -> Unit {
  push_u8(self.buf, DRAW_OP_CLIP_ROUND_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  push_f32_le(self.buf, rx)
  push_f32_le(self.buf, ry)
  self.ops = self.ops + 1
}

///|
/// Clears the given rectangle to transparent (`PorterDuff.Mode.CLEAR`) inside
/// the single-JNI `DrawBatch` buffer.
pub fn DrawBatch::clear_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
) -> Unit {
  push_u8(self.buf, DRAW_OP_CLEAR_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::fill_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
  argb : Int32,
) -> Unit {
  push_u8(self.buf, DRAW_OP_FILL_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  push_i32_le(self.buf, argb)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::stroke_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
  stroke_width : Float,
  argb : Int32,
) -> Unit {
  push_u8(self.buf, DRAW_OP_STROKE_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  push_f32_le(self.buf, stroke_width)
  push_i32_le(self.buf, argb)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::fill_round_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
  rx : Float,
  ry : Float,
  argb : Int32,
) -> Unit {
  push_u8(self.buf, DRAW_OP_FILL_ROUND_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  push_f32_le(self.buf, rx)
  push_f32_le(self.buf, ry)
  push_i32_le(self.buf, argb)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::stroke_round_rect(
  self : DrawBatch,
  left : Float,
  top : Float,
  right : Float,
  bottom : Float,
  rx : Float,
  ry : Float,
  stroke_width : Float,
  argb : Int32,
) -> Unit {
  push_u8(self.buf, DRAW_OP_STROKE_ROUND_RECT)
  push_f32_le(self.buf, left)
  push_f32_le(self.buf, top)
  push_f32_le(self.buf, right)
  push_f32_le(self.buf, bottom)
  push_f32_le(self.buf, rx)
  push_f32_le(self.buf, ry)
  push_f32_le(self.buf, stroke_width)
  push_i32_le(self.buf, argb)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::draw_line(
  self : DrawBatch,
  x0 : Float,
  y0 : Float,
  x1 : Float,
  y1 : Float,
  stroke_width : Float,
  argb : Int32,
) -> Unit {
  push_u8(self.buf, DRAW_OP_DRAW_LINE)
  push_f32_le(self.buf, x0)
  push_f32_le(self.buf, y0)
  push_f32_le(self.buf, x1)
  push_f32_le(self.buf, y1)
  push_f32_le(self.buf, stroke_width)
  push_i32_le(self.buf, argb)
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::draw_circle(
  self : DrawBatch,
  cx : Float,
  cy : Float,
  radius : Float,
  argb : Int32,
  stroke_width~ : Float = 0.0,
  stroke~ : Bool = false,
) -> Unit {
  push_u8(self.buf, DRAW_OP_DRAW_CIRCLE)
  push_f32_le(self.buf, cx)
  push_f32_le(self.buf, cy)
  push_f32_le(self.buf, radius)
  push_f32_le(self.buf, stroke_width)
  push_i32_le(self.buf, argb)
  push_u8(self.buf, if stroke { 1 } else { 0 })
  self.ops = self.ops + 1
}

///|
pub fn DrawBatch::draw_text(
  self : DrawBatch,
  text : String,
  x : Float,
  y : Float,
  text_size : Float,
  argb : Int32,
  font_flags~ : Int32 = 0,
) -> Unit {
  push_u8(self.buf, DRAW_OP_DRAW_TEXT)
  push_f32_le(self.buf, x)
  push_f32_le(self.buf, y)
  push_f32_le(self.buf, text_size)
  push_i32_le(self.buf, argb)
  push_u8(self.buf, font_flags & 0x0F)
  push_utf8_len_prefixed(self.buf, text)
  self.ops = self.ops + 1
}

///|
/// Appends an RGBA8888 bitmap blit command. Returns `false` and appends nothing
/// if `img_width <= 0`, `img_height <= 0`, or `rgba.length() != img_width * img_height * 4`.
pub fn DrawBatch::draw_bitmap_rgba(
  self : DrawBatch,
  rgba : Bytes,
  img_width : Int32,
  img_height : Int32,
  dst_left : Float,
  dst_top : Float,
  dst_right : Float,
  dst_bottom : Float,
  alpha~ : Int32 = 255,
) -> Bool {
  let expected = match rgba_expected_byte_len(img_width, img_height) {
    Some(n) => n
    None => return false
  }
  if rgba.length() != expected {
    return false
  }
  let clamped_alpha = if alpha < 0 {
    0
  } else if alpha > 255 {
    255
  } else {
    alpha
  }
  push_u8(self.buf, DRAW_OP_DRAW_BITMAP_RGBA)
  push_f32_le(self.buf, dst_left)
  push_f32_le(self.buf, dst_top)
  push_f32_le(self.buf, dst_right)
  push_f32_le(self.buf, dst_bottom)
  push_i32_le(self.buf, img_width)
  push_i32_le(self.buf, img_height)
  push_u8(self.buf, clamped_alpha)
  push_i32_le(self.buf, expected)
  for i = 0; i < expected; i = i + 1 {
    self.buf.push(rgba[i])
  }
  self.ops = self.ops + 1
  true
}

///|
let m_canvas_bridge_execute_buffer : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"mbt/runtime/MbtCanvasBridge", b"executeBuffer", b"(Landroid/graphics/Canvas;Ljava/nio/ByteBuffer;I)I",
  true,
)

///|
let m_canvas_bridge_measure_text_batch_into : @JniRuntime.MemberCell = @JniRuntime.MemberCell::make(
  b"mbt/runtime/MbtCanvasBridge", b"measureTextBatchInto", b"(Ljava/nio/ByteBuffer;ILjava/nio/ByteBuffer;)I",
  true,
)

///|
priv struct ScratchDirectBuf {
  mut buf : @JniRuntime.DirectBuffer?
}

///|
let draw_scratch_buf : ScratchDirectBuf = { buf: None, }

///|
let text_req_scratch_buf : ScratchDirectBuf = { buf: None, }

///|
let text_out_scratch_buf : ScratchDirectBuf = { buf: None, }

///|
fn next_scratch_capacity(needed : Int32) -> Int32 {
  let mut cap = 4096
  while cap < needed && cap < 0x4000_0000 {
    cap = cap * 2
  }
  if cap < needed {
    needed
  } else {
    cap
  }
}

///|
fn ensure_scratch_buffer(
  slot : ScratchDirectBuf,
  needed : Int32,
) -> @JniRuntime.DirectBuffer raise @JniRuntime.JniError {
  let min_need = if needed > 0 { needed } else { 1 }
  match slot.buf {
    Some(existing) if existing.capacity() >= min_need => existing
    _ => {
      let cap = next_scratch_capacity(min_need)
      match @JniRuntime.DirectBuffer::alloc(cap) {
        Some(fresh) => {
          slot.buf = Some(fresh)
          fresh
        }
        None => {
          @JniRuntime.check_jni()
          raise @JniRuntime.Missing
        }
      }
    }
  }
}

///|
/// Executes a direct `ByteBuffer` containing encoded `DrawBatch` commands onto
/// `self` in a **single JNI call**. Returns the number of commands executed.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Canvas::execute_batch_buffer(
  self : Canvas,
  buffer : @JniRuntime.DirectBuffer,
  length? : Int32,
) -> Int32 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let n = match length {
    Some(v) => v
    None => buffer.capacity()
  }
  if n < 0 || n > buffer.capacity() {
    raise @JniRuntime.Missing
  }
  if n == 0 {
    return 0
  }
  let canvas_obj = self.as_jobject()
  let buf_obj = buffer.as_jobject()
  let args = m_canvas_bridge_execute_buffer.borrow_args(3)
  args.set_obj(0, canvas_obj)
  args.set_obj(1, buf_obj)
  args.set_i32(2, n)
  let executed = m_canvas_bridge_execute_buffer.invoke_static_i32(args)
  m_canvas_bridge_execute_buffer.release_args()
  @JniRuntime.keepalive(canvas_obj)
  @JniRuntime.keepalive(buf_obj)
  @JniRuntime.check_jni()
  if executed < 0 {
    raise @JniRuntime.Missing
  }
  executed
}

///|
/// Executes a `Bytes` command buffer onto `self` in a **single JNI call** via a
/// reusable scratch `DirectBuffer`. Returns the number of commands executed.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn Canvas::execute_batch_bytes(
  self : Canvas,
  commands : Bytes,
) -> Int32 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let n = commands.length()
  if n == 0 {
    return 0
  }
  let scratch = ensure_scratch_buffer(draw_scratch_buf, n)
  if !scratch.write_bytes(0, commands) {
    raise @JniRuntime.Missing
  }
  self.execute_batch_buffer(scratch, length=n)
}

///|
/// Executes `batch` onto `self` in a **single JNI call**.
/// Returns the number of commands executed.
pub fn Canvas::execute_batch(
  self : Canvas,
  batch : DrawBatch,
) -> Int32 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let n = batch.byte_length()
  if n == 0 {
    return 0
  }
  self.execute_batch_bytes(batch.to_bytes())
}

///|
/// One text-measurement query in a `measure_text_batch` call.
pub(all) struct TextMeasureRequest {
  text : String
  text_size : Float
  max_width : Float
  font_flags : Int32
  include_pad : Bool
}

///|
pub impl Eq for TextMeasureRequest with fn equal(self, other) {
  self.text == other.text &&
  self.text_size == other.text_size &&
  self.max_width == other.max_width &&
  self.font_flags == other.font_flags &&
  self.include_pad == other.include_pad
}

///|
pub extend TextMeasureRequest with Eq::{equal, not_equal}

///|
pub impl Show for TextMeasureRequest with fn output(self, logger) {
  logger.write_string(
    "TextMeasureRequest(text=\{self.text}, size=\{self.text_size}, max_width=\{self.max_width}, flags=\{self.font_flags}, pad=\{self.include_pad})",
  )
}

///|
pub extend TextMeasureRequest with Show::{output, to_string}

///|
/// Constructs a `TextMeasureRequest`. When `max_width <= 0.0`, measures on a
/// single line using `Paint.measureText` + `Paint.FontMetrics`; when
/// `max_width > 0.0`, wraps using `StaticLayout`.
pub fn TextMeasureRequest::new(
  text : String,
  text_size : Float,
  max_width~ : Float = 0.0,
  bold~ : Bool = false,
  italic~ : Bool = false,
  family~ : Int32 = 0,
  include_pad~ : Bool = false,
) -> TextMeasureRequest {
  let mut flags = family & 0x0C
  if bold {
    flags = flags | FONT_FLAG_BOLD
  }
  if italic {
    flags = flags | FONT_FLAG_ITALIC
  }
  { text, text_size, max_width, font_flags: flags, include_pad, }
}

///|
/// Font and layout metrics returned for one `TextMeasureRequest`.
pub(all) struct TextMetrics {
  width : Float
  height : Float
  ascent : Float
  descent : Float
  leading : Float
  top : Float
  bottom : Float
  baseline : Float
  line_count : Int32
}

///|
pub impl Eq for TextMetrics with fn equal(self, other) {
  self.width == other.width &&
  self.height == other.height &&
  self.ascent == other.ascent &&
  self.descent == other.descent &&
  self.leading == other.leading &&
  self.top == other.top &&
  self.bottom == other.bottom &&
  self.baseline == other.baseline &&
  self.line_count == other.line_count
}

///|
pub extend TextMetrics with Eq::{equal, not_equal}

///|
pub impl Show for TextMetrics with fn output(self, logger) {
  logger.write_string(
    "TextMetrics(width=\{self.width}, height=\{self.height}, ascent=\{self.ascent}, descent=\{self.descent}, lines=\{self.line_count})",
  )
}

///|
pub extend TextMetrics with Show::{output, to_string}

///|
/// Encodes `requests` into the little-endian binary format expected by
/// `MbtCanvasBridge.measureTextBatchInto`.
pub fn encode_text_measure_batch(
  requests : ArrayView[TextMeasureRequest],
) -> Bytes {
  let buf : Array[Byte] = Array(capacity=4 + requests.length() * 24)
  push_i32_le(buf, requests.length())
  for req in requests {
    push_f32_le(buf, req.text_size)
    push_f32_le(buf, req.max_width)
    let pad_bit = if req.include_pad { 0x10 } else { 0 }
    push_u8(buf, (req.font_flags & 0x0F) | pad_bit)
    push_utf8_len_prefixed(buf, req.text)
  }
  Bytes::from_array(buf[:])
}

///|
/// Decodes `count` fixed-stride (36-byte) `TextMetrics` records from `bytes`.
/// Returns `None` if `count < 0` or `bytes.length() < count * 36`.
pub fn decode_text_metrics_batch(
  bytes : Bytes,
  count : Int32,
) -> Array[TextMetrics]? {
  if count < 0 {
    return None
  }
  let needed = count.to_int64() * TEXT_METRICS_STRIDE_BYTES.to_int64()
  if needed > bytes.length().to_int64() {
    return None
  }
  let out : Array[TextMetrics] = Array(capacity=count)
  for i = 0; i < count; i = i + 1 {
    let off = i * TEXT_METRICS_STRIDE_BYTES
    out.push({
      width: read_f32_le(bytes, off),
      height: read_f32_le(bytes, off + 4),
      ascent: read_f32_le(bytes, off + 8),
      descent: read_f32_le(bytes, off + 12),
      leading: read_f32_le(bytes, off + 16),
      top: read_f32_le(bytes, off + 20),
      bottom: read_f32_le(bytes, off + 24),
      baseline: read_f32_le(bytes, off + 28),
      line_count: read_i32_le(bytes, off + 32),
    })
  }
  Some(out)
}

///|
/// Measures encoded requests in `req_buf[0..req_len)` directly into `out_buf`
/// in **1 JNI call**, returning the measured string count.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn measure_text_batch_direct(
  req_buf : @JniRuntime.DirectBuffer,
  req_len : Int32,
  out_buf : @JniRuntime.DirectBuffer,
) -> Int32 raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  if req_len < 4 || req_len > req_buf.capacity() {
    raise @JniRuntime.Missing
  }
  let req_obj = req_buf.as_jobject()
  let out_obj = out_buf.as_jobject()
  let args = m_canvas_bridge_measure_text_batch_into.borrow_args(3)
  args.set_obj(0, req_obj)
  args.set_i32(1, req_len)
  args.set_obj(2, out_obj)
  let count = m_canvas_bridge_measure_text_batch_into.invoke_static_i32(args)
  m_canvas_bridge_measure_text_batch_into.release_args()
  @JniRuntime.keepalive(req_obj)
  @JniRuntime.keepalive(out_obj)
  @JniRuntime.check_jni()
  if count < 0 {
    raise @JniRuntime.Missing
  }
  count
}

///|
/// Measures all strings in `requests` in a **single JNI call** using Java
/// `Paint` / `StaticLayout` and returns one `TextMetrics` per request.
///
/// Raises `@JniRuntime.JniError::unavailable()` on non-Android hosts without a JVM.
pub fn measure_text_batch(
  requests : ArrayView[TextMeasureRequest],
) -> Array[TextMetrics] raise @JniRuntime.JniError {
  if !@JniRuntime.is_android() {
    raise @JniRuntime.JniError::unavailable()
  }
  let count = requests.length()
  if count == 0 {
    return []
  }
  let encoded = encode_text_measure_batch(requests)
  let req_len = encoded.length()
  let out_len_64 = count.to_int64() * TEXT_METRICS_STRIDE_BYTES.to_int64()
  if out_len_64 <= 0L || out_len_64 > 0x7FFF_FFFFL {
    raise @JniRuntime.Missing
  }
  let out_len = out_len_64.to_int()
  let req_buf = ensure_scratch_buffer(text_req_scratch_buf, req_len)
  let out_buf = ensure_scratch_buffer(text_out_scratch_buf, out_len)
  if !req_buf.write_bytes(0, encoded) {
    raise @JniRuntime.Missing
  }
  let measured = measure_text_batch_direct(req_buf, req_len, out_buf)
  if measured != count {
    raise @JniRuntime.Missing
  }
  let raw_out = match out_buf.to_bytes(offset=0, len=out_len) {
    Some(b) => b
    None => raise @JniRuntime.Missing
  }
  match decode_text_metrics_batch(raw_out, count) {
    Some(arr) => arr
    None => raise @JniRuntime.Missing
  }
}
