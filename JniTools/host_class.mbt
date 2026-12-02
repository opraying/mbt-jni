///|
/// Generated host classes. Java source is not the source of truth.
/// `MbtActivity` is the manifest activity. `MbtAdapter` subclasses `BaseAdapter`.
/// `MbtBench` exists only to time `@FastNative` against a plain native.

///|
const ACTIVITY : String = "mbt/runtime/MbtActivity"

///|
const ADAPTER : String = "mbt/runtime/MbtAdapter"

///|
fn aload(code : ClassBytes, slot : Int32) -> Unit {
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
fn iload(code : ClassBytes, slot : Int32) -> Unit {
  if slot == 0 {
    code.op(0x1A)
  } else if slot == 1 {
    code.op(0x1B)
  } else if slot == 2 {
    code.op(0x1C)
  } else if slot == 3 {
    code.op(0x1D)
  } else {
    code.op(0x15)
    code.op(slot)
  }
}

///|
fn invokespecial(code : ClassBytes, index : Int32) -> Unit {
  code.op(0xB7)
  code.u16(index)
}

///|
fn invokestatic(code : ClassBytes, index : Int32) -> Unit {
  code.op(0xB8)
  code.u16(index)
}

///|
fn getfield(code : ClassBytes, index : Int32) -> Unit {
  code.op(0xB4)
  code.u16(index)
}

///|
fn load_handle(code : ClassBytes, handle : Int32) -> Unit {
  aload(code, 0)
  getfield(code, handle)
}

///|
fn load_param_list(
  code : ClassBytes,
  kinds : Array[Char],
  first_slot : Int32,
) -> Unit {
  let mut slot = first_slot
  for k in kinds {
    if k == 'I' || k == 'Z' {
      iload(code, slot)
    } else {
      aload(code, slot)
    }
    slot = slot + 1
  }
}

///|
fn life_method(
  builder : ClassBuilder,
  name : String,
  descriptor : String,
  super_desc : String,
  native_name : String,
  native_desc : String,
  param_kinds : Array[Char],
) -> Unit {
  let super_m = builder.method_ref("android/app/Activity", name, super_desc)
  let native_m = builder.method_ref(ACTIVITY, native_name, native_desc)
  let handle = builder.field_ref(ACTIVITY, "handle", "J")
  let locals = 1 + param_kinds.length()
  let stack = if locals + 4 > 8 { locals + 4 } else { 8 }
  let code = ClassBytes::new()
  aload(code, 0)
  load_param_list(code, param_kinds, 1)
  invokespecial(code, super_m)
  load_handle(code, handle)
  aload(code, 0)
  load_param_list(code, param_kinds, 1)
  invokestatic(code, native_m)
  code.op(0xB1)
  builder.add_code(ACC_PUBLIC, name, descriptor, code, stack, locals)
  let dispatch = ClassBytes::new()
  load_handle(dispatch, handle)
  aload(dispatch, 0)
  load_param_list(dispatch, param_kinds, 1)
  invokestatic(dispatch, native_m)
  dispatch.op(0xB1)
  builder.add_code(
    ACC_PUBLIC,
    "dispatch" + name,
    descriptor,
    dispatch,
    stack,
    locals,
  )
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    native_name,
    native_desc,
    false,
  )
}

///|
fn bool_first_life_method(
  builder : ClassBuilder,
  name : String,
  descriptor : String,
  native_name : String,
  native_desc : String,
  param_kinds : Array[Char],
) -> Unit {
  let super_m = builder.method_ref("android/app/Activity", name, descriptor)
  let native_m = builder.method_ref(ACTIVITY, native_name, native_desc)
  let handle = builder.field_ref(ACTIVITY, "handle", "J")
  let locals = 1 + param_kinds.length()
  let stack = if locals + 4 > 8 { locals + 4 } else { 8 }
  let code = ClassBytes::new()
  load_handle(code, handle)
  aload(code, 0)
  load_param_list(code, param_kinds, 1)
  invokestatic(code, native_m)
  code.op(0x99) // ifeq -> super branch
  code.u16(5)
  code.op(0x04) // iconst_1
  code.op(0xAC) // ireturn
  aload(code, 0)
  load_param_list(code, param_kinds, 1)
  invokespecial(code, super_m)
  code.op(0xAC) // ireturn
  builder.add_code(ACC_PUBLIC, name, descriptor, code, stack, locals)
  let dispatch = ClassBytes::new()
  load_handle(dispatch, handle)
  aload(dispatch, 0)
  load_param_list(dispatch, param_kinds, 1)
  invokestatic(dispatch, native_m)
  dispatch.op(0xAC)
  builder.add_code(
    ACC_PUBLIC,
    "dispatch" + name,
    descriptor,
    dispatch,
    stack,
    locals,
  )
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    native_name,
    native_desc,
    false,
  )
}

