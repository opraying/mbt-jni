///|
/// Generated host classes. Java source is not the source of truth.
/// `MbtActivity` is the manifest activity. `MbtAdapter` subclasses `BaseAdapter`.
/// `MbtBench` exists only to time `@FastNative` against a plain native.

///|
const ACTIVITY : String = "mbt/runtime/MbtActivity"

///|
const ADAPTER : String = "mbt/runtime/MbtAdapter"

///|
fn aload(code : ClassBytes, slot : Int) -> Unit {
  if slot == 0 {
    code.op(0x2A)
  } else if slot == 1 {
    code.op(0x2B)
  } else if slot == 2 {
    code.op(0x2C)
  } else if slot == 3 {
    code.op(0x2D)
  } else {
    code.op(0x19)
    code.op(slot)
  }
}

///|
fn iload(code : ClassBytes, slot : Int) -> Unit {
  if slot == 0 {
    code.op(0x1A)
  } else if slot == 1 {
    code.op(0x1B)
  } else if slot == 2 {
    code.op(0x1C)
  } else {
    code.op(0x1D)
  }
}

///|
fn invokespecial(code : ClassBytes, index : Int) -> Unit {
  code.op(0xB7)
  code.u16(index)
}

///|
fn invokestatic(code : ClassBytes, index : Int) -> Unit {
  code.op(0xB8)
  code.u16(index)
}

///|
fn getfield(code : ClassBytes, index : Int) -> Unit {
  code.op(0xB4)
  code.u16(index)
}

///|
fn load_handle(code : ClassBytes, handle : Int) -> Unit {
  aload(code, 0)
  getfield(code, handle)
}

///|
fn life_method(
  builder : ClassBuilder,
  name : String,
  descriptor : String,
  super_desc : String,
  native_name : String,
  native_desc : String,
  locals : Int,
) -> Unit {
  let super_m = builder.method_ref("android/app/Activity", name, super_desc)
  let native_m = builder.method_ref(ACTIVITY, native_name, native_desc)
  let handle = builder.field_ref(ACTIVITY, "handle", "J")
  let code = ClassBytes::new()
  aload(code, 0)
  if locals > 1 {
    aload(code, 1)
  }
  invokespecial(code, super_m)
  load_handle(code, handle)
  aload(code, 0)
  if locals > 1 {
    aload(code, 1)
  }
  invokestatic(code, native_m)
  code.op(0xB1)
  builder.add_code(ACC_PUBLIC, name, descriptor, code, 4, locals)
  let dispatch = ClassBytes::new()
  load_handle(dispatch, handle)
  aload(dispatch, 0)
  if locals > 1 {
    aload(dispatch, 1)
  }
  invokestatic(dispatch, native_m)
  dispatch.op(0xB1)
  builder.add_code(ACC_PUBLIC, "dispatch" + name, descriptor, dispatch, 4, locals)
}

///|
pub fn mbt_activity_class(lib_name : String) -> Bytes {
  let builder = ClassBuilder::new(ACTIVITY, "android/app/Activity")
  builder.add_field(ACC_PUBLIC, "handle", "J")
  let lib = builder.string_ref(lib_name)
  let load = builder.method_ref("java/lang/System", "loadLibrary", "(Ljava/lang/String;)V")
  let clinit = ClassBytes::new()
  clinit.op(0x13)
  clinit.u16(lib)
  invokestatic(clinit, load)
  clinit.op(0xB1)
  builder.add_code(ACC_STATIC, "<clinit>", "()V", clinit, 1, 0)
  let init_super = builder.method_ref("android/app/Activity", "<init>", "()V")
  let init = ClassBytes::new()
  aload(init, 0)
  invokespecial(init, init_super)
  init.op(0xB1)
  builder.add_code(ACC_PUBLIC, "<init>", "()V", init, 1, 1)
  life_method(
    builder,
    "onCreate",
    "(Landroid/os/Bundle;)V",
    "(Landroid/os/Bundle;)V",
    "nCreate",
    "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V",
    2,
  )
  life_method(builder, "onStart", "()V", "()V", "nStart", "(JLmbt/runtime/MbtActivity;)V", 1)
  life_method(builder, "onResume", "()V", "()V", "nResume", "(JLmbt/runtime/MbtActivity;)V", 1)
  life_method(builder, "onPause", "()V", "()V", "nPause", "(JLmbt/runtime/MbtActivity;)V", 1)
  life_method(builder, "onStop", "()V", "()V", "nStop", "(JLmbt/runtime/MbtActivity;)V", 1)
  life_method(
    builder,
    "onDestroy",
    "()V",
    "()V",
    "nDestroy",
    "(JLmbt/runtime/MbtActivity;)V",
    1,
  )
  life_method(
    builder,
    "onConfigurationChanged",
    "(Landroid/content/res/Configuration;)V",
    "(Landroid/content/res/Configuration;)V",
    "nConfig",
    "(JLmbt/runtime/MbtActivity;Landroid/content/res/Configuration;)V",
    2,
  )
  life_method(
    builder,
    "onBackPressed",
    "()V",
    "()V",
    "nBack",
    "(JLmbt/runtime/MbtActivity;)V",
    1,
  )
  life_method(
    builder,
    "onSaveInstanceState",
    "(Landroid/os/Bundle;)V",
    "(Landroid/os/Bundle;)V",
    "nSave",
    "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V",
    2,
  )
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nCreate",
    "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V",
    false,
  )
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nStart", "(JLmbt/runtime/MbtActivity;)V", false)
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nResume", "(JLmbt/runtime/MbtActivity;)V", false)
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nPause", "(JLmbt/runtime/MbtActivity;)V", false)
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nStop", "(JLmbt/runtime/MbtActivity;)V", false)
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nDestroy", "(JLmbt/runtime/MbtActivity;)V", false)
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nConfig",
    "(JLmbt/runtime/MbtActivity;Landroid/content/res/Configuration;)V",
    false,
  )
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nBack", "(JLmbt/runtime/MbtActivity;)V", false)
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nSave",
    "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V",
    false,
  )
  builder.emit()
}

