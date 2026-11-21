package mbt.runtime;

import java.lang.ref.Cleaner;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;
import java.util.concurrent.ConcurrentHashMap;

/**
 * One native invocation handler for every interface proxy, and the entry
 * points of the generated subclass stubs (mbt.sub.*, see JniTools/TRANSLATOR.md).
 */
public final class MbtHandler implements InvocationHandler {
    private static final Cleaner CLEANER = Cleaner.create();
    private static final ConcurrentHashMap<String, Long> FACTORIES = new ConcurrentHashMap<>();
    private final long handle;

    private MbtHandler(long handle) {
        this.handle = handle;
    }

    public static Object proxy(ClassLoader loader, Class<?>[] ifaces, long handle) {
        MbtHandler handler = new MbtHandler(handle);
        Object proxy = Proxy.newProxyInstance(loader, ifaces, handler);
        CLEANER.register(proxy, new Releaser(handle));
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
        CLEANER.register(owner, new Releaser(handle));
    }

    /** MoonBit `register_override_factory`. Replaces (and releases) an earlier factory. */
    public static void registerFactory(String stub, long handle) {
        Long old = FACTORIES.put(stub, handle);
        if (old != null) {
            release(old);
        }
    }

    /** A stub constructor called by Java code: the factory pins the MoonBit side. */
    public static long adopt(String stub, Object self) {
        Long factory = FACTORIES.get(stub);
        if (factory == null) {
            throw new IllegalStateException("no MoonBit factory registered for " + stub);
        }
        Object made = nativeInvoke(factory, stub, new Object[] {self});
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

    private static final class Releaser implements Runnable {
        private final long handle;

        Releaser(long handle) {
            this.handle = handle;
        }

        @Override
        public void run() {
            release(handle);
        }
    }
}