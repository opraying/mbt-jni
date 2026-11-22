package mbt.runtime;

import java.lang.ref.PhantomReference;
import java.lang.ref.ReferenceQueue;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.Collections;
import java.util.HashMap;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/**
 * One native invocation handler for every interface proxy, and the entry
 * points of the generated subclass stubs (mbt.sub.*, see JniTools/TRANSLATOR.md).
 *
 * <p>A proxy or stub owner is tracked by a {@link PhantomReference} on one
 * queue; one daemon thread ("mbt-release") releases the MoonBit handle once
 * the owner is collected. This is what {@code java.lang.ref.Cleaner} does
 * internally, without its per-registration Cleanable object and with the
 * leak tests and soak runs it was validated by.
 * scripts/check-min-sdk.sh keeps APIs above minSdk out of this file.
 */
public final class MbtHandler implements InvocationHandler {
    /** Guarded by itself. One factory per stub class. */
    private static final HashMap<String, Factory> FACTORIES = new HashMap<>();
    private final long handle;

    private MbtHandler(long handle) {
        this.handle = handle;
    }

    public static Object proxy(ClassLoader loader, Class<?>[] ifaces, long handle) {
        MbtHandler handler = new MbtHandler(handle);
        Object proxy = Proxy.newProxyInstance(loader, ifaces, handler);
        Reaper.track(proxy, handle);
        return proxy;
    }

    @Override
    public Object invoke(Object proxy, Method method, Object[] args) {
        Class<?> owner = method.getDeclaringClass();
        String name = method.getName();
        if (owner == Object.class) {
            if (name.equals("hashCode")) {
                return System.identityHashCode(proxy);
            }
            if (name.equals("equals")) {
                return args != null && args.length > 0 && proxy == args[0];
            }
            if (name.equals("toString")) {
                return "MbtHandler@" + Integer.toHexString(System.identityHashCode(proxy));
            }
        }
        return nativeInvoke(handle, name, args);
    }

    /** A stub method: `args[0]` is the stub, then its arguments (boxed). */
    public static Object call(long handle, String key, Object[] args) {
        return nativeInvoke(handle, key, args);
    }

    /** A stub constructor: release `handle` once `owner` is collected. */
    public static void track(Object owner, long handle) {
        Reaper.track(owner, handle);
    }

    /**
     * MoonBit `register_override_factory`. One factory per stub class: a
     * second registration throws IllegalStateException (the caller releases
     * `handle`); use {@link #replaceFactory}.
     */
    public static void registerFactory(String stub, long handle) {
        synchronized (FACTORIES) {
            if (FACTORIES.containsKey(stub)) {
                throw new IllegalStateException(
                        "a MoonBit factory is already registered for " + stub
                                + " (one per stub class; use replace_impl_factory)");
            }
            FACTORIES.put(stub, new Factory(handle));
        }
    }

    /**
     * MoonBit `replace_override_factory`: installs `handle` and retires the
     * earlier factory, if any. A retired factory is released once the
     * `adopt` calls already running on it return.
     */
    public static void replaceFactory(String stub, long handle) {
        Factory old;
        synchronized (FACTORIES) {
            old = FACTORIES.put(stub, new Factory(handle));
            if (old != null && !old.retire()) {
                old = null;
            }
        }
        if (old != null) {
            release(old.handle);
        }
    }

    /** A stub constructor called by Java code: the factory pins the MoonBit side. */
    public static long adopt(String stub, Object self) {
        Factory factory;
        synchronized (FACTORIES) {
            factory = FACTORIES.get(stub);
            if (factory == null) {
                throw new IllegalStateException("no MoonBit factory registered for " + stub);
            }
            factory.users++;
        }
        Object made;
        try {
            made = nativeInvoke(factory.handle, stub, new Object[] {self});
        } finally {
            boolean free;
            synchronized (FACTORIES) {
                factory.users--;
                free = factory.retired && factory.users == 0;
            }
            if (free) {
                release(factory.handle);
            }
        }
        if (!(made instanceof Long)) {
            throw new IllegalStateException("MoonBit factory returned no handle for " + stub);
        }
        return (Long) made;
    }

    public static boolean toBool(Object value) {
        return value != null && (Boolean) value;
    }

    public static char toChar(Object value) {
        return value == null ? 0 : (Character) value;
    }

    public static byte toByte(Object value) {
        return value == null ? 0 : ((Number) value).byteValue();
    }

    public static short toShort(Object value) {
        return value == null ? 0 : ((Number) value).shortValue();
    }

    public static int toInt(Object value) {
        return value == null ? 0 : ((Number) value).intValue();
    }

    public static long toLong(Object value) {
        return value == null ? 0 : ((Number) value).longValue();
    }

    public static float toFloat(Object value) {
        return value == null ? 0 : ((Number) value).floatValue();
    }

    public static double toDouble(Object value) {
        return value == null ? 0 : ((Number) value).doubleValue();
    }

    private static native Object nativeInvoke(long handle, String name, Object[] args);

    private static native void release(long handle);

    /** A registered factory handle; `users`/`retired` are guarded by FACTORIES. */
    private static final class Factory {
        final long handle;
        int users;
        boolean retired;

        Factory(long handle) {
            this.handle = handle;
        }

        /** Marks it replaced; true when no `adopt` is using it (release now). */
        boolean retire() {
            retired = true;
            return users == 0;
        }
    }

    /** Releases `handle` after the referent is collected (one per tracked owner). */
    private static final class Releaser extends PhantomReference<Object> {
        final long handle;

        Releaser(Object owner, long handle, ReferenceQueue<Object> queue) {
            super(owner, queue);
            this.handle = handle;
        }
    }

    /**
     * The release thread, started on the first `track`. LIVE keeps each
     * Releaser reachable until its referent is collected and it is dequeued.
     */
    private static final class Reaper implements Runnable {
        private static final ReferenceQueue<Object> QUEUE = new ReferenceQueue<>();
        private static final Set<Releaser> LIVE =
                Collections.newSetFromMap(new ConcurrentHashMap<Releaser, Boolean>());

        static {
            Thread thread = new Thread(new Reaper(), "mbt-release");
            thread.setDaemon(true);
            thread.start();
        }

        static void track(Object owner, long handle) {
            LIVE.add(new Releaser(owner, handle, QUEUE));
        }

        @Override
        public void run() {
            while (true) {
                Releaser ref;
                try {
                    ref = (Releaser) QUEUE.remove();
                } catch (InterruptedException e) {
                    continue;
                }
                if (LIVE.remove(ref)) {
                    try {
                        release(ref.handle);
                    } catch (Throwable t) {
                        // Keep the thread alive; the handle is lost (a leak).
                    }
                }
            }
        }
    }
}
