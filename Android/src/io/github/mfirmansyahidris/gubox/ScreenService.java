package io.github.mfirmansyahidris.gubox;

import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ServiceInfo;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.projection.MediaProjection;
import android.media.projection.MediaProjectionManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.util.DisplayMetrics;
import android.view.Display;
import android.view.Surface;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.security.GeneralSecurityException;

/** Shows this phone's screen on the Mac, from the user's yes to Android's question until Stop. */
public final class ScreenService extends Service {
    private static final String STOP = "stop", CHANNEL = "screen", ANSWER = "answer";
    private static final int RUNNING = 3, RESULT = 4;

    // All on the main thread.
    static boolean isRunning;
    /** The Mac shows it. */
    static boolean isShown;
    static Runnable onChange;

    private final Handler main = new Handler(Looper.getMainLooper());
    private ScreenFeed feed;
    private Sender sender;
    private Recorder recorder;
    private PowerManager.WakeLock awake;
    private final BroadcastReceiver screenOff = new BroadcastReceiver() {
        @Override public void onReceive(Context context, Intent intent) { feed.end(); }
    };

    static void start(Context context, Intent answer) {
        context.startForegroundService(new Intent(context, ScreenService.class).putExtra(ANSWER, answer));
    }

    static void stop(Context context) { context.startService(new Intent(context, ScreenService.class).setAction(STOP)); }

    @Override public IBinder onBind(Intent intent) { return null; }

    @Override public int onStartCommand(Intent intent, int flags, int id) {
        Intent answer = intent == null ? null : intent.getParcelableExtra(ANSWER);
        if (answer != null && feed == null) {
            begin(answer);
        } else if (feed != null) {
            if (intent != null && STOP.equals(intent.getAction())) {
                // Ends once the Mac knows, or at once if there is no Mac yet.
                feed.end();
                if (!isShown) sender.stop();
            }
        } else {
            stopSelf();
        }
        return START_NOT_STICKY;
    }

