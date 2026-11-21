# Translator contract (`JniTools`)

`JniTools` is the single binding generator for `opraying/jni`. Packages never invent private emitters or hand-edit `generated/`. If an Android or Java API needs a shape listed under **Not yet**, extend `JniTools` with a whitebox test (`*_wbtest.mbt`) and regenerate.

## Source of truth

| Concern | File |
| --- | --- |
| Zip/jar/aar reader + file/source fingerprints | `JniTools/jar.c`, `JniTools/jar.mbt` |
| JVM classfile parser + attributes + annotations | `JniTools/classfile.mbt`, `JniTools/class_attr.mbt`, `JniTools/ir.mbt` |
| `api-versions.xml` (`since` / `removed`) | `JniTools/api_versions.mbt` |
| SDK source parameter-name scanner | `JniTools/params.mbt` |
| Config loader (`translation-config.toml`) | `JniTools/config.mbt`, `JniTools/translation-config.toml` |
| Hierarchy resolution & checked throws | `JniTools/resolve.mbt` |
| Deterministic overload naming | `JniTools/overload.mbt` |
| Typed emitter & descriptor mapping | `JniTools/emit_type.mbt`, `JniTools/emit_typed.mbt`, `JniTools/emit.mbt` |
| Driver, layer ordering, caching, `moon.pkg` emit | `JniTools/generate.mbt`, `JniTools/readme.mbt` |
| JVM `.class` bytecode writer (`MbtActivity`, `MbtAdapter`) | `JniTools/class_writer.mbt`, `JniTools/host_class.mbt` |

## Input sources