///|
fn back_pressed_method(builder : ClassBuilder) -> Unit {
  let super_m = builder.method_ref(
    "android/app/Activity", "onBackPressed", "()V",
  )
  let native_m = builder.method_ref(
    ACTIVITY,
    "nBack",
    "(JLmbt/runtime/MbtActivity;)Z",
  )
  let handle = builder.field_ref(ACTIVITY, "handle", "J")
  // Call nBack first; only invoke super.onBackPressed() if MoonBit returned false.
  let code = ClassBytes::new()
  load_handle(code, handle)
  aload(code, 0)
  invokestatic(code, native_m)
  code.op(0x9A) // ifne -> skip super
  code.u16(7)
  aload(code, 0)
  invokespecial(code, super_m)
  code.op(0xB1)
  builder.add_code(ACC_PUBLIC, "onBackPressed", "()V", code, 4, 1)
  let dispatch = ClassBytes::new()
  load_handle(dispatch, handle)
  aload(dispatch, 0)
  invokestatic(dispatch, native_m)
  dispatch.op(0x57) // pop
  dispatch.op(0xB1)
  builder.add_code(ACC_PUBLIC, "dispatchonBackPressed", "()V", dispatch, 4, 1)
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nBack",
    "(JLmbt/runtime/MbtActivity;)Z",
    false,
  )
}

