package research.mbt.testharness;

import androidx.lifecycle.ViewModel;

/** Concrete ViewModel for the lifecycle tests (ViewModel is abstract). */
public class ProbeViewModel extends ViewModel {
    static int cleared;

    @Override
    protected void onCleared() {
        cleared += 1;
    }

    static int clearedCount() {
        return cleared;
    }
}
