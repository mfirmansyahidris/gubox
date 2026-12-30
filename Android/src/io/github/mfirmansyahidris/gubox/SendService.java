package io.github.mfirmansyahidris.gubox;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import android.provider.OpenableColumns;
import android.text.format.Formatter;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.GeneralSecurityException;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Sends shared files and text, also after the share window is closed. It stays in front of the system
 * while files wait, as Android then keeps this app's right to read them.
 */
public final class SendService extends Service {
    enum Step { SENDING, SENT, NOT_FOUND, FULL, OFF, BROKEN, UNREADABLE }

    /** What the share window and the notification show. */
    static final class State {
        Step step = Step.SENDING;
        String name = "";
        boolean isText;
        long done, total;

        boolean canRetry() { return step == Step.NOT_FOUND || step == Step.FULL || step == Step.OFF || step == Step.BROKEN; }

        int title() {
            switch (step) {
                case SENT: return R.string.sent;
                case NOT_FOUND: return R.string.not_found;
                case FULL: return R.string.full;
                case OFF: return R.string.off;
                case BROKEN: return R.string.broken;
                case UNREADABLE: return R.string.unreadable;
                default: return R.string.sending;
            }
        }

        String detail(Context context) {
            switch (step) {
                case SENT: return context.getString(isText ? R.string.sent_text : R.string.sent_where);
                case NOT_FOUND: return context.getString(R.string.not_found_why);
                case OFF: return context.getString(R.string.off_why);
                case BROKEN: return context.getString(R.string.broken_why);
                case SENDING:
                    if (done == 0 || total <= 0) return "";
                    return context.getString(R.string.progress, Formatter.formatShortFileSize(context, Math.min(done, total)), Formatter.formatShortFileSize(context, total));
                default: return "";
            }
        }
    }

    private static final class Item {
        Uri uri;
        String name = "File";
        long size;
        /** Only this, without a file. */
        byte[] text;
    }

    private static final String RETRY = "retry", CANCEL = "cancel", CHANNEL = "sending";
    private static final int RUNNING = 1, RESULT = 2;

    // All on the main thread.
    static State state;
    static Runnable onChange;

    private final Handler main = new Handler(Looper.getMainLooper());
    private final ArrayDeque<List<Item>> waiting = new ArrayDeque<>();
    private Sender sender;
    private boolean isBusy, isCancelled;
    private long notifiedAt;

    static void send(Context context, List<Uri> files) {
        Intent intent = new Intent(context, SendService.class).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        ClipData all = ClipData.newRawUri(null, files.get(0));
        for (Uri file : files.subList(1, files.size())) all.addItem(new ClipData.Item(file));
        intent.setClipData(all);
        context.startForegroundService(intent);
    }

    static void send(Context context, String text) {
        context.startForegroundService(new Intent(context, SendService.class).putExtra(Intent.EXTRA_TEXT, text));
    }

    static void retry(Context context) { context.startService(new Intent(context, SendService.class).setAction(RETRY)); }

