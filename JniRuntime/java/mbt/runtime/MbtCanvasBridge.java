package mbt.runtime;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PorterDuff;
import android.graphics.PorterDuffXfermode;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.text.StaticLayout;
import android.text.TextPaint;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.charset.StandardCharsets;

/**
 * Single-crossing binary command-buffer Canvas executor and batched text-metrics
 * helper compiled into every APK.
 *
 * <p>All Android/JDK APIs used here are at or below minSdk 33 (verified by
 * scripts/check-min-sdk.sh).
 */
public final class MbtCanvasBridge {
    private static final int OP_SAVE = 1;
    private static final int OP_RESTORE = 2;
    private static final int OP_TRANSLATE = 3;
    private static final int OP_SCALE = 4;
    private static final int OP_ROTATE = 5;
    private static final int OP_CLIP_RECT = 6;
    private static final int OP_CLIP_ROUND_RECT = 7;

    private static final int OP_FILL_RECT = 16;
    private static final int OP_STROKE_RECT = 17;
    private static final int OP_FILL_ROUND_RECT = 18;
    private static final int OP_STROKE_ROUND_RECT = 19;
    private static final int OP_DRAW_LINE = 20;
    private static final int OP_DRAW_CIRCLE = 21;
    private static final int OP_CLEAR_RECT = 22;

    private static final int OP_DRAW_TEXT = 32;
    private static final int OP_DRAW_BITMAP_RGBA = 33;

    private static final int TEXT_METRICS_STRIDE_BYTES = 36;

    private static final Typeface[] TYPEFACE_CACHE = new Typeface[16];

    private static final ThreadLocal<Scratch> SCRATCH = new ThreadLocal<Scratch>() {
        @Override
        protected Scratch initialValue() {
            return new Scratch();
        }
    };

    private MbtCanvasBridge() {}

    private static final class Scratch {
        final Paint fillPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint strokePaint = new Paint(Paint.ANTI_ALIAS_FLAG);
        final Paint clearPaint = new Paint();
        final TextPaint textPaint = new TextPaint(Paint.ANTI_ALIAS_FLAG);
        final Paint bitmapPaint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
        final Path clipPath = new Path();
        final Rect srcRect = new Rect();
        final RectF dstRect = new RectF();
        final Paint.FontMetrics fontMetrics = new Paint.FontMetrics();
        byte[] utf8Scratch = new byte[256];

        Scratch() {
            fillPaint.setStyle(Paint.Style.FILL);
            strokePaint.setStyle(Paint.Style.STROKE);
            clearPaint.setStyle(Paint.Style.FILL);
            clearPaint.setXfermode(new PorterDuffXfermode(PorterDuff.Mode.CLEAR));
        }

        byte[] ensureUtf8(int len) {
            if (utf8Scratch.length < len) {
                int cap = Math.max(len, utf8Scratch.length * 2);
                utf8Scratch = new byte[cap];
            }
            return utf8Scratch;
        }
    }

    private static Typeface resolveTypeface(int fontFlags) {
        int idx = fontFlags & 0x0F;
        Typeface cached = TYPEFACE_CACHE[idx];
        if (cached != null) {
            return cached;
        }
        int style;
        switch (idx & 0x03) {
            case 1:
                style = Typeface.BOLD;
                break;
            case 2:
                style = Typeface.ITALIC;
                break;
            case 3:
                style = Typeface.BOLD_ITALIC;
                break;
            default:
                style = Typeface.NORMAL;
                break;
        }
        Typeface base;
        switch ((idx >> 2) & 0x03) {
            case 0:
                base = Typeface.SANS_SERIF;
                break;
            case 1:
                base = Typeface.SERIF;
                break;
            case 2:
                base = Typeface.MONOSPACE;
                break;
            default:
                base = Typeface.DEFAULT;
                break;
        }
        Typeface created = Typeface.create(base, style);
        TYPEFACE_CACHE[idx] = created;
        return created;
    }

    private static String readUtf8(ByteBuffer view, int len, Scratch scratch) {
        if (len == 0) {
            return "";
        }
        byte[] tmp = scratch.ensureUtf8(len);
        view.get(tmp, 0, len);
        return new String(tmp, 0, len, StandardCharsets.UTF_8);
    }

