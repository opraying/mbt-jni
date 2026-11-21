package research.mbt.testharness;

import android.content.Context;
import androidx.annotation.NonNull;
import androidx.work.Worker;
import androidx.work.WorkerParameters;

/** Worker for the WorkManager test: counts runs, echoes its input. */
public class ProbeWorker extends Worker {
    static volatile int runs;
    static volatile String lastInput = "";

    public ProbeWorker(@NonNull Context context, @NonNull WorkerParameters params) {
        super(context, params);
    }

    @NonNull
    @Override
    public Result doWork() {
        String in = getInputData().getString("msg");
        lastInput = in == null ? "" : in;
        runs += 1;
        return Result.success();
    }

    static int runCount() {
        return runs;
    }

    static int inputHash() {
        return lastInput.hashCode();
    }
}