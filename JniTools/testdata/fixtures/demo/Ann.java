package demo;
public class Ann {
  @android.annotation.NonNull
  public String greet(@android.annotation.Nullable String name) { return name; }
  @androidx.annotation.NonNull
  public Object box(@androidx.annotation.Nullable Object value) { return value; }
  @androidx.annotation.RecentlyNonNull
  public String recent(@androidx.annotation.RecentlyNullable Object value) { return ""; }
}