    /**
     * Executes a little-endian binary draw command buffer onto {@code canvas}.
     * Returns the number of executed operations (>= 0), or a negative error code
     * (-1 invalid/truncated buffer, -2 unknown opcode, -3 invalid payload).
     */
    public static int executeBuffer(Canvas canvas, ByteBuffer buf, int length) {
        if (canvas == null || buf == null || length < 0 || length > buf.capacity()) {
            return -1;
        }
        if (length == 0) {
            return 0;
        }
        ByteBuffer view = buf.duplicate();
        view.clear();
        view.limit(length);
        view.order(ByteOrder.LITTLE_ENDIAN);

        Scratch s = SCRATCH.get();
        int initialSave = canvas.getSaveCount();
        int saveDepth = 0;
        int executed = 0;
        boolean ok = false;
        try {
            while (view.hasRemaining()) {
                int op = view.get() & 0xFF;
                switch (op) {
                    case OP_SAVE: {
                        canvas.save();
                        saveDepth++;
                        break;
                    }
                    case OP_RESTORE: {
                        if (saveDepth > 0) {
                            canvas.restore();
                            saveDepth--;
                        }
                        break;
                    }
                    case OP_TRANSLATE: {
                        if (view.remaining() < 8) {
                            return -1;
                        }
                        float dx = view.getFloat();
                        float dy = view.getFloat();
                        canvas.translate(dx, dy);
                        break;
                    }
                    case OP_SCALE: {
                        if (view.remaining() < 8) {
                            return -1;
                        }
                        float sx = view.getFloat();
                        float sy = view.getFloat();
                        canvas.scale(sx, sy);
                        break;
                    }
                    case OP_ROTATE: {
                        if (view.remaining() < 12) {
                            return -1;
                        }
                        float deg = view.getFloat();
                        float px = view.getFloat();
                        float py = view.getFloat();
                        canvas.rotate(deg, px, py);
                        break;
                    }
                    case OP_CLIP_RECT: {
                        if (view.remaining() < 16) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        canvas.clipRect(l, t, r, b);
                        break;
                    }
                    case OP_CLIP_ROUND_RECT: {
                        if (view.remaining() < 24) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        float rx = view.getFloat();
                        float ry = view.getFloat();
                        s.clipPath.reset();
                        s.clipPath.addRoundRect(l, t, r, b, rx, ry, Path.Direction.CW);
                        canvas.clipPath(s.clipPath);
                        break;
                    }
                    case OP_FILL_RECT: {
                        if (view.remaining() < 20) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        int argb = view.getInt();
                        s.fillPaint.setColor(argb);
                        canvas.drawRect(l, t, r, b, s.fillPaint);
                        break;
                    }
                    case OP_STROKE_RECT: {
                        if (view.remaining() < 24) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        float sw = view.getFloat();
                        int argb = view.getInt();
                        s.strokePaint.setStrokeWidth(sw);
                        s.strokePaint.setColor(argb);
                        canvas.drawRect(l, t, r, b, s.strokePaint);
                        break;
                    }
                    case OP_FILL_ROUND_RECT: {
                        if (view.remaining() < 28) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        float rx = view.getFloat();
                        float ry = view.getFloat();
                        int argb = view.getInt();
                        s.fillPaint.setColor(argb);
                        canvas.drawRoundRect(l, t, r, b, rx, ry, s.fillPaint);
                        break;
                    }
                    case OP_STROKE_ROUND_RECT: {
                        if (view.remaining() < 32) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        float rx = view.getFloat();
                        float ry = view.getFloat();
                        float sw = view.getFloat();
                        int argb = view.getInt();
                        s.strokePaint.setStrokeWidth(sw);
                        s.strokePaint.setColor(argb);
                        canvas.drawRoundRect(l, t, r, b, rx, ry, s.strokePaint);
                        break;
                    }
                    case OP_DRAW_LINE: {
                        if (view.remaining() < 24) {
                            return -1;
                        }
                        float x0 = view.getFloat();
                        float y0 = view.getFloat();
                        float x1 = view.getFloat();
                        float y1 = view.getFloat();
                        float sw = view.getFloat();
                        int argb = view.getInt();
                        s.strokePaint.setStrokeWidth(sw);
                        s.strokePaint.setColor(argb);
                        canvas.drawLine(x0, y0, x1, y1, s.strokePaint);
                        break;
                    }
                    case OP_DRAW_CIRCLE: {
                        if (view.remaining() < 21) {
                            return -1;
                        }
                        float cx = view.getFloat();
                        float cy = view.getFloat();
                        float r = view.getFloat();
                        float sw = view.getFloat();
                        int argb = view.getInt();
                        int style = view.get() & 0xFF;
                        if (style == 1) {
                            s.strokePaint.setStrokeWidth(sw);
                            s.strokePaint.setColor(argb);
                            canvas.drawCircle(cx, cy, r, s.strokePaint);
                        } else {
                            s.fillPaint.setColor(argb);
                            canvas.drawCircle(cx, cy, r, s.fillPaint);
                        }
                        break;
                    }
                    case OP_CLEAR_RECT: {
                        if (view.remaining() < 16) {
                            return -1;
                        }
                        float l = view.getFloat();
                        float t = view.getFloat();
                        float r = view.getFloat();
                        float b = view.getFloat();
                        canvas.drawRect(l, t, r, b, s.clearPaint);
                        break;
                    }
                    case OP_DRAW_TEXT: {
                        if (view.remaining() < 17) {
                            return -1;
                        }
                        float x = view.getFloat();
                        float y = view.getFloat();
                        float size = view.getFloat();
                        int argb = view.getInt();
                        int flags = view.get() & 0xFF;
                        int utf8Len = view.getInt();
                        if (utf8Len < 0) {
                            return -3;
                        }
                        if (view.remaining() < utf8Len) {
                            return -1;
                        }
                        String text = readUtf8(view, utf8Len, s);
                        s.textPaint.setTextSize(size);
                        s.textPaint.setColor(argb);
                        s.textPaint.setTypeface(resolveTypeface(flags));
                        canvas.drawText(text, x, y, s.textPaint);
                        break;
                    }
                    case OP_DRAW_BITMAP_RGBA: {
                        if (view.remaining() < 29) {
                            return -1;
                        }
                        float dstL = view.getFloat();
                        float dstT = view.getFloat();
                        float dstR = view.getFloat();
                        float dstB = view.getFloat();
                        int imgW = view.getInt();
                        int imgH = view.getInt();
                        int alpha = view.get() & 0xFF;
                        int rgbaLen = view.getInt();
                        if (imgW <= 0 || imgH <= 0 || rgbaLen < 0
                                || ((long) imgW * (long) imgH * 4L) != (long) rgbaLen) {
                            return -3;
                        }
                        if (view.remaining() < rgbaLen) {
                            return -1;
                        }
                        ByteBuffer pixelView = view.slice();
                        pixelView.limit(rgbaLen);
                        view.position(view.position() + rgbaLen);
                        Bitmap bmp = Bitmap.createBitmap(imgW, imgH, Bitmap.Config.ARGB_8888);
                        try {
                            bmp.copyPixelsFromBuffer(pixelView);
                            s.srcRect.set(0, 0, imgW, imgH);
                            s.dstRect.set(dstL, dstT, dstR, dstB);
                            s.bitmapPaint.setAlpha(alpha);
                            canvas.drawBitmap(bmp, s.srcRect, s.dstRect, s.bitmapPaint);
                        } finally {
                            bmp.recycle();
                        }
                        break;
                    }
                    default:
                        return -2;
                }
                executed++;
            }
            ok = true;
            return executed;
        } finally {
            if (!ok) {
                canvas.restoreToCount(initialSave);
            }
        }
    }