///|
pub fn mbt_adapter_class() -> Bytes {
  let builder = ClassBuilder::new(ADAPTER, "android/widget/BaseAdapter")
  builder.add_field(ACC_PUBLIC, "handle", "J")
  let init_super = builder.method_ref("android/widget/BaseAdapter", "<init>", "()V")
  let handle = builder.field_ref(ADAPTER, "handle", "J")
  let init = ClassBytes::new()
  aload(init, 0)
  invokespecial(init, init_super)
  aload(init, 0)
  init.op(0x1F) // lload_1
  init.op(0xB5) // putfield
  init.u16(handle)
  init.op(0xB1)
  builder.add_code(ACC_PUBLIC, "<init>", "(J)V", init, 3, 3)
  let count_n = builder.method_ref(ADAPTER, "nCount", "(J)I")
  let count = ClassBytes::new()
  load_handle(count, handle)
  invokestatic(count, count_n)
  count.op(0xAC)
  builder.add_code(ACC_PUBLIC, "getCount", "()I", count, 2, 1)
  let item_n = builder.method_ref(ADAPTER, "nItem", "(JI)Ljava/lang/Object;")
  let item = ClassBytes::new()
  load_handle(item, handle)
  iload(item, 1)
  invokestatic(item, item_n)
  item.op(0xB0)
  builder.add_code(ACC_PUBLIC, "getItem", "(I)Ljava/lang/Object;", item, 3, 2)
  let id_n = builder.method_ref(ADAPTER, "nItemId", "(JI)J")
  let id = ClassBytes::new()
  load_handle(id, handle)
  iload(id, 1)
  invokestatic(id, id_n)
  id.op(0xAD)
  builder.add_code(ACC_PUBLIC, "getItemId", "(I)J", id, 3, 2)
  let view_n = builder.method_ref(
    ADAPTER,
    "nView",
    "(JILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;",
  )
  let view = ClassBytes::new()
  load_handle(view, handle)
  iload(view, 1)
  aload(view, 2)
  aload(view, 3)
  invokestatic(view, view_n)
  view.op(0xB0)
  builder.add_code(
    ACC_PUBLIC,
    "getView",
    "(ILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;",
    view,
    5,
    4,
  )
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nCount", "(J)I", false)
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nItem",
    "(JI)Ljava/lang/Object;",
    false,
  )
  builder.add_native(ACC_PRIVATE | ACC_STATIC | ACC_NATIVE, "nItemId", "(JI)J", false)
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nView",
    "(JILandroid/view/View;Landroid/view/ViewGroup;)Landroid/view/View;",
    false,
  )
  builder.emit()
}

///|
/// Java loop calling either `plain` or `fast`. The flag is the second argument.
pub fn mbt_bench_class() -> Bytes {
  let name = "mbt/runtime/MbtBench"
  let builder = ClassBuilder::new(name, "java/lang/Object")
  let init_super = builder.method_ref("java/lang/Object", "<init>", "()V")
  let init = ClassBytes::new()
  aload(init, 0)
  invokespecial(init, init_super)
  init.op(0xB1)
  builder.add_code(ACC_PUBLIC, "<init>", "()V", init, 1, 1)
  builder.add_native(ACC_PUBLIC | ACC_STATIC | ACC_NATIVE, "plain", "()I", false)
  builder.add_native(ACC_PUBLIC | ACC_STATIC | ACC_NATIVE, "fast", "()I", true)
  let plain = builder.method_ref(name, "plain", "()I")
  let fast = builder.method_ref(name, "fast", "()I")
  let code = ClassBytes::new()
  code.op(0x03) // iconst_0 sum
  code.op(0x3D) // istore_2
  code.op(0x03) // iconst_0 i
  code.op(0x3E) // istore_3
  let loop_at = code.length()
  iload(code, 3)
  iload(code, 0)
  code.op(0xA2) // if_icmpge
  code.u16(0) // patch later
  let branch_at = code.length() - 2
  iload(code, 2)
  iload(code, 1)
  code.op(0x99) // ifeq -> plain
  code.u16(0)
  let ifeq_at = code.length() - 2
  invokestatic(code, fast)
  code.op(0xA7)
  code.u16(0)
  let goto_add = code.length() - 2
  let plain_at = code.length()
  invokestatic(code, plain)
  let add_at = code.length()
  code.op(0x60) // iadd
  code.op(0x3D) // istore_2
  code.op(0x84) // iinc 3, 1
  code.op(3)
  code.op(1)
  code.op(0xA7) // goto loop
  code.u16(0)
  let goto_loop = code.length() - 2
  let end_at = code.length()
  iload(code, 2)
  code.op(0xAC)
  patch_u16(code, branch_at, end_at - (branch_at - 1))
  patch_u16(code, ifeq_at, plain_at - (ifeq_at - 1))
  patch_u16(code, goto_add, add_at - (goto_add - 1))
  patch_u16(code, goto_loop, loop_at - (goto_loop - 1))
  builder.add_code(ACC_PUBLIC | ACC_STATIC, "bench", "(IZ)I", code, 2, 4)
  builder.emit()
}

///|
fn patch_u16(code : ClassBytes, at : Int, value : Int) -> Unit {
  let biased = value & 65535
  code.ops[at] = (biased >> 8) & 255
  code.ops[at + 1] = biased & 255
}