    static void cancel(Context context) { context.startService(new Intent(context, SendService.class).setAction(CANCEL)); }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public void onCreate() {
        NotificationChannel channel = new NotificationChannel(CHANNEL, getString(R.string.sending), NotificationManager.IMPORTANCE_LOW);
        getSystemService(NotificationManager.class).createNotificationChannel(channel);
    }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        if (intent != null && CANCEL.equals(intent.getAction())) {
            waiting.clear();
            isCancelled = true;
            if (sender != null) sender.stop();
            if (!isBusy) finish(null);
            return START_NOT_STICKY;
        }
        ClipData files = intent == null ? null : intent.getClipData();
        if (files != null) {
            List<Item> items = new ArrayList<>();
            for (int i = 0; i < files.getItemCount(); i++) items.add(item(files.getItemAt(i).getUri()));
            waiting.add(items);
        }
        String text = intent == null ? null : intent.getStringExtra(Intent.EXTRA_TEXT);
        if (text != null) {
            Item item = new Item();
            // Not the text itself, as the notification may show on a locked phone.
            item.name = getString(R.string.text);
            item.text = text.getBytes(StandardCharsets.UTF_8);
            item.size = item.text.length;
            waiting.add(new ArrayList<>(Collections.singletonList(item)));
        }
        if (waiting.isEmpty()) {
            finish(null);
        } else if (!isBusy) {
            next();
        }
        return START_NOT_STICKY;
    }

    private Item item(Uri uri) {
        Item item = new Item();
        item.uri = uri;
        try (Cursor row = getContentResolver().query(uri, new String[] {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE}, null, null, null)) {
            if (row != null && row.moveToFirst()) {
                if (row.getString(0) != null) item.name = row.getString(0);
                item.size = row.getLong(1);
            }
        } catch (RuntimeException e) {
            // An app that doesn't tell. The file itself may still open.
        }
        return item;
    }

    private void next() {
        List<Item> items = waiting.peek();
        Pair pair = Store.pair(this);
        if (items == null || pair == null) { finish(null); return; }
        isBusy = true;
        isCancelled = false;
        State now = new State();
        now.name = items.size() == 1 ? items.get(0).name : getResources().getQuantityString(R.plurals.files, items.size(), items.size());
        now.isText = items.get(0).text != null;
        for (Item item : items) now.total += item.size;
        show(now);
        Context app = getApplicationContext();
        try {
            sender = new Sender(pair, Store.phoneName(this));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
        Sender sender = this.sender;
        List<Sender.Source> sources = new ArrayList<>();
        for (Item item : items) sources.add(new Sender.Source() {
            @Override public String name() { return item.name; }
            @Override public boolean isText() { return item.text != null; }
            @Override public InputStream open() throws IOException {
                if (item.text != null) return new ByteArrayInputStream(item.text);
                InputStream in;
                try {
                    in = getContentResolver().openInputStream(item.uri);
                } catch (IOException | RuntimeException e) {
                    throw new Unreadable();
                }
                if (in == null) throw new Unreadable();
                return in;
            }
        });
        new Thread(() -> {
            PowerManager.WakeLock awake = app.getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "guBOX:send");
            awake.acquire(6 * 60 * 60 * 1000L);
            int[] saved = {0};
            Step result = Step.SENT;
            try {
                sender.send(sources, (bytes, files) -> {
                    saved[0] = files;
                    main.post(() -> {
                        if (now != state || now.step != Step.SENDING) return;
                        now.done = bytes;
                        show(now);
                    });
                });
            } catch (Unreadable e) {
                result = Step.UNREADABLE;
            } catch (Sender.NotFound e) {
                result = Step.NOT_FOUND;
            } catch (Sender.Off e) {
                result = Step.OFF;
            } catch (Sender.Refused e) {
                result = e.isFull ? Step.FULL : Step.BROKEN;
            } catch (IOException | GeneralSecurityException | RuntimeException e) {
                result = Step.BROKEN;
            } finally {
                awake.release();
            }
            Step step = result;
            main.post(() -> {
                now.step = step;
                ended(now, saved[0]);
            });
        }, "send").start();
    }

    private void ended(State now, int saved) {
        isBusy = false;
        sender = null;
        if (isCancelled) {
            isCancelled = false;
            // Shared after the cancel.
            if (waiting.isEmpty()) finish(null); else next();
        } else if (now.canRetry()) {
            // Not again what the Mac has already.
            List<Item> items = waiting.peek();
            if (items != null && saved < items.size()) items.subList(0, saved).clear();
            show(now);
        } else {
            waiting.poll();
            if (waiting.isEmpty()) finish(now); else next();
        }
    }

    private void show(State now) {
        boolean isNews = now != state || now.step != Step.SENDING;
        state = now;
        // Android drops updates that come too often, also the last one.
        if (isNews || SystemClock.elapsedRealtime() - notifiedAt >= 1000) {
            notifiedAt = SystemClock.elapsedRealtime();
            startForeground(RUNNING, notification(now, true));
        }
        if (onChange != null) onChange.run();
    }

    private void finish(State last) {
        state = last;
        stopForeground(STOP_FOREGROUND_REMOVE);
        if (last != null) getSystemService(NotificationManager.class).notify(RESULT, notification(last, false));
        if (onChange != null) onChange.run();
        stopSelf();
    }

    private Notification notification(State now, boolean isRunning) {
        String detail = now.detail(this);
        Notification.Builder all = new Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.send)
            .setContentTitle(getString(now.title()))
            .setContentText(now.step == Step.NOT_FOUND || detail.isEmpty() ? now.name : now.name + " · " + detail)
            .setOnlyAlertOnce(true)
            .setOngoing(isRunning)
            .setAutoCancel(!isRunning)
            .setContentIntent(PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE));
        if (now.step == Step.SENDING) all.setProgress(1000, now.total > 0 ? (int) (Math.min(now.done, now.total) * 1000 / now.total) : 0, now.done == 0 || now.total <= 0);
        if (now.canRetry()) all.addAction(action(R.string.try_again, RETRY));
        if (isRunning) all.addAction(action(R.string.cancel, CANCEL));
        return all.build();
    }

    private Notification.Action action(int title, String what) {
        PendingIntent intent = PendingIntent.getService(this, 0, new Intent(this, SendService.class).setAction(what), PendingIntent.FLAG_IMMUTABLE);
        return new Notification.Action.Builder(null, getString(title), intent).build();
    }

    private static final class Unreadable extends IOException {}
}
