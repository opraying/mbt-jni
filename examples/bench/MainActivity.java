package research.mbt.bench;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.view.View;
import android.widget.Adapter;
import java.util.function.IntSupplier;

class Probe implements IntSupplier {
    static int sink;
    static final Probe SHARED = new Probe();

    static int value() {
        return 7;
    }

    static Probe box() {
        return new Probe();
    }

    static Probe sub() {
        return new ProbeSub();
    }

    static Probe self() {
        return SHARED;
    }

    static String text16() {
        return "0123456789abcdef";
    }

    static int prims(int a, long b, double c, float d) {
        return a + (int) b + (int) c + (int) d;
    }

    final int fin() {
        return 2;
    }

    int virt() {
        return 1;
    }

    @Override
    public int getAsInt() {
        return 3;
    }

    void set(int value) {
        sink = value;
    }

    void setText(String text) {
        sink = text == null ? 0 : text.length();
    }

    void setObj(Object value) {
        sink = value == null ? 0 : 1;
    }

    static Runnable javaRunnable() {
        return new Runnable() {
            @Override
            public void run() {
                sink++;
            }
        };
    }

    static long loopRunnable(Runnable r, int n) {
        long start = System.nanoTime();
        for (int i = 0; i < n; i++) {
            r.run();
        }
        return System.nanoTime() - start;
    }

    static long loopClick(View.OnClickListener l, int n) {
        long start = System.nanoTime();
        for (int i = 0; i < n; i++) {
            l.onClick(null);
        }
        return System.nanoTime() - start;
    }

    static long loopAdapter(Adapter a, int n) {
        long start = System.nanoTime();
        for (int i = 0; i < n; i++) {
            sink += a.getCount();
        }
        return System.nanoTime() - start;
    }
}

class ProbeSub extends Probe {
    @Override
    int virt() {
        return 2;
    }
}

public class MainActivity extends Activity {
    static {
        System.loadLibrary("mbt_bench");
    }

    private native void run(int iters);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        int iters = getIntent().getIntExtra("iters", 1000000);
        run(iters);
        Log.i("jni-bench", "bench-done");
        finish();
    }
}