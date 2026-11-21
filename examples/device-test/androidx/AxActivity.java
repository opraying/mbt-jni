package research.mbt.testharness;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import androidx.appcompat.app.AppCompatActivity;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** AppCompat host for the androidx device tests. */
public class AxActivity extends AppCompatActivity {
    static volatile AxActivity current;
    static final CountDownLatch resumed = new CountDownLatch(1);

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        current = this;
    }

    @Override
    protected void onResume() {
        super.onResume();
        resumed.countDown();
    }

    /** Start it from the harness activity; wait (off the main thread) until resumed. */
    static AppCompatActivity launch() {
        if (current == null) {
            Activity from = Probe.activity();
            from.startActivity(new Intent(from, AxActivity.class));
        }
        try {
            resumed.await(20, TimeUnit.SECONDS);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        }
        return current;
    }
}
