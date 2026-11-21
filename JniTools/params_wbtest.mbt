///|
test "source parameter names survive arrays, generics, varargs and nesting" {
  let idx = ParamIndex::empty()
  idx.add_source(
    "android/content/Intent",
    (
      #|package android.content;
      #|import java.util.Map;
      #|import java.util.function.Consumer;
      #|import android.view.View.OnClickListener;
      #|public class Intent {
      #|  public Intent putExtra(String name, @Nullable boolean[] value) { return this; }
      #|  public void forEach(final Consumer<? super E> action) { }
      #|  public boolean add(E e) { return true; }
      #|  public void putAll(Map<? extends K, ? extends V> m) { }
      #|  public void entry(Map.Entry<K, V> entry) { }
      #|  public static String format(String format, Object... args) { return null; }
      #|  public void click(OnClickListener listener) { }
      #|}
    ),
  )
  assert_eq(
    idx.lookup(
      "android/content/Intent",
      "putExtra",
      "(Ljava/lang/String;[Z)Landroid/content/Intent;",
    ),
    Some(["name", "value"]),
  )
  assert_eq(
    idx.lookup(
      "android/content/Intent",
      "forEach",
      "(Ljava/util/function/Consumer;)V",
    ),
    Some(["action"]),
  )
  assert_eq(
    idx.lookup("android/content/Intent", "add", "(Ljava/lang/Object;)Z"),
    Some(["e"]),
  )
  assert_eq(
    idx.lookup("android/content/Intent", "putAll", "(Ljava/util/Map;)V"),
    Some(["m"]),
  )
  assert_eq(
    idx.lookup("android/content/Intent", "entry", "(Ljava/util/Map$Entry;)V"),
    Some(["entry"]),
  )
  assert_eq(
    idx.lookup(
      "android/content/Intent",
      "format",
      "(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/String;",
    ),
    Some(["format", "args_"]),
  )
  assert_eq(
    idx.lookup(
      "android/content/Intent",
      "click",
      "(Landroid/view/View$OnClickListener;)V",
    ),
    Some(["listener"]),
  )
}