package io.github.mfirmansyahidris.gubox;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.graphics.Outline;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.TextureView;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.IOException;
import java.security.GeneralSecurityException;
import java.util.Collections;

/** Pairs with the Mac, then says whether it can be reached. */
public final class MainActivity extends Activity {
    private Scanner scanner;
    private Sender greeting;
    private boolean hasAsked;

    @Override protected void onStart() {
        super.onStart();
        show();
    }

    @Override protected void onStop() {
        super.onStop();
        stop();
    }

    private void stop() {
        if (scanner != null) scanner.stop();
        scanner = null;
        if (greeting != null) greeting.stop();
        greeting = null;
    }

    private void show() {
        stop();
        if (Store.pair(this) != null) { showMac(); return; }
        if (checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) { showCamera(); return; }
        LinearLayout page = page();
        Look.add(page, centered(R.string.allow_camera_why), 16);
        Look.add(page, button(R.string.allow_camera, this::askCamera), 0);
        if (!hasAsked) askCamera();
    }

    private void askCamera() {
        // Android asks twice at most, then only its own settings can allow it.
        if (hasAsked && !shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)) {
            startActivity(new android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.fromParts("package", getPackageName(), null)));
            return;
        }
        hasAsked = true;
        requestPermissions(new String[] {Manifest.permission.CAMERA}, 1);
    }

    @Override public void onRequestPermissionsResult(int code, String[] permissions, int[] results) {
        if (code == 1) show();
    }

    // MARK: Pairing

    private void showCamera() {
        LinearLayout page = page();
        TextureView camera = new TextureView(this);
        FrameLayout frame = new FrameLayout(this);
        int side = Math.min(Look.px(this, 300), getResources().getDisplayMetrics().widthPixels - Look.px(this, 48));
        // The camera's picture is upright and taller than the frame.
        frame.addView(camera, new FrameLayout.LayoutParams(side, side * Scanner.WIDTH / Scanner.HEIGHT, Gravity.CENTER));
        frame.setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View view, Outline outline) { outline.setRoundRect(0, 0, view.getWidth(), view.getHeight(), Look.px(MainActivity.this, 16)); }
        });
        frame.setClipToOutline(true);
        LinearLayout.LayoutParams size = new LinearLayout.LayoutParams(side, side);
        size.gravity = Gravity.CENTER_HORIZONTAL;
        size.bottomMargin = Look.px(this, 24);
        page.addView(frame, size);
        TextView title = Look.text(this, 18, true);
        title.setText(R.string.scan);
        title.setGravity(Gravity.CENTER);
        Look.add(page, title, 8);
        Look.add(page, centered(R.string.scan_where), 0);
        scanner = new Scanner(camera, pair -> {
            Store.setPair(this, pair);
            show();
            // For the progress of files that are sent with the window closed.
            if (Build.VERSION.SDK_INT >= 33) requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, 2);
        });
    }

    // MARK: Paired

    private void showMac() {
        LinearLayout page = page();
        TextView status = Look.text(this, 18, true), detail = Look.text(this, 14, false);
        status.setText(R.string.connecting);
        Button again = button(R.string.try_again, this::show);
        again.setVisibility(View.GONE);
        detail.setVisibility(View.GONE);
        Look.add(page, status, 8);
        Look.add(page, detail, 8);
        Look.add(page, again, 8);
        TextView how = Look.text(this, 14, false);
        how.setText(R.string.how);
        Look.add(page, how, 24);
        Look.add(page, button(R.string.unpair, () -> { Store.setPair(this, null); show(); }), 0);
        Sender hello;
        try {
            hello = greeting = new Sender(Store.pair(this), Store.phoneName(this));
        } catch (GeneralSecurityException e) {
            throw new IllegalStateException(e);
        }
        new Thread(() -> {
            boolean isThere;
            try {
                hello.send(Collections.emptyList(), (bytes, files) -> {});
                isThere = true;
            } catch (IOException | GeneralSecurityException e) {
                isThere = false;
            }
            boolean found = isThere;
            runOnUiThread(() -> {
                if (greeting != hello) return;
                greeting = null;
                if (found) {
                    Store.setMacName(this, hello.macName);
                    status.setText(getString(R.string.connected, hello.macName));
                } else {
                    status.setText(R.string.not_found);
                    detail.setText(R.string.not_found_why);
                    detail.setVisibility(View.VISIBLE);
                    again.setVisibility(View.VISIBLE);
                }
            });
        }, "hello").start();
    }

    // MARK: Parts

    private LinearLayout page() {
        LinearLayout page = Look.column(this, 24);
        TextView title = Look.text(this, 28, true);
        title.setText(R.string.app);
        Look.add(page, title, 24);
        FrameLayout root = new FrameLayout(this);
        root.setFitsSystemWindows(true);
        root.addView(page, new FrameLayout.LayoutParams(-1, -2));
        setContentView(root);
        return page;
    }

    private TextView centered(int text) {
        TextView view = Look.text(this, 14, false);
        view.setText(text);
        view.setGravity(Gravity.CENTER);
        return view;
    }

    private Button button(int title, Runnable action) {
        Button button = new Button(this);
        button.setText(title);
        button.setOnClickListener(v -> action.run());
        return button;
    }
}