///|
pub fn mbt_activity_class(lib_name : String) -> Bytes {
  let builder = ClassBuilder::new(ACTIVITY, "android/app/Activity")
  builder.add_field(ACC_PUBLIC, "handle", "J")
  let lib = builder.string_ref(lib_name)
  let load = builder.method_ref(
    "java/lang/System", "loadLibrary", "(Ljava/lang/String;)V",
  )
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
    ['L'],
  )
  life_method(
    builder,
    "onStart",
    "()V",
    "()V",
    "nStart",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  life_method(
    builder,
    "onResume",
    "()V",
    "()V",
    "nResume",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  life_method(
    builder,
    "onPause",
    "()V",
    "()V",
    "nPause",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  life_method(
    builder,
    "onStop",
    "()V",
    "()V",
    "nStop",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  life_method(
    builder,
    "onDestroy",
    "()V",
    "()V",
    "nDestroy",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  life_method(
    builder,
    "onConfigurationChanged",
    "(Landroid/content/res/Configuration;)V",
    "(Landroid/content/res/Configuration;)V",
    "nConfig",
    "(JLmbt/runtime/MbtActivity;Landroid/content/res/Configuration;)V",
    ['L'],
  )
  back_pressed_method(builder)
  life_method(
    builder,
    "onSaveInstanceState",
    "(Landroid/os/Bundle;)V",
    "(Landroid/os/Bundle;)V",
    "nSave",
    "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V",
    ['L'],
  )
  life_method(
    builder,
    "onRestoreInstanceState",
    "(Landroid/os/Bundle;)V",
    "(Landroid/os/Bundle;)V",
    "nRestore",
    "(JLmbt/runtime/MbtActivity;Landroid/os/Bundle;)V",
    ['L'],
  )
  life_method(
    builder,
    "onActivityResult",
    "(IILandroid/content/Intent;)V",
    "(IILandroid/content/Intent;)V",
    "nActivityResult",
    "(JLmbt/runtime/MbtActivity;IILandroid/content/Intent;)V",
    ['I', 'I', 'L'],
  )
  life_method(
    builder,
    "onRequestPermissionsResult",
    "(I[Ljava/lang/String;[I)V",
    "(I[Ljava/lang/String;[I)V",
    "nPermissionsResult",
    "(JLmbt/runtime/MbtActivity;I[Ljava/lang/String;[I)V",
    ['I', 'L', 'L'],
  )
  life_method(
    builder,
    "onNewIntent",
    "(Landroid/content/Intent;)V",
    "(Landroid/content/Intent;)V",
    "nNewIntent",
    "(JLmbt/runtime/MbtActivity;Landroid/content/Intent;)V",
    ['L'],
  )
  life_method(
    builder,
    "onWindowFocusChanged",
    "(Z)V",
    "(Z)V",
    "nWindowFocus",
    "(JLmbt/runtime/MbtActivity;Z)V",
    ['Z'],
  )
  life_method(
    builder,
    "onTrimMemory",
    "(I)V",
    "(I)V",
    "nTrimMemory",
    "(JLmbt/runtime/MbtActivity;I)V",
    ['I'],
  )
  bool_first_life_method(
    builder,
    "onKeyDown",
    "(ILandroid/view/KeyEvent;)Z",
    "nKeyDown",
    "(JLmbt/runtime/MbtActivity;ILandroid/view/KeyEvent;)Z",
    ['I', 'L'],
  )
  bool_first_life_method(
    builder,
    "onKeyUp",
    "(ILandroid/view/KeyEvent;)Z",
    "nKeyUp",
    "(JLmbt/runtime/MbtActivity;ILandroid/view/KeyEvent;)Z",
    ['I', 'L'],
  )
  bool_first_life_method(
    builder,
    "dispatchKeyEvent",
    "(Landroid/view/KeyEvent;)Z",
    "nDispatchKeyEvent",
    "(JLmbt/runtime/MbtActivity;Landroid/view/KeyEvent;)Z",
    ['L'],
  )
  life_method(
    builder,
    "onLowMemory",
    "()V",
    "()V",
    "nLowMemory",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  life_method(
    builder,
    "onRestart",
    "()V",
    "()V",
    "nRestart",
    "(JLmbt/runtime/MbtActivity;)V",
    [],
  )
  builder.emit()
}

///|
const APPLICATION : String = "mbt/runtime/MbtApplication"

///|
fn app_life_method(
  builder : ClassBuilder,
  name : String,
  descriptor : String,
  native_name : String,
  native_desc : String,
  param_kinds : Array[Char],
) -> Unit {
  let super_m = builder.method_ref("android/app/Application", name, descriptor)
  let native_m = builder.method_ref(APPLICATION, native_name, native_desc)
  let locals = 1 + param_kinds.length()
  let stack = if locals + 2 > 6 { locals + 2 } else { 6 }
  let code = ClassBytes::new()
  aload(code, 0)
  load_param_list(code, param_kinds, 1)
  invokespecial(code, super_m)
  aload(code, 0)
  load_param_list(code, param_kinds, 1)
  invokestatic(code, native_m)
  code.op(0xB1)
  builder.add_code(ACC_PUBLIC, name, descriptor, code, stack, locals)
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    native_name,
    native_desc,
    false,
  )
}

///|
/// Process-level `mbt.runtime.MbtApplication` host class (`extends android.app.Application`).
/// Loads the MoonBit `.so` in `<clinit>` and triggers cold-start bootstrap in
/// `attachBaseContext` / `onCreate` so background Services, BroadcastReceivers,
/// Workers, and Wear OS TileServices/WatchFaceServices initialize cleanly
/// without requiring `MbtActivity`.
pub fn mbt_application_class(lib_name : String) -> Bytes {
  let builder = ClassBuilder::new(APPLICATION, "android/app/Application")
  let lib = builder.string_ref(lib_name)
  let ensure = builder.method_ref(
    "mbt/runtime/MbtHandler", "ensureLoaded", "(Ljava/lang/String;)V",
  )
  let clinit = ClassBytes::new()
  clinit.op(0x13)
  clinit.u16(lib)
  invokestatic(clinit, ensure)
  clinit.op(0xB1)
  builder.add_code(ACC_STATIC, "<clinit>", "()V", clinit, 2, 0)
  let init_super = builder.method_ref(
    "android/app/Application", "<init>", "()V",
  )
  let init = ClassBytes::new()
  aload(init, 0)
  invokespecial(init, init_super)
  init.op(0xB1)
  builder.add_code(ACC_PUBLIC, "<init>", "()V", init, 1, 1)
  app_life_method(
    builder,
    "attachBaseContext",
    "(Landroid/content/Context;)V",
    "nAppAttach",
    "(Lmbt/runtime/MbtApplication;Landroid/content/Context;)V",
    ['L'],
  )
  app_life_method(
    builder,
    "onCreate",
    "()V",
    "nAppCreate",
    "(Lmbt/runtime/MbtApplication;)V",
    [],
  )
  app_life_method(
    builder,
    "onTrimMemory",
    "(I)V",
    "nAppTrim",
    "(Lmbt/runtime/MbtApplication;I)V",
    ['I'],
  )
  app_life_method(
    builder,
    "onLowMemory",
    "()V",
    "nAppLow",
    "(Lmbt/runtime/MbtApplication;)V",
    [],
  )
  app_life_method(
    builder,
    "onConfigurationChanged",
    "(Landroid/content/res/Configuration;)V",
    "nAppConfig",
    "(Lmbt/runtime/MbtApplication;Landroid/content/res/Configuration;)V",
    ['L'],
  )
  builder.emit()
}

///|
pub fn mbt_adapter_class() -> Bytes {
  let builder = ClassBuilder::new(ADAPTER, "android/widget/BaseAdapter")
  builder.add_field(ACC_PUBLIC, "handle", "J")
  let init_super = builder.method_ref(
    "android/widget/BaseAdapter", "<init>", "()V",
  )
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
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nCount",
    "(J)I",
    false,
  )
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nItem",
    "(JI)Ljava/lang/Object;",
    false,
  )
  builder.add_native(
    ACC_PRIVATE | ACC_STATIC | ACC_NATIVE,
    "nItemId",
    "(JI)J",
    false,
  )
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
  builder.add_native(
    ACC_PUBLIC | ACC_STATIC | ACC_NATIVE,
    "plain",
    "()I",
    false,
  )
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
fn patch_u16(code : ClassBytes, at : Int32, value : Int32) -> Unit {
  let biased = value & 65535
  code.ops[at] = (biased >> 8) & 255
  code.ops[at + 1] = biased & 255
}