    /** Byte-array convenience wrapper around {@link #executeBuffer}. */
    public static int executeBytes(Canvas canvas, byte[] data, int length) {
        if (data == null || length < 0 || length > data.length) {
            return -1;
        }
        return executeBuffer(canvas, ByteBuffer.wrap(data, 0, length), length);
    }

    /**
     * Measures a batch of strings in a single JNI call.
     *
     * <p>Request format (little-endian): {@code count:i32}, followed by {@code count} items of
     * {@code [textSize:f32, maxWidth:f32, flags:u8, utf8Len:i32, utf8[utf8Len]]}.
     * Output format: {@code count} records of 36 bytes:
     * {@code [width:f32, height:f32, ascent:f32, descent:f32, leading:f32, top:f32, bottom:f32, baseline:f32, lineCount:i32]}.
     */
    public static int measureTextBatchInto(ByteBuffer reqBuf, int reqLen, ByteBuffer outBuf) {
        if (reqBuf == null || outBuf == null || reqLen < 4 || reqLen > reqBuf.capacity()) {
            return -1;
        }
        ByteBuffer in = reqBuf.duplicate();
        in.clear();
        in.limit(reqLen);
        in.order(ByteOrder.LITTLE_ENDIAN);

        int count = in.getInt();
        if (count < 0) {
            return -1;
        }
        if (count == 0) {
            return 0;
        }
        long neededOut = (long) count * (long) TEXT_METRICS_STRIDE_BYTES;
        if (neededOut > (long) outBuf.capacity()) {
            return -2;
        }

        ByteBuffer out = outBuf.duplicate();
        out.clear();
        out.order(ByteOrder.LITTLE_ENDIAN);

        Scratch s = SCRATCH.get();
        Paint.FontMetrics fm = s.fontMetrics;
        for (int i = 0; i < count; i++) {
            if (in.remaining() < 13) {
                return -1;
            }
            float textSize = in.getFloat();
            float maxWidth = in.getFloat();
            int flags = in.get() & 0xFF;
            int utf8Len = in.getInt();
            if (utf8Len < 0) {
                return -3;
            }
            if (in.remaining() < utf8Len) {
                return -1;
            }
            String text = readUtf8(in, utf8Len, s);

            s.textPaint.setTextSize(textSize);
            s.textPaint.setTypeface(resolveTypeface(flags & 0x0F));
            s.textPaint.getFontMetrics(fm);

            float width;
            float height;
            float ascent;
            float descent;
            float baseline;
            int lineCount;
            if (maxWidth <= 0.0f) {
                width = text.isEmpty() ? 0.0f : s.textPaint.measureText(text);
                ascent = fm.ascent;
                descent = fm.descent;
                height = fm.descent - fm.ascent;
                baseline = -fm.ascent;
                lineCount = 1;
            } else {
                int outerW = Math.max(1, (int) Math.ceil(maxWidth));
                boolean includePad = (flags & 0x10) != 0;
                StaticLayout layout = StaticLayout.Builder
                        .obtain(text, 0, text.length(), s.textPaint, outerW)
                        .setIncludePad(includePad)
                        .build();
                lineCount = Math.max(1, layout.getLineCount());
                float maxLineW = 0.0f;
                for (int line = 0; line < lineCount; line++) {
                    float lw = layout.getLineWidth(line);
                    if (lw > maxLineW) {
                        maxLineW = lw;
                    }
                }
                width = maxLineW;
                height = (float) layout.getHeight();
                ascent = (float) layout.getLineAscent(0);
                descent = (float) layout.getLineDescent(lineCount - 1);
                baseline = (float) layout.getLineBaseline(0);
            }

            out.putFloat(width);
            out.putFloat(height);
            out.putFloat(ascent);
            out.putFloat(descent);
            out.putFloat(fm.leading);
            out.putFloat(fm.top);
            out.putFloat(fm.bottom);
            out.putFloat(baseline);
            out.putInt(lineCount);
        }
        return count;
    }

    /** Byte-array convenience wrapper around {@link #measureTextBatchInto}. */
    public static byte[] measureTextBatchBytes(byte[] reqData, int reqLen) {
        if (reqData == null || reqLen < 4 || reqLen > reqData.length) {
            return null;
        }
        ByteBuffer in = ByteBuffer.wrap(reqData, 0, reqLen).order(ByteOrder.LITTLE_ENDIAN);
        int count = in.getInt();
        if (count < 0 || (long) count * (long) TEXT_METRICS_STRIDE_BYTES > (long) Integer.MAX_VALUE) {
            return null;
        }
        byte[] outBytes = new byte[count * TEXT_METRICS_STRIDE_BYTES];
        ByteBuffer out = ByteBuffer.wrap(outBytes);
        int rc = measureTextBatchInto(ByteBuffer.wrap(reqData, 0, reqLen), reqLen, out);
        return rc < 0 ? null : outBytes;
    }
}