1. **`android.jar` or `.aar`**: parsed directly in MoonBit + C zlib (`-lz`). No `javac` or JDK is required at generate time. For `.aar` archives, `JniTools` reads the nested `classes.jar`.
2. **`api-versions.xml`**: read from `$ANDROID_HOME/platforms/android-*/data/api-versions.xml` to attach `since` / `removed` metadata and emit `*_available()` probes for methods newer than `min_sdk` or removed.
3. **Android SDK sources** (optional): scanned to replace positional `arg0`, `arg1`, … parameter names with real Java parameter names (and Javadoc summaries / source nullability). Lookup order: exact `owner + name + descriptor`; then the single source method on that owner with the same name and arity whose arguments agree on array depth and primitive kind, with references agreeing on simple class name or one side being an erased type variable (`LayoutParams` meaning `ViewGroup.LayoutParams`, `Params...`); then, for non-constructors, the names every other source declaration of that name and descriptor agrees on (`RecordingCanvas.drawArc` → `Canvas.drawArc`). Compiler-generated `Enum.valueOf(String)` is `name`. On Android 35 + billing this leaves 133 `arg0` signatures (from 5,905), mostly the obfuscated billing aar (no sources) and inner-class constructors with the synthetic outer parameter.
4. **Class-file `LocalVariableTable`**: jars and aars compiled with `-g` (androidx, Kotlin, and the android.jar stubs) keep parameter names. Order in `slot_name`: exact source match, then the LVT entry for that slot (Kotlin's `<set-?>`, `$this$...` and other non-identifiers are dropped; `$this` extension receivers become `receiver`), then the looser source matches, then `argN`. Abstract and interface methods have no code and so no LVT.
5. **`--jar-list FILE`** (androidx / Material, see `scripts/gen-androidx.sh`): one artifact path per line. `.jar` / `.aar` lines are chained into one generatable index (the first artifact naming a class wins, so direct dependencies come before transitive ones), with `android.jar` as the fallback; `-sources.jar` lines feed parameter names and Javadoc (Java sources only; Kotlin sources fall back to the LVT). The artifact directories come from `JNI_ANDROIDX_DIRS` (colon-separated, default `../../mbt-platforms/deps/androidx:../../mbt-platforms/deps/androidx-transitive` relative to the repo); nothing is vendored. Package aliases not in the built-in tier list are inverted from PascalCase (`AndroidxViewpager2Widget` → `androidx/viewpager2/widget`).
6. **`JniTools/translation-config.toml`**: controls `min_sdk`, `[layer].order`, `[package]` aliases, `[skip]`, `[rename]`, `[nonnull]` return overrides, and `[overload]` name overrides.

## Can / Cannot / Not yet

| Bucket | Status | Details |
| --- | --- | --- |
| **Can** | Emitted today | Classes, interfaces, inner classes (`$ → _`), constructors (`new`), instance & static methods, inherited method forwards, `pub(open) trait Is<Class>` + transitive `as_<ancestor>()` upcasts, `JavaObject` impl, instance & static fields (`FieldCell`), `static final` `ConstantValue` constants, typed primitive arrays (`JBooleanArray` … `JDoubleArray`) & `JObjectArray[T]`, `java/lang/String` ↔ `String`, `CharSequence` params via `[T : ToCharSequence]`, nullability annotations, hierarchy-resolved checked `raise JniError`, every JVM return type (`Z`/`B`/`C`/`S` included), Javadoc summary + `since`/`removed` + `Docs: <developer.android.com>` links + `*_available()` probes, deterministic overload disambiguation with `[overload]` pins, generic classes as MoonBit type parameters from the `Signature` attribute (see Generics), typed `iter()` on `Iterable`/`Iterator`/`Enumeration` types and `iter2()` on `Map` types, `Eq`/`Hash`/`Show`/`Debug` on every wrapper (handle field `priv`), `keepalive` RC roots, `MbtActivity` / `MbtAdapter` host bytecode emission. |
| **Cannot** | Permanently skipped / hand-written | Bridge and synthetic methods (recorded for override dedup only, never emitted). Direct `JNIEnv` function-pointer calls from MoonBit. Unchecked downcasts (use `JavaObject::cast` / `IsInstanceOf` instead). Cyclic package imports across equal/higher layers (degraded to `@JniRuntime.JObject`). |
| **Not yet** | Future translator extensions | Typed generic fields and typed bounded witnesses (`<T extends View>` params stay erased witnesses). Non-aborting field availability probes (`*_available()` currently applies to methods only). Arbitrary user-defined Java subclass generation beyond `MbtActivity` / `MbtAdapter` / `MbtBench`. |

## Type & descriptor rules

| JVM descriptor | MoonBit type | Notes |
| --- | --- | --- |
| `Z` | `Bool` | |
| `B` | `Byte` | Signed byte reinterpret on JNI boundary |
| `C` | `UInt16` | UTF-16 code unit |
| `S` | `Int16` | |
| `I` | `Int` | |
| `J` | `Int64` | |
| `F` | `Float` | Never widened to `Double` |
| `D` | `Double` | |
| `Ljava/lang/String;` | `String` | Direct UTF-16 bridge (`NewString` / `GetStringRegion`) |
| `Ljava/lang/CharSequence;` (param) | `[T : @JavaLang.ToCharSequence]` | Accepts both `String` and `CharSequence` |
| `Ljava/lang/CharSequence;` (return) | `@JavaLang.CharSequence` / `?` | Concrete wrapper type |
| `L<pkg>/<Cls>;` (param) | `[T : @Pkg.Is<Cls>]` | Zero-allocation upcast witness (`as_<cls>`) |
| `L<pkg>/<Cls>;` (return / field) | `@Pkg.<Cls>` / `?` | Degrades to `@JniRuntime.JObject` across equal/higher layers |
| `[Z` … `[D` | `@JniRuntime.JBooleanArray` … `JDoubleArray` | `length()`, `arr[i]`, `arr[i] = v`, `to_array()`/`from_array` (`to_bytes()`/`from_bytes` for `byte[]`), `iter()` |
| `[L<T>;` | `@JniRuntime.JObjectArray[T]` | Typed object array: `length()`, `arr[i] : T?`, `iter()`, `to_array()` |

Inner classes map `$` to `_` in MoonBit (`LinearLayout$LayoutParams` → `LinearLayout_LayoutParams`) while keeping `$` in the JNI binary name. `[rename]` in `translation-config.toml` resolves collisions with MoonBit builtins (`java/lang/String` → `JString`, `java/lang/Error` → `JError`, etc.).

## Nullability, exceptions, overloads, and layer ordering

- **Nullability**: extracted from `RuntimeInvisibleAnnotations` / `RuntimeInvisibleParameterAnnotations` (`NonNull`, `Nullable`, `RecentlyNonNull`, `RecentlyNullable`). `Nullable` wins if both appear. Unannotated returns default to `T?`; unannotated parameters default to `T`. Constructors always return `T`. `[nonnull]` entries in `translation-config.toml` force specific returns to `T` (aborting if Java returns `null`); a pin also covers overrides with the same descriptor (`Context.getResources` → `ContextWrapper`/`Activity`). Unannotated instance methods of a `…Builder` / `…Editor` class that return that class are fluent setters and return `T` (`prefs.edit().put_int("n", 3).commit()`, `AlertDialog_Builder::new(ctx).set_title("t").create()`).
- **Exceptions**: if any exception in a method's `Exceptions` attribute is a checked exception (not a subclass of `RuntimeException` or `Error`, resolved via the jar class hierarchy), the emitted MoonBit function has `raise @JniRuntime.JniError`. Unchecked exceptions on non-raising methods are stashed and rethrown into Java on native entry exit (`jni_entry_exit`).
- **Overloads**: deterministic and stable across SDK upgrades (never depends on classfile order):
  1. Group by Java name on the emitted class after override and bridge-method deduplication (`<init>` → `new`).
  2. `[overload]` entries (`"<declaring-owner> <name> <descriptor>" = "<moon_name>"`) override everything, on the declaring class and on every subclass that inherits the method (`TextView setTextColor (I)V` → `set_text_color` on `TextView`, `Button`, `EditText`). Use them to give the bare name to the everyday overload (`Intent::put_extra(String, String?)`).
  3. Bare name (`snake_case` or `new`) goes to the overload with the smallest `since` (`api-versions.xml`; missing `since` sorts last), breaking ties by fewer parameters, more reference parameters, then lexicographically smaller descriptor.
  4. Other overloads get `bare + "_" + arg_tokens` (dropping parameter prefixes shared with the bare overload; inner classes use only the segment after `$`). Remaining clashes append return token, then `_2`, `_3`, … in descriptor order.
- **Layer ordering**: `[layer].order` in `translation-config.toml` defines a total order over core packages (`java/lang` → `android/util` → `android/os` → `android/graphics` → `android/content` → `android/view` → `android/widget` → `android/app`), extended automatically for other packages. Any cross-package reference to an equal or higher layer degrades to `@JniRuntime.JObject`, keeping the module DAG acyclic with <1% back-edges on Android 35.
- **Sorted emit**: declarations are emitted sorted by MoonBit name then descriptor for deterministic diffs.

## MoonBit idioms on generated wrappers

- Every wrapper is `pub struct T { priv obj : @JniRuntime.JObject }`; `as_jobject()` / `T::from_jobject` are the escape hatches.
- `Eq` / `Hash` are Java identity (`IsSameObject`, `identityHashCode`); `Show` is `toString()`; `@debug.Debug` prints `<T: toString()>` so `assert_eq` and `debug_inspect` work. Every generated `moon.pkg` imports `moonbitlang/core/debug` (a Java class can itself be named `Debug`).
- A class that is (or extends) `java.lang.Iterable`, `java.util.Iterator` or `java.util.Enumeration` gets `iter() -> Iter[E?]` (the element type substituted through the supertypes; `@JniRuntime.JObject` when erased); a `java.util.Map` gets `iter2() -> Iter2[K?, V?]`, so `for x in list.iter()` and `for k, v in map` work. Both go through `JniRuntime` interface cells, one JNI call per step. Skipped when a Java method already maps to that name.
- Fields: `get_x` / `set_x`, but `final` fields get no setter (JNI writes to a final field are undefined and CheckJNI rejects them; removed 1,499 platform setters such as `Boolean::set_true`). Enum constants and Kotlin `Companion` / `INSTANCE` singletons are never null: their getters return `T`, not `T?` (`Bitmap_Config::get_argb_8888() -> Bitmap_Config`).
- Doc comments: Javadoc summary, `since:`/`removed:`/`signature:`, then `Docs: <https://developer.android.com/reference/...#member(params)>` on classes, methods, constructors and fields.

## Kotlin-compiled classes (androidx)

- Companion objects stay classes (`Foo_Companion`, reached through the static `Companion` field); `@JvmStatic` members are real statics on the outer class and are emitted there.
- Skipped: members whose name contains `$` (`foo$default` default-argument bridges, `access$...`, `$i$...`), `suspend` functions (last parameter `kotlin.coroutines.Continuation`: they cannot be called without a coroutine), fields containing `$`, and compiler classes (`Foo$1`, lambda classes such as `Transformations$switchMap$2`, `$DefaultImpls`, `$WhenMappings`; see `compiler_class`).
- `org.jetbrains.annotations.NotNull` / `Nullable` (what kotlinc writes for non-null / nullable types) count like the AndroidX annotations: non-null returns are `T`, nullable `T?`.
- Members whose descriptor names a non-public class (package-private androidx helpers) are left out; members inherited from a non-public class become the inheriting class's own members, and non-public ancestors get no `IsX` impl.
- Layers: an androidx run orders its packages above the platform's own layer order (recomputed from `android.jar` for the built-in tiers), so platform ancestors are lower layers: typed references, `IsX` impls and inherited forwards (`AppCompatActivity::set_title`, `ConstraintLayout::add_view`). Among androidx packages a supertype edge weighs 25 signature mentions, keeping `androidx.activity` / `androidx.fragment.app` below `androidx.appcompat.app`. The platform order itself is unweighted (unchanged).
- Parameter names in an androidx run: the platform run's SDK-source cache (`generated/.param-cache`) seeds the index (forwarded platform members keep their names), then `-sources.jar` Java sources, then each class's LVT; abstract / interface methods borrow the names every concrete method with the same name and descriptor agrees on (`Lifecycle.addObserver` → `observer`). Default set: 22 signatures with an `argN` left out of 74,964 functions.
- MoonBit builtin type names (`kotlin.Unit`, `kotlin.Result`, ...) get a `J` prefix like `JString`. Two ancestors with the same simple name on one class collide on `as_x`; `[rename]` one of them (`androidx.core.app.ComponentActivity` → `CoreComponentActivity`, `androidx.core.app.AppComponentFactory` → `CoreAppComponentFactory`). An ancestor with the class's own simple name gets no forwards (they would call themselves) and the run prints `warn same-name ancestor`.

## Generics

Type parameters come from the class and method `Signature` attributes. The
rules only ever add precision over the erased form; anything without a sound
MoonBit spelling degrades to what the descriptor alone would give.

- **Classes**: `ArrayList<E>` becomes `pub struct ArrayList[E] { priv obj }`
  (a phantom parameter; generated `moon.pkg` files set
  `warnings = "-unused_type_variable"`). All impls are `impl[E] … for ArrayList[E]`.
  Java names of one or two upper-case letters/digits are kept (`E`, `K`, `V`, `T1`),
  others get a `T` prefix (`Item` → `TItem`).
- **Escape hatch**: `IsArrayList::as_array_list(self) -> ArrayList[@JniRuntime.JObject]`
  is erased, and every wrapper still has `as_jobject()` / `T::from_jobject`.
  `T::cast(obj) -> T[..]?` picks the arguments the caller annotates (unchecked, like a Java cast).
- **Constructors and empty factories** are generic in the result:
  `let xs : ArrayList[@JavaLang.JString] = ArrayList::new()`. A MoonBit binding without an
  annotation defaults the parameter to `Unit` and the compiler warns, so annotate it.
- **Type arguments**: class variables in scope render as MoonBit variables; `String` →
  `@JavaLang.JString`; `? extends X` → `X` (reads are sound; writes are no less checked than the
  erased form); `?` and `? super X` → `@JniRuntime.JObject`; raw types, primitive arrays,
  unknown variables and classes in an equal/higher layer → `@JniRuntime.JObject`.
- **Returns**: a type variable returns the variable (`List[E]::get -> E?`, converted with
  `E::from_jobject`, so `E : @JniRuntime.JavaObject` is added to the clause); a generic class
  return keeps its arguments (`Map::entry_set -> Set[Map_Entry[K, V]]`); `T[]` of a variable →
  `JObjectArray[T]`. A method variable that only the return names (`<U> Optional<U> map(Function<…>)`)
  degrades to its erasure because the erased parameters cannot constrain it; static methods without
  parameters (`Optional.empty()`, `Map.of()`) stay generic.
- **Parameters**: a parameter of exactly a class variable is typed (`add(self : List[E], e : E)`); a
  generic class with exact arguments that name a method variable also named by the return is typed
  so the variable is inferred (`<T> T getSystemService(Class<T>)` → `(Class[T]) -> T?`). Every
  other reference parameter keeps the erased `[T : IsX]` witness. Witness names move to `W`/`W0`…
  when a Java variable already uses `T`.
- **Inheritance**: forwards substitute through the supertypes' signatures, so
  `HashMap[K, V]::put(K, V) -> V?` and `Spinner::set_adapter[T : IsSpinnerAdapter]` (from
  `AdapterView<SpinnerAdapter>`). A variable bound to a concrete non-generic class stays a witness
  so subclasses are accepted; the forward narrows it with `as_x()` before calling the typed parent
  (`let parent : Enum[Thread_State] = Enum::from_jobject(self.obj)`).
- **Not typed**: fields (descriptor type with erased arguments), bounded variables (`<T extends View>`
  keeps the `View` erasure), SAM `implement` callbacks for methods with their own variables, and
  anything whose `Signature` fails to parse (falls back to the descriptor).
- Cost on the 17 generated packages: 50.37 MB → 50.54 MB of generated source (+0.34%, 2316 → 2322
  files from classes now named by type arguments); cold `moon check --deny-warn` median 11.6 s → 11.8 s
  (n=5/6 alternating, within noise).

## `keepalive` RC safety

Generated calls pack object arguments into `@JniRuntime.Args` (`FixedArray[Int64]`) as raw `jobject` pointer bits. A raw pointer inside `FixedArray[Int64]` is not a GC root, and `ignore(x)` inlines away under `--release`, which would let Perceus drop a temporary `JObject` (calling `DeleteGlobalRef`) before `Call*MethodA` executes.

Therefore, generated code calls `@JniRuntime.keepalive(held)` — a `#borrow` C extern the optimizer cannot eliminate — immediately **after** every JNI invoke that passes object arguments via `Args`.

## Host class bytecode emission

`JniTools/class_writer.mbt` and `JniTools/host_class.mbt` (invoked via `JniHostGen` at APK pack time) emit JVM major-version-49 `.class` files directly, which `d8` compiles into `classes.dex` alongside `MbtHandler.java`:

- `mbt.runtime.MbtActivity` — generic `android.app.Activity` subclass that loads the app's native `.so` and forwards lifecycle callbacks (`onCreate`, `onStart`, `onResume`, `onPause`, `onStop`, `onDestroy`, `onSaveInstanceState`, etc.) to MoonBit.
- `mbt.runtime.MbtAdapter` — `android.widget.BaseAdapter` subclass carrying a per-list native closure handle for `getCount` / `getItem` / `getItemId` / `getView`.
- `mbt.runtime.MbtBench` — native bridge helper used by `examples/bench`.

## Caching

- `generated/.run-stamp`: records `android.jar` fingerprint, `emit_schema`, `translation-config.toml` key, and request arguments. A matching stamp short-circuits `run_generate` in milliseconds.
- `generated/.param-cache`: caches parameter names scanned from Android SDK sources, keyed by `jni_sources_fp(root)` and a format tag (`v7`: array, generic, varargs, nested-type and type-variable parameters match their descriptors; `<`/`>` count as generics only at the parameter level so annotation arguments like `(1 << 30) - 1` do not swallow the rest of the file; C-style `char dst[]` arrays).