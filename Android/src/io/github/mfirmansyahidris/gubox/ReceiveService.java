package io.github.mfirmansyahidris.gubox;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.os.IBinder;
import android.os.SystemClock;
import android.text.format.Formatter;

/** Lets Inbox finish what it has begun when the app is closed. Runs only meanwhile. */
public final class ReceiveService extends Service {
    private static final String CHANNEL = "receiving";
    private static final int RUNNING = 5, RESULT = 6;
    private static ReceiveService running;
    private long notifiedAt;

    static void start(Context context) {
        try {
            context.startForegroundService(new Intent(context, ReceiveService.class));
        } catch (IllegalStateException e) {
            // The app was closed this moment. It goes on for as long as Android lets it.
        }
    }

    /** From Inbox, on the main thread. */
    static void update() {
        if (running == null) return;
        if (!Inbox.isReceiving) {
            running.end();
        } else if (SystemClock.elapsedRealtime() - running.notifiedAt >= 1000) {
            running.show();
        }
    }

    /** Only when the app is closed, as its page says so itself. */
    static void result(Context context) {
        channel(context);
        String title = Inbox.problem != 0 ? context.getString(Inbox.problem) : title(context);
        String detail = context.getString(Inbox.problem == R.string.receiving_broken ? R.string.broken_why : Inbox.problem != 0 ? R.string.still_on_mac : Inbox.saved > 0 ? R.string.sent_where : R.string.sent_text);
        context.getSystemService(NotificationManager.class).notify(RESULT, notification(context, title, detail).setAutoCancel(true).build());
    }

    /** What came. */
    static String title(Context context) {
        return Inbox.saved > 0 ? context.getResources().getQuantityString(R.plurals.received, Inbox.saved, Inbox.saved) : context.getString(R.string.received_text);
    }

    static String receiving(Context context) {
        return Inbox.files > 0 ? context.getResources().getQuantityString(R.plurals.receiving, Inbox.files, Inbox.files) : context.getString(R.string.receiving_text);
    }

    static String progress(Context context) {
        return context.getString(R.string.progress, Formatter.formatShortFileSize(context, Math.min(Inbox.done, Inbox.total)), Formatter.formatShortFileSize(context, Inbox.total));
    }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        channel(this);
        running = this;
        show();
        if (!Inbox.isReceiving) end();
        return START_NOT_STICKY;
    }

    @Override public void onDestroy() { if (running == this) running = null; }

    private void end() {
        running = null;
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    private void show() {
        notifiedAt = SystemClock.elapsedRealtime();
        int part = Inbox.total > 0 ? (int) (Math.min(Inbox.done, Inbox.total) * 1000 / Inbox.total) : 0;
        startForeground(RUNNING, notification(this, receiving(this), progress(this)).setOngoing(true).setProgress(1000, part, false).build());
    }

    private static void channel(Context context) {
        context.getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL, context.getString(R.string.receiving_channel), NotificationManager.IMPORTANCE_LOW));
    }

    private static Notification.Builder notification(Context context, String title, String detail) {
        return new Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.send)
            .setContentTitle(title)
            .setContentText(detail)
            .setOnlyAlertOnce(true)
            .setContentIntent(PendingIntent.getActivity(context, 0, new Intent(context, MainActivity.class), PendingIntent.FLAG_IMMUTABLE));
    }
}
