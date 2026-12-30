package io.github.mfirmansyahidris.gubox;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.ImageFormat;
import android.graphics.SurfaceTexture;
import android.hardware.camera2.CameraAccessException;
import android.hardware.camera2.CameraCaptureSession;
import android.hardware.camera2.CameraCharacteristics;
import android.hardware.camera2.CameraDevice;
import android.hardware.camera2.CameraManager;
import android.hardware.camera2.CaptureRequest;
import android.media.Image;
import android.media.ImageReader;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.view.Surface;
import android.view.TextureView;
import com.google.zxing.BinaryBitmap;
import com.google.zxing.PlanarYUVLuminanceSource;
import com.google.zxing.ReaderException;
import com.google.zxing.common.HybridBinarizer;
import com.google.zxing.qrcode.QRCodeReader;
import java.nio.ByteBuffer;
import java.util.Arrays;
import java.util.function.Consumer;

/** Shows the camera in a view until it sees the code of a Mac. */
final class Scanner implements TextureView.SurfaceTextureListener {
    static final int WIDTH = 640, HEIGHT = 480;

    private final Context context;
    private final Consumer<Pair> found;
    private final HandlerThread thread = new HandlerThread("camera");
    private final Handler handler;
    private CameraDevice camera;
    private ImageReader reader;
    private boolean isStopped;

    Scanner(TextureView view, Consumer<Pair> found) {
        context = view.getContext();
        this.found = found;
        thread.start();
        handler = new Handler(thread.getLooper());
        view.setSurfaceTextureListener(this);
        if (view.isAvailable()) handler.post(() -> open(view.getSurfaceTexture()));
    }

    void stop() {
        handler.post(() -> {
            isStopped = true;
            if (camera != null) camera.close();
            if (reader != null) reader.close();
            thread.quitSafely();
        });
    }

    // The activity asked for the camera before this.
    @SuppressLint("MissingPermission")
    private void open(SurfaceTexture texture) {
        if (isStopped) return;
        CameraManager cameras = context.getSystemService(CameraManager.class);
        try {
            String back = null;
            for (String id : cameras.getCameraIdList()) {
                Integer facing = cameras.getCameraCharacteristics(id).get(CameraCharacteristics.LENS_FACING);
                if (back == null || facing != null && facing == CameraCharacteristics.LENS_FACING_BACK) back = id;
                if (facing != null && facing == CameraCharacteristics.LENS_FACING_BACK) break;
            }
            if (back == null) return;
            texture.setDefaultBufferSize(WIDTH, HEIGHT);
            Surface preview = new Surface(texture);
            reader = ImageReader.newInstance(WIDTH, HEIGHT, ImageFormat.YUV_420_888, 2);
            reader.setOnImageAvailableListener(this::read, handler);
            cameras.openCamera(back, new CameraDevice.StateCallback() {
                @Override public void onOpened(CameraDevice device) {
                    camera = device;
                    if (isStopped) device.close(); else show(preview);
                }
                @Override public void onDisconnected(CameraDevice device) { device.close(); }
                @Override public void onError(CameraDevice device, int error) { device.close(); }
            }, handler);
        } catch (CameraAccessException | SecurityException | IllegalArgumentException e) {
            // The view stays empty.
        }
    }

    private void show(Surface preview) {
        try {
            camera.createCaptureSession(Arrays.asList(preview, reader.getSurface()), new CameraCaptureSession.StateCallback() {
                @Override public void onConfigured(CameraCaptureSession session) {
                    try {
                        CaptureRequest.Builder request = camera.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW);
                        request.addTarget(preview);
                        request.addTarget(reader.getSurface());
                        request.set(CaptureRequest.CONTROL_AF_MODE, CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_PICTURE);
                        session.setRepeatingRequest(request.build(), null, handler);
                    } catch (CameraAccessException | IllegalStateException e) {
                        // Closed meanwhile.
                    }
                }
                @Override public void onConfigureFailed(CameraCaptureSession session) {}
            }, handler);
        } catch (CameraAccessException | IllegalStateException e) {
            // Closed meanwhile.
        }
    }

    private void read(ImageReader reader) {
        if (isStopped) return;
        try (Image image = reader.acquireLatestImage()) {
            if (image == null) return;
            Image.Plane plane = image.getPlanes()[0];
            ByteBuffer buffer = plane.getBuffer();
            int row = plane.getRowStride();
            byte[] light = new byte[row * image.getHeight()];
            buffer.get(light, 0, Math.min(buffer.remaining(), light.length));
            PlanarYUVLuminanceSource source = new PlanarYUVLuminanceSource(light, row, image.getHeight(), 0, 0, image.getWidth(), image.getHeight(), false);
            Pair pair = Pair.read(new QRCodeReader().decode(new BinaryBitmap(new HybridBinarizer(source))).getText());
            if (pair == null) return;
            isStopped = true;
            new Handler(Looper.getMainLooper()).post(() -> found.accept(pair));
        } catch (ReaderException e) {
            // No code in this picture.
        }
    }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int width, int height) { handler.post(() -> open(texture)); }
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture texture, int width, int height) {}
    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture texture) { return true; }
    @Override public void onSurfaceTextureUpdated(SurfaceTexture texture) {}
}
