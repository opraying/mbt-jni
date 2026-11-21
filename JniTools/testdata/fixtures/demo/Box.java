package demo;
public class Box<T extends CharSequence> {
  public T item;
  public <U extends T> U pick(U value) { return value; }
}
