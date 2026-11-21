package research.mbt.testharness;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.View;
import android.view.ViewTreeObserver;
import java.io.IOException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** Java, not Kotlin: the harness must not pull in kotlin-stdlib. */
class Probe {
    static int hits;
    static String expect;
    public static final int CONST = 7;
    static Activity current;
    /** Set on the main thread when the window's first frame has drawn. */
    static volatile boolean firstFrameDrawn;

    static Activity activity() {
        return current;
    }

    static boolean firstFrameDrawn() {
        return firstFrameDrawn;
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

    static int runConcurrentWithMain(
            final Runnable bgTask,
            final Runnable mainTask,
            final int threads,
            final int iters,
            final int mainPosts) {
        ExecutorService pool = Executors.newFixedThreadPool(threads);
        final AtomicInteger ok = new AtomicInteger(0);
        final AtomicInteger errs = new AtomicInteger(0);
        final CountDownLatch mainLatch = new CountDownLatch(mainPosts);
        Handler mainHandler = new Handler(Looper.getMainLooper());
        for (int m = 0; m < mainPosts; m++) {
            mainHandler.post(new Runnable() {
                @Override
                public void run() {
                    try {
                        mainTask.run();
                        ok.incrementAndGet();
                    } catch (Throwable t) {
                        errs.incrementAndGet();
                    } finally {
                        mainLatch.countDown();
                    }
                }
            });
        }
        for (int t = 0; t < threads; t++) {
            pool.execute(new Runnable() {
                @Override
                public void run() {
                    for (int i = 0; i < iters; i++) {
                        try {
                            bgTask.run();
                            ok.incrementAndGet();
                        } catch (Throwable ex) {
                            errs.incrementAndGet();
                        }
                    }
                }
            });
        }
        pool.shutdown();
        try {
            if (!pool.awaitTermination(30, TimeUnit.SECONDS)) {
                pool.shutdownNow();
                return -2;
            }
            if (!mainLatch.await(15, TimeUnit.SECONDS)) {
                return -3;
            }
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            return -4;
        }
        if (errs.get() != 0) {
            return -1000 - errs.get();
        }
        return ok.get();
    }

    static void completeBoxFast(final long box, final int delayMs) {
        Executors.newSingleThreadExecutor().execute(new Runnable() {
            @Override
            public void run() {
                if (delayMs > 0) {
                    try {
                        Thread.sleep(delayMs);
                    } catch (InterruptedException interrupted) {
                        Thread.currentThread().interrupt();
                    }
                }
                nativeComplete(box);
            }
        });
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
        // Start after the first frame. Before it, the main looper is busy with
        // window setup and the first traversal (up to ~1 s on an emulator), so a
        // test that posts to the main looper would race app startup instead of
        // measuring the runtime. The delayed post is a fallback so a window that
        // never draws cannot hang the run; Probe.firstFrameDrawn() reports it.
        final Handler main = new Handler(Looper.getMainLooper());
        final View decor = getWindow().getDecorView();
        final Runnable start = new Runnable() {
            private boolean started;

            @Override
            public void run() {
                if (started) {
                    return;
                }
                started = true;
                startTests(spec);
            }
        };
        final ViewTreeObserver.OnDrawListener[] onDraw = new ViewTreeObserver.OnDrawListener[1];
        onDraw[0] = new ViewTreeObserver.OnDrawListener() {
            @Override
            public void onDraw() {
                if (Probe.firstFrameDrawn) {
                    return;
                }
                Probe.firstFrameDrawn = true;
                // Runs after this traversal returns; listeners cannot be
                // removed from inside onDraw.
                main.post(new Runnable() {
                    @Override
                    public void run() {
                        decor.getViewTreeObserver().removeOnDrawListener(onDraw[0]);
                        start.run();
                    }
                });
            }
        };
        decor.getViewTreeObserver().addOnDrawListener(onDraw[0]);
        main.postDelayed(start, 5000);
    }

    private void startTests(final String spec) {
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
                // Logged from this thread: the result must not wait on the
                // main looper, which may be busy drawing.
                Log.i("jni-test", "test-exit=" + done);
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
