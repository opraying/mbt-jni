package mbt.runtime;

import java.lang.ref.Cleaner;
import java.lang.reflect.InvocationHandler;
import java.lang.reflect.Method;
import java.lang.reflect.Proxy;

/** One native invocation handler for every interface proxy. */
public final class MbtHandler implements InvocationHandler {
    private static final Cleaner CLEANER = Cleaner.create();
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
