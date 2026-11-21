package research.mbt.testharness;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import java.io.IOException;
import java.util.concurrent.Executors;

/** Java, not Kotlin: the harness must not pull in kotlin-stdlib. */
class Probe {
    static int hits;
    static String expect;
    public static final int CONST = 7;
    static Activity current;

    static Activity activity() {
        return current;
    }
    public static int shared = 3;
    public int slot = 4;

    static void expectRethrow(String name) {
        expect = name;
    }

    static void checkedFail() throws IOException {
        throw new IOException("checked-boom");
    }

    static void uncheckedFail() {
        throw new IllegalStateException("unchecked-boom");
    }

    static int hit() {
        hits += 1;
        return hits;
    }

    static native int nativeTouch();

    static int ticks;
    static Handler ticker;

    static void startTicks() {
        if (ticker != null) {
            return;
        }
        ticker = new Handler(Looper.getMainLooper());
        ticker.postDelayed(new Runnable() {
            @Override
            public void run() {
                ticks += 1;
                ticker.postDelayed(this, 30);
            }
        }, 30);
    }

    static int tickCount() {
        return ticks;
    }

    static native void nativeComplete(long box);

    static void completeBoxLater(final long box) {
        Executors.newSingleThreadExecutor().execute(new Runnable() {
            @Override
            public void run() {
                try {
                    Thread.sleep(200);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                }
                nativeComplete(box);
            }
        });
    }

    static String callRunnable(Runnable runnable) {
        try {
            runnable.run();
            return "";
        } catch (Throwable thrown) {
            return thrown.getClass().getName();
        }
    }

    static int callOnThread(final Runnable runnable) {
        final int[] box = new int[] {-1};
        Thread thread = new Thread(new Runnable() {
            @Override
            public void run() {
                try {
                    runnable.run();
                    box[0] = 1;
                } catch (Throwable thrown) {
                    box[0] = -1;
                }
            }
        });
        thread.start();
        try {
            thread.join(5000);
        } catch (InterruptedException interrupted) {
            return -3;
        }
        if (thread.isAlive()) {
            return -2;
        }
        return box[0];
    }

    static native void nativePostFromThread();

    static int postFromThread() {
        Thread thread = new Thread(new Runnable() {
            @Override
            public void run() {
                nativePostFromThread();
            }
        });
        thread.start();
        try {
            thread.join(5000);
        } catch (InterruptedException interrupted) {
            return -3;
        }
        if (thread.isAlive()) {
            return -2;
        }
        return 1;
    }

    static int crossThread() {
        final int[] box = new int[] {-1};
        Thread thread = new Thread(new Runnable() {
            public void run() {
                box[0] = nativeTouch();
            }
        });
        thread.start();
        try {
            thread.join(5000);
        } catch (InterruptedException interrupted) {
            return -3;
        }
        if (thread.isAlive()) {
            return -2;
        }
        return box[0];
    }
}

/** Process shell for MoonBit's native test entry. The test itself is MoonBit. */
public class MainActivity extends Activity {
    static {
        System.loadLibrary("mbt_device");
    }

    private native int runTests(String spec);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Probe.current = this;
        final String spec;
        if (getIntent() != null && getIntent().getStringExtra("spec") != null) {
            spec = getIntent().getStringExtra("spec");
        } else {
            spec = "";
        }
        Probe.startTicks();
        // Tests run off the main thread so Looper.loop keeps dispatching.
        new Thread(new Runnable() {
            @Override
            public void run() {
                int code;
                try {
                    code = runTests(spec);
                } catch (Throwable thrown) {
                    String expected = Probe.expect;
                    if (expected != null && expected.equals(thrown.getClass().getName())) {
                        Log.i("jni-test", "java-exception-ok=" + thrown.getClass().getName());
                        code = 0;
                    } else {
                        Log.i("jni-test", "java-exception-unexpected=" + thrown.getClass().getName()
                                + ": " + thrown.getMessage());
                        code = 1;
                    }
                }
                final int done = code;
                new Handler(Looper.getMainLooper()).post(new Runnable() {
                    @Override
                    public void run() {
                        Log.i("jni-test", "activity-exit=" + done);
                        finish();
                    }
                });
            }
        }).start();
    }
}
