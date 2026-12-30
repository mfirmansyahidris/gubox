package io.github.mfirmansyahidris.gubox;

import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteException;
import android.media.MediaScannerConnection;
import android.net.Uri;
import android.os.Environment;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.os.StatFs;
import android.provider.MediaStore;
import android.webkit.MimeTypeMap;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The link to the Mac while this app is open. What waits there goes to Downloads or the
 * clipboard. What has begun is finished also when the app is closed, then the link ends.
 */
final class Inbox implements Receiver.Taker {
    enum Step { LOOKING, CONNECTED, NOT_FOUND }

    /** Android passes on no larger texts. */
    private static final int LARGEST_TEXT = 200_000;

    // All of these on the main thread.
    static Inbox now;
    static Step step = Step.LOOKING;
    static boolean isReceiving, hasText;
    /** Coming now, and those that came since the app was opened. */
    static int files, saved;
    /** A text, or 0. */
    static int problem;
    static long done, total;
    static Uri last;
    static Runnable onChange;

    private static final Handler main = new Handler(Looper.getMainLooper());

    private final Context app;
    private final Sender sender;
    private final PowerManager.WakeLock awake;
    private volatile boolean isOpen = true, isStopped;
    // The thread's own.
    private long before;
    private Uri place;
    private ByteArrayOutputStream text;

    private Inbox(Context app, Pair pair) {
        this.app = app;
        try {
            sender = new Sender(pair, Store.phoneName(app));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
        awake = app.getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "guBOX:receive");
    }

    /** With the app. */
    static void open(Context context) {
        if (now != null) { now.isOpen = true; return; }
        Pair pair = Store.pair(context);
        if (pair == null) return;
        step = Step.LOOKING;
        Inbox inbox = now = new Inbox(context.getApplicationContext(), pair);
        new Thread(inbox::run, "inbox").start();
    }

    /** With the app. */
    static void close() {
        if (now == null) { forget(); return; }
        now.isOpen = false;
        if (isReceiving) return;
        forget();
        drop();
    }

    /** At once, such as when the Mac is unpaired. */
    static void drop() {
        if (now == null) return;
        now.isStopped = true;
        now.sender.stop();
        now = null;
        isReceiving = false;
        changed();
    }

    /** What came was seen. */
    static void forget() {
        files = saved = problem = 0;
        hasText = false;
        last = null;
    }

    private static void changed() {
        if (onChange != null) onChange.run();
        ReceiveService.update();
    }

    private void tell(Runnable change) {
        main.post(() -> {
            if (now != this) return;
            change.run();
            changed();
        });
    }

    private void run() {
        int result = 0;
        try {
            sender.run(new Receiver(this));
        } catch (Sender.NotFound e) {
            // The page says so.
        } catch (Full e) {
            result = R.string.phone_full;
        } catch (IOException | GeneralSecurityException | RuntimeException e) {
            result = R.string.receiving_broken;
        } finally {
            discard();
            if (awake.isHeld()) awake.release();
        }
        int why = result;
        tell(() -> {
            now = null;
            // The rest is still on the Mac.
            if (isReceiving) problem = why;
            isReceiving = false;
            step = Step.NOT_FOUND;
            if (!isOpen && (saved > 0 || hasText)) ReceiveService.result(app);
        });
    }

    // MARK: Receiver.Taker

    @Override public boolean isOpen() { return isOpen; }

    @Override public void found(String macName) {
        tell(() -> {
            Store.setMacName(app, macName);
            step = Step.CONNECTED;
        });
    }

    @Override public List<Receiver.Thing> read(byte[] list) throws IOException {
        List<Receiver.Thing> things = new ArrayList<>();
        try {
            JSONArray all = new JSONArray(new String(list, StandardCharsets.UTF_8));
            for (int i = 0; i < all.length(); i++) {
                JSONObject one = all.getJSONObject(i);
                Receiver.Thing thing = new Receiver.Thing();
                thing.id = Long.parseUnsignedLong(one.getString("id"), 16);
                thing.name = one.getString("name");
                thing.size = one.getLong("size");
                thing.isText = one.getBoolean("text");
                things.add(thing);
            }
        } catch (JSONException | NumberFormatException e) {
            throw new IOException(e);
        }
        return things;
    }

