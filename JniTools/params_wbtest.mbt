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
      "android/content/Intent", "putExtra", "(Ljava/lang/String;[Z)Landroid/content/Intent;",
    ),
    Some(["name", "value"]),
  )
  assert_eq(
    idx.lookup(
      "android/content/Intent", "forEach", "(Ljava/util/function/Consumer;)V",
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
      "android/content/Intent", "format", "(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/String;",
    ),
    Some(["format", "args_"]),
  )
  assert_eq(
    idx.lookup(
      "android/content/Intent", "click", "(Landroid/view/View$OnClickListener;)V",
    ),
    Some(["listener"]),
  )
}

///|
test "shift operators, C-style arrays, nested types and shared signatures" {
  let idx = ParamIndex::empty()
  idx.add_source(
    "android/view/View",
    (
      #|package android.view;
      #|public class View {
      #|  public static class MeasureSpec {
      #|    public static int makeMeasureSpec(@IntRange(from = 0, to = (1 << 30) - 1) int size, int mode) { return 0; }
      #|  }
      #|  public void addView(View child, LayoutParams params) { }
      #|  public void getChars(int srcBegin, char dst[], int dstBegin) { }
      #|  public ViewPropertyAnimator animate() { return null; }
      #|  public void setTooltipText(@Nullable CharSequence tooltipText) { }
      #|  protected Result doInBackground(Params... params) { return null; }
      #|}
    ),
  )
  idx.add_source(
    "android/graphics/Canvas",
    (
      #|package android.graphics;
      #|public class Canvas {
      #|  public void drawColor(int color) { }
      #|  public void drawArc(RectF oval, float startAngle, float sweepAngle, boolean useCenter, Paint paint) { }
      #|}
    ),
  )
  // `<<` inside an annotation argument no longer swallows the rest of the file.
  assert_eq(
    idx.lookup(
      "android/view/View", "setTooltipText", "(Ljava/lang/CharSequence;)V",
    ),
    Some(["tooltip_text"]),
  )
  assert_eq(
    idx.lookup("android/view/View$MeasureSpec", "makeMeasureSpec", "(II)I"),
    Some(["size", "mode"]),
  )
  // `char dst[]` is an array.
  assert_eq(
    idx.lookup("android/view/View", "getChars", "(I[CI)V"),
    Some(["src_begin", "dst", "dst_begin"]),
  )
  // `LayoutParams` is `ViewGroup.LayoutParams`, resolved by simple name.
  assert_eq(
    idx.lookup(
      "android/view/View", "addView", "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V",
    ),
    Some(["child", "params"]),
  )
  // A long type-variable name (`Params`) erases to Object in the descriptor.
  assert_eq(
    idx.lookup(
      "android/view/View", "doInBackground", "([Ljava/lang/Object;)Ljava/lang/Object;",
    ),
    Some(["params"]),
  )
  // No source on the owner: names shared by every other declaration.
  assert_eq(
    idx.lookup("android/graphics/RecordingCanvas", "drawColor", "(I)V"),
    Some(["color"]),
  )
  // Simple-name agreement still needs the same primitive kinds.
  assert_eq(idx.lookup("android/view/View", "getChars", "(I[II)V"), None)
}
