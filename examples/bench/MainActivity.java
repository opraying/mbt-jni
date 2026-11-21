package research.mbt.bench;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;

class Probe {
    static int sink;

    static int value() {
        return 7;
    }

    static Probe box() {
        return new Probe();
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

    static long javaBaseline() {
        long start = System.nanoTime();
        int sum = 0;
        for (int i = 0; i < 1000000; i++) {
            sum += value();
        }
        sink = sum;
        return System.nanoTime() - start;
    }
}

public class MainActivity extends Activity {
    static {
        System.loadLibrary("mbt_bench");
    }

    private native String run();

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Log.i("jni-bench", run());
        finish();
    }
}