    @Override public boolean has(Receiver.Thing thing) { return Store.has(app, thing.id); }

    @Override public void begin(List<Receiver.Thing> things) {
        int count = 0;
        long size = 0;
        for (Receiver.Thing thing : things) { if (!thing.isText) count++; size += thing.size; }
        int files = count;
        long total = size;
        before = 0;
        awake.acquire(6 * 60 * 60 * 1000L);
        tell(() -> {
            // Those that came just before are counted on.
            if (problem != 0) forget();
            Inbox.files = files;
            Inbox.total = total;
            done = 0;
            isReceiving = true;
            if (total > 1_000_000) ReceiveService.start(app);
        });
    }

    @Override public OutputStream open(Receiver.Thing thing) throws IOException {
        if (thing.isText && thing.size <= LARGEST_TEXT) return text = new ByteArrayOutputStream();
        if (new StatFs(Environment.getExternalStorageDirectory().getPath()).getAvailableBytes() < thing.size + 20_000_000) throw new Full();
        String name = thing.isText ? "Text.txt" : thing.name;
        int dot = name.lastIndexOf('.');
        String type = dot < 0 ? null : MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substring(dot + 1).toLowerCase(Locale.ROOT));
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
        values.put(MediaStore.MediaColumns.MIME_TYPE, type == null ? "application/octet-stream" : type);
        // Other apps don't see it until it is whole.
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        ContentResolver all = app.getContentResolver();
        place = all.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values);
        OutputStream out = place == null ? null : all.openOutputStream(place);
        if (out == null) throw new IOException("No place for it");
        return new BufferedOutputStream(out, 1 << 18);
    }

    @Override public void progress(long bytes) {
        long all = before + bytes;
        tell(() -> done = all);
    }

    @Override public void took(Receiver.Thing thing) throws IOException {
        before += thing.size;
        if (text != null) {
            String words = new String(text.toByteArray(), StandardCharsets.UTF_8);
            text = null;
            Store.setHas(app, thing.id);
            tell(() -> {
                app.getSystemService(ClipboardManager.class).setPrimaryClip(ClipData.newPlainText(null, words));
                hasText = true;
            });
            return;
        }
        Uri file = show(thing.size);
        place = null;
        Store.setHas(app, thing.id);
        tell(() -> { saved++; last = file; });
    }

    /** Lets other apps see the file, now that it is whole. */
    private Uri show(long size) throws IOException {
        File named = null;
        try (Cursor row = app.getContentResolver().query(place, new String[] {MediaStore.MediaColumns.DATA}, null, null, null)) {
            if (row != null && row.moveToFirst()) named = new File(row.getString(0).replaceFirst("/\\.pending-\\d+-([^/]+)$", "/$1"));
        }
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.IS_PENDING, 0);
        try {
            app.getContentResolver().update(place, values, null, null);
            return place;
        } catch (IllegalStateException | SQLiteException e) {
            // Android gives the file its name, then fails if it still remembers an older one with
            // that name, which another app deleted. Looking at the file again puts that right.
            if (named == null || named.length() != size) throw new IOException(e);
            Uri[] found = {null};
            CountDownLatch isDone = new CountDownLatch(1);
            MediaScannerConnection.scanFile(app, new String[] {named.getPath()}, null, (path, uri) -> { found[0] = uri; isDone.countDown(); });
            try {
                isDone.await(5, TimeUnit.SECONDS);
            } catch (InterruptedException stopped) {
                // It is there in any case.
            }
            return found[0];
        }
    }

    @Override public void gone(Receiver.Thing thing) {
        before += thing.size;
        discard();
        if (!thing.isText) tell(() -> files--);
    }

    @Override public void end() {
        if (awake.isHeld()) awake.release();
        tell(() -> {
            isReceiving = false;
            if (!isOpen && (saved > 0 || hasText)) ReceiveService.result(app);
        });
    }

    /** What isn't whole. */
    private void discard() {
        text = null;
        if (place != null) app.getContentResolver().delete(place, null, null);
        place = null;
    }

    private static final class Full extends IOException {}
}
