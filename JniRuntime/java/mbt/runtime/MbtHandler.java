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
    private static boolean libLoaded;
    private static boolean bootstrapped;
    private static volatile boolean crashHandlerInstalled;
    private final long handle;
    private final boolean withSig;

    private static void appendJsonEscaped(StringBuilder sb, String s) {
        if (s == null) {
            return;
        }
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c == '"' || c == '\\') {
                sb.append('\\').append(c);
            } else if (c == '\n') {
                sb.append("\\n");
            } else if (c == '\r') {
                sb.append("\\r");
            } else if (c >= 0x20) {
                sb.append(c);
            }
        }
    }

    /** Idempotently installs a default Java UncaughtExceptionHandler that persists crash JSON. */
    public static void installCrashHandler() {
        if (crashHandlerInstalled) {
            return;
        }
        synchronized (MbtHandler.class) {
            if (crashHandlerInstalled) {
                return;
            }
            crashHandlerInstalled = true;
            final Thread.UncaughtExceptionHandler prev = Thread.getDefaultUncaughtExceptionHandler();
            Thread.setDefaultUncaughtExceptionHandler(new Thread.UncaughtExceptionHandler() {
                @Override
                public void uncaughtException(Thread thread, Throwable ex) {
                    try {
                        StringBuilder sb = new StringBuilder();
                        sb.append("{\"kind\":\"java_exception\",\"thread\":\"");
                        appendJsonEscaped(sb, thread != null ? thread.getName() : "?");
                        sb.append("\",\"reason\":\"");
                        appendJsonEscaped(sb, ex != null ? (ex.getClass().getName() + ": " + ex.getMessage()) : "?");
                        sb.append("\",\"frames\":[");
                        if (ex != null) {
                            StackTraceElement[] frames = ex.getStackTrace();
                            int limit = frames != null ? Math.min(frames.length, 16) : 0;
                            for (int i = 0; i < limit; i++) {
                                if (i > 0) {
                                    sb.append(',');
                                }
                                sb.append('"');
                                appendJsonEscaped(sb, frames[i].toString());
                                sb.append('"');
                            }
                        }
                        sb.append("]}\n");
                        nativeWriteJavaCrash(sb.toString().getBytes("UTF-8"));
                    } catch (Throwable ignored) {
                        // Never mask the original uncaught exception.
                    }
                    if (prev != null) {
                        prev.uncaughtException(thread, ex);
                    }
                }
            });
        }
    }

    /** Idempotently loads the app's MoonBit native shared library. */
    public static synchronized void ensureLoaded(String libName) {
        if (!libLoaded && libName != null && !libName.isEmpty()) {
            libLoaded = true;
            System.loadLibrary(libName);
        }
        installCrashHandler();
    }

    /** Idempotently binds the ClassLoader and runs MoonBit init before stub adoption. */
    public static void bootstrap(Object owner) {
        if (!bootstrapped) {
            synchronized (MbtHandler.class) {
                if (!bootstrapped) {
                    bootstrapped = true;
                    nativeBootstrap(owner);
                }
            }
        }
        installCrashHandler();
    }

    private MbtHandler(long handle, boolean withSig) {
        this.handle = handle;
        this.withSig = withSig;
    }

    public static Object proxy(ClassLoader loader, Class<?>[] ifaces, long handle) {
        MbtHandler handler = new MbtHandler(handle, false);
        Object proxy = Proxy.newProxyInstance(loader, ifaces, handler);
        Reaper.track(proxy, handle);
        return proxy;
    }

    public static Object proxySig(ClassLoader loader, Class<?>[] ifaces, long handle) {
        MbtHandler handler = new MbtHandler(handle, true);
        Object proxy = Proxy.newProxyInstance(loader, ifaces, handler);
        Reaper.track(proxy, handle);
        return proxy;
    }

    private static void appendDescriptor(StringBuilder sb, Class<?> cls) {
        if (cls == boolean.class) {
            sb.append('Z');
        } else if (cls == byte.class) {
            sb.append('B');
        } else if (cls == char.class) {
            sb.append('C');
        } else if (cls == short.class) {
            sb.append('S');
        } else if (cls == int.class) {
            sb.append('I');
        } else if (cls == long.class) {
            sb.append('J');
        } else if (cls == float.class) {
            sb.append('F');
        } else if (cls == double.class) {
            sb.append('D');
        } else if (cls == void.class) {
            sb.append('V');
        } else if (cls.isArray()) {
            sb.append(cls.getName().replace('.', '/'));
        } else {
            sb.append('L').append(cls.getName().replace('.', '/')).append(';');
        }
    }

    private static String methodDescriptor(Method method) {
        StringBuilder sb = new StringBuilder();
        sb.append('(');
        Class<?>[] params = method.getParameterTypes();
        for (int i = 0; i < params.length; i++) {
            appendDescriptor(sb, params[i]);
        }
        sb.append(')');
        appendDescriptor(sb, method.getReturnType());
        return sb.toString();
    }

    private static boolean isObjectMethod(Method method) {
        String name = method.getName();
        Class<?>[] params = method.getParameterTypes();
        if (name.equals("hashCode") && params.length == 0 && method.getReturnType() == int.class) {
            return true;
        }
        if (name.equals("equals")
                && params.length == 1
                && params[0] == Object.class
                && method.getReturnType() == boolean.class) {
            return true;
        }
        return name.equals("toString")
                && params.length == 0
                && method.getReturnType() == String.class;
    }

    @Override
    public Object invoke(Object proxy, Method method, Object[] args) {
        Class<?> owner = method.getDeclaringClass();
        String name = method.getName();
        if (owner == Object.class || (withSig && isObjectMethod(method))) {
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
        String key = withSig ? name + methodDescriptor(method) : name;
        return nativeInvoke(handle, key, args);
    }

    /** A stub method: `args[0]` is the stub, then its arguments (boxed). */
    public static Object call(long handle, String key, Object[] args) {
        return nativeInvoke(handle, key, args);
    }

    /** Direct unboxed fast paths for hot @jni_subclass signatures (zero boxing, zero Object[]). */
    public static void callV(long handle, String key, Object self) {
        nativeInvokeV(handle, key, self);
    }

    public static void callIV(long handle, String key, Object self, int a0) {
        nativeInvokeIV(handle, key, self, a0);
    }

    public static void callIIV(long handle, String key, Object self, int a0, int a1) {
        nativeInvokeIIV(handle, key, self, a0, a1);
    }

    public static void callIIIIV(
            long handle, String key, Object self, int a0, int a1, int a2, int a3) {
        nativeInvokeIIIIV(handle, key, self, a0, a1, a2, a3);
    }

    public static void callZIIIIV(
            long handle, String key, Object self, boolean a0, int a1, int a2, int a3, int a4) {
        nativeInvokeZIIIIV(handle, key, self, a0, a1, a2, a3, a4);
    }

    public static void callLV(long handle, String key, Object self, Object a0) {
        nativeInvokeLV(handle, key, self, a0);
    }

    public static boolean callLZ(long handle, String key, Object self, Object a0) {
        return nativeInvokeLZ(handle, key, self, a0);
    }

    /** A stub constructor: release `handle` once `owner` is collected. */
    public static void track(Object owner, long handle) {
        Reaper.track(owner, handle);
    }

    /** A direct buffer backing allocation: `free(ptr)` once `owner` is collected. */
    public static void trackNative(Object owner, long ptr) {
        Reaper.trackNative(owner, ptr);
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
        bootstrap(self);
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

    private static native void nativeInvokeV(long handle, String name, Object self);

    private static native void nativeInvokeIV(long handle, String name, Object self, int a0);

    private static native void nativeInvokeIIV(long handle, String name, Object self, int a0, int a1);

    private static native void nativeInvokeIIIIV(
            long handle, String name, Object self, int a0, int a1, int a2, int a3);

    private static native void nativeInvokeZIIIIV(
            long handle, String name, Object self, boolean a0, int a1, int a2, int a3, int a4);

    private static native void nativeInvokeLV(long handle, String name, Object self, Object a0);

    private static native boolean nativeInvokeLZ(long handle, String name, Object self, Object a0);

    private static native void release(long handle);

    private static native void nativeFree(long ptr);

    private static native void nativeBootstrap(Object owner);

    private static native void nativeWriteJavaCrash(byte[] utf8Json);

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

    /** Releases `handle` (or frees native `ptr`) after the referent is collected. */
    private static final class Releaser extends PhantomReference<Object> {
        final long handle;
        final boolean isNative;

        Releaser(Object owner, long handle, boolean isNative, ReferenceQueue<Object> queue) {
            super(owner, queue);
            this.handle = handle;
            this.isNative = isNative;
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
            LIVE.add(new Releaser(owner, handle, false, QUEUE));
        }

        static void trackNative(Object owner, long ptr) {
            LIVE.add(new Releaser(owner, ptr, true, QUEUE));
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
                        if (ref.isNative) {
                            nativeFree(ref.handle);
                        } else {
                            release(ref.handle);
                        }
                    } catch (Throwable t) {
                        // Keep the thread alive; the handle is lost (a leak).
                    }
                }
            }
        }
    }
}
