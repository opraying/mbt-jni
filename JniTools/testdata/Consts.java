// javac --release 17 JniTools/testdata/Consts.java
package demo;

public class Consts implements Runnable {
  public static final int VISIBLE = 0;
  public static final long BIG = 3L;
  public static final String LABEL = "ok";
  public int slot;
  public static int shared;

  public void run() {}
}