    @SuppressWarnings("deprecation") // Only this keeps the screen on without a window.
    private void begin(Intent answer) {
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(CHANNEL, getString(R.string.sharing), NotificationManager.IMPORTANCE_LOW));
        startForeground(RUNNING, notification(R.string.connecting, null), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
        Pair pair = Store.pair(this);
        MediaProjection projection = getSystemService(MediaProjectionManager.class).getMediaProjection(Activity.RESULT_OK, answer);
        if (pair == null || projection == null) { stopSelf(); return; }
        recorder = new Recorder(projection);
        feed = recorder.feed = new ScreenFeed(Store.phoneName(this), recorder);
        try {
            sender = new Sender(pair, Store.phoneName(this));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
        isRunning = true;
        // Its own timeout would end the sharing. The user can still turn it off, which ends it.
        awake = getSystemService(PowerManager.class).newWakeLock(PowerManager.SCREEN_DIM_WAKE_LOCK, "guBOX:screen");
        awake.acquire();
        registerReceiver(screenOff, new IntentFilter(Intent.ACTION_SCREEN_OFF));
        Sender sender = this.sender;
        ScreenFeed feed = this.feed;
        new Thread(() -> {
            int problem = 0;
            try {
                sender.send(feed, 0, (bytes, files) -> {});
            } catch (Sender.Closed | java.io.InterruptedIOException e) {
                // The window on the Mac was closed, or Stop.
            } catch (Sender.NotFound e) {
                problem = R.string.not_found;
            } catch (Sender.Off e) {
                problem = R.string.off;
            } catch (IOException | GeneralSecurityException | RuntimeException e) {
                problem = R.string.sharing_broken;
            }
            int result = problem;
            main.post(() -> ended(result));
        }, "share").start();
        if (onChange != null) onChange.run();
    }

    private void shown() {
        if (!isRunning) return;
        isShown = true;
        Store.setMacName(this, sender.macName);
        startForeground(RUNNING, notification(R.string.sharing, getString(R.string.shown_on, sender.macName)), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION);
        if (onChange != null) onChange.run();
    }

    private void ended(int problem) {
        if (problem != 0) {
            getSystemService(NotificationManager.class).notify(RESULT, notification(problem, getString(problem == R.string.not_found ? R.string.not_found_why : problem == R.string.off ? R.string.off_why : R.string.broken_why)));
        }
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
    }

    @Override public void onDestroy() {
        if (feed == null) return;
        feed.end();
        sender.stop();
        recorder.stop();
        awake.release();
        unregisterReceiver(screenOff);
        isRunning = isShown = false;
        if (onChange != null) onChange.run();
    }

    private Notification notification(int title, String detail) {
        boolean isResult = title == R.string.not_found || title == R.string.off || title == R.string.sharing_broken;
        Notification.Builder all = new Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.send)
            .setContentTitle(getString(title))
            .setContentText(detail)
            .setOnlyAlertOnce(true)
            .setOngoing(!isResult)
            .setAutoCancel(isResult)
            .setContentIntent(PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class), PendingIntent.FLAG_IMMUTABLE));
        if (!isResult) {
            PendingIntent stop = PendingIntent.getService(this, 0, new Intent(this, ScreenService.class).setAction(STOP), PendingIntent.FLAG_IMMUTABLE);
            all.addAction(new Notification.Action.Builder(null, getString(R.string.stop), stop).build());
        }
        return all.build();
    }

    /** Turns the screen into video, on a thread of its own. */
    private final class Recorder implements ScreenFeed.Encoder, DisplayManager.DisplayListener {
        private final MediaProjection projection;
        private final HandlerThread thread = new HandlerThread("screen");
        private final Handler handler;
        ScreenFeed feed;
        private MediaCodec codec;
        private Surface surface;
        private VirtualDisplay display;
        private int width, height;
        /** Android tells the size of what is shared, which may be a single app. */
        private boolean isToldSize, isStopped;

        Recorder(MediaProjection projection) {
            this.projection = projection;
            thread.start();
            handler = new Handler(thread.getLooper());
            projection.registerCallback(new MediaProjection.Callback() {
                @Override public void onStop() { feed.end(); }
                @Override public void onCapturedContentResize(int width, int height) {
                    isToldSize = true;
                    resize(width, height);
                }
            }, handler);
        }

        @Override public void begin() {
            main.post(ScreenService.this::shown);
            handler.post(() -> {
                if (isStopped) return;
                getSystemService(DisplayManager.class).registerDisplayListener(this, handler);
                onDisplayChanged(Display.DEFAULT_DISPLAY);
            });
        }

        @Override public void setRate(int bits) { tell(MediaCodec.PARAMETER_KEY_VIDEO_BITRATE, bits); }

        @Override public void askForKey() {
            tell(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0);
            handler.post(redraw);
        }

        /** Android gives a new picture only when something moves, or for a new surface. */
        private final Runnable redraw = () -> {
            if (codec == null || display == null) return;
            display.setSurface(null);
            display.setSurface(surface);
        };

        private void tell(String what, int value) {
            handler.post(() -> {
                if (codec == null) return;
                Bundle all = new Bundle();
                all.putInt(what, value);
                codec.setParameters(all);
            });
        }

        @Override public void onDisplayAdded(int id) {}

        @Override public void onDisplayRemoved(int id) {}

        /** Also when the phone is turned. */
        @Override public void onDisplayChanged(int id) {
            if (id != Display.DEFAULT_DISPLAY || isToldSize) return;
            DisplayMetrics size = new DisplayMetrics();
            getSystemService(DisplayManager.class).getDisplay(Display.DEFAULT_DISPLAY).getRealMetrics(size);
            resize(size.widthPixels, size.heightPixels);
        }

        private void resize(int width, int height) {
            if (isStopped || width <= 0 || height <= 0 || width == this.width && height == this.height) return;
            this.width = width;
            this.height = height;
            MediaCodec old = codec;
            Surface oldSurface = surface;
            codec = null;
            // Not every encoder takes the largest.
            for (int longest : new int[] {1920, 1280, 960}) {
                try {
                    encode(longest);
                    break;
                } catch (IOException | RuntimeException e) {
                    if (codec != null) codec.release();
                    codec = null;
                }
            }
            if (old != null) { old.release(); oldSurface.release(); }
            if (codec == null) feed.end();
        }

        private void encode(int longest) throws IOException {
            codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
            MediaCodecInfo.VideoCapabilities can = codec.getCodecInfo().getCapabilitiesForType(MediaFormat.MIMETYPE_VIDEO_AVC).getVideoCapabilities();
            double scale = Math.min(1, longest / (double) Math.max(width, height));
            int across = fit(width * scale, can.getWidthAlignment()), down = fit(height * scale, can.getHeightAlignment());
            MediaFormat format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, across, down);
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);
            format.setInteger(MediaFormat.KEY_BIT_RATE, feed.rate());
            format.setInteger(MediaFormat.KEY_FRAME_RATE, 30);
            format.setFloat(MediaFormat.KEY_MAX_FPS_TO_ENCODER, 30);
            // Nothing gets lost on the way, so this is only for a decoder in trouble.
            format.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 20);
            format.setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0);
            format.setInteger(MediaFormat.KEY_PRIORITY, 0);
            // The last picture again, sharper, once nothing moves.
            format.setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 200_000);
            MediaCodec codec = this.codec;
            codec.setCallback(new MediaCodec.Callback() {
                @Override public void onInputBufferAvailable(MediaCodec from, int index) {}

                @Override public void onOutputBufferAvailable(MediaCodec from, int index, MediaCodec.BufferInfo info) {
                    // Left over from before the phone was turned.
                    if (from != ScreenService.Recorder.this.codec) return;
                    ByteBuffer bytes = from.getOutputBuffer(index);
                    if (bytes != null && info.size > 0) {
                        bytes.position(info.offset).limit(info.offset + info.size);
                        boolean isSetup = (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0, isKey = (info.flags & MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0;
                        feed.put(isSetup ? ScreenFeed.SETUP : isKey ? ScreenFeed.KEY : ScreenFeed.PICTURE, bytes);
                    }
                    from.releaseOutputBuffer(index, false);
                }

                @Override public void onError(MediaCodec from, MediaCodec.CodecException e) {
                    if (from == ScreenService.Recorder.this.codec) feed.end();
                }

                @Override public void onOutputFormatChanged(MediaCodec from, MediaFormat format) {}
            }, handler);
            codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
            surface = codec.createInputSurface();
            codec.start();
            int density = getResources().getDisplayMetrics().densityDpi;
            if (display == null) {
                display = projection.createVirtualDisplay("guBOX", across, down, density, DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, surface, null, handler);
            } else {
                display.resize(across, down, density);
                display.setSurface(surface);
                // The first picture may still be from the middle of the turn.
                handler.removeCallbacks(redraw);
                handler.postDelayed(redraw, 400);
                handler.postDelayed(redraw, 1200);
            }
        }

        private int fit(double size, int step) { return Math.max(step, (int) Math.round(size / step) * step); }

        void stop() {
            handler.post(() -> {
                isStopped = true;
                getSystemService(DisplayManager.class).unregisterDisplayListener(this);
                if (display != null) display.release();
                if (codec != null) { codec.release(); surface.release(); }
                codec = null;
                projection.stop();
                thread.quitSafely();
            });
        }
    }
}
