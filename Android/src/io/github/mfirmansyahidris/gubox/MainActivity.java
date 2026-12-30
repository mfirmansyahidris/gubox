package io.github.mfirmansyahidris.gubox;

import android.Manifest;
import android.app.Activity;
import android.app.DownloadManager;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Outline;
import android.media.projection.MediaProjectionManager;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.TextureView;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;

/** Pairs with the Mac, then says whether it can be reached and what came from it. */
public final class MainActivity extends Activity {
    private Scanner scanner;
    private boolean hasAsked;

    @Override protected void onStart() {
        super.onStart();
        ScreenService.onChange = this::show;
        Inbox.onChange = this::refresh;
        show();
    }

    @Override protected void onStop() {
        super.onStop();
        ScreenService.onChange = null;
        Inbox.onChange = null;
        Inbox.close();
        stop();
    }

    private void stop() {
        if (scanner != null) scanner.stop();
        scanner = null;
        status = null;
        card = null;
    }

    private void show() {
        stop();
        if (ScreenService.isRunning) { showSharing(); return; }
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
            startActivity(new Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.fromParts("package", getPackageName(), null)));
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

    private TextView status, detail, how;
    private Button again, share;

    private void showMac() {
        LinearLayout page = page();
        status = Look.text(this, 18, true);
        detail = Look.text(this, 14, false);
        detail.setText(R.string.not_found_why);
        again = button(R.string.try_again, () -> { Inbox.open(this); refresh(); });
        how = Look.text(this, 14, false);
        how.setText(R.string.how);
        share = button(R.string.share_screen, this::askScreen);
        Look.stress(share);
        Look.add(page, status, 8);
        Look.add(page, detail, 8);
        Look.add(page, again, 8);
        addCard(page);
        Look.add(page, how, 24);
        Look.add(page, share, 4);
        Look.add(page, button(R.string.unpair, () -> { Inbox.drop(); Inbox.forget(); Store.setPair(this, null); show(); }), 0);
        Inbox.open(this);
        refresh();
    }

    /** Also while something comes from the Mac. */
    private void refresh() {
        refreshCard();
        if (status == null) return;
        boolean isLost = Inbox.step == Inbox.Step.NOT_FOUND, isThere = Inbox.step == Inbox.Step.CONNECTED;
        status.setText(isLost ? getString(R.string.not_found) : isThere ? getString(R.string.connected, Store.macName(this)) : getString(R.string.connecting));
        show(detail, isLost);
        show(again, isLost);
        show(share, isThere);
        show(how, card.getVisibility() == View.GONE);
    }

    private static void show(View view, boolean isShown) { view.setVisibility(isShown ? View.VISIBLE : View.GONE); }

    // MARK: From the Mac

    private LinearLayout card, filesRow, textRow;
    private TextView cardTitle, cardDetail;
    private ProgressBar cardProgress;

    private void addCard(LinearLayout page) {
        card = Look.card(this);
        filesRow = new LinearLayout(this);
        filesRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout words = new LinearLayout(this);
        words.setOrientation(LinearLayout.VERTICAL);
        cardTitle = Look.text(this, 14, true);
        cardDetail = Look.text(this, 13, false);
        words.addView(cardTitle);
        words.addView(cardDetail);
        filesRow.addView(words, new LinearLayout.LayoutParams(0, -2, 1));
        Button open = new Button(this, null, android.R.attr.borderlessButtonStyle);
        open.setText(R.string.open);
        open.setOnClickListener(v -> openFiles());
        filesRow.addView(open, new LinearLayout.LayoutParams(-2, -2));
        filesRow.setTag(open);
        card.addView(filesRow);
        cardProgress = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        cardProgress.setMax(1000);
        card.addView(cardProgress, new LinearLayout.LayoutParams(-1, -2));
        textRow = new LinearLayout(this);
        textRow.setOrientation(LinearLayout.VERTICAL);
        TextView title = Look.text(this, 14, true), where = Look.text(this, 13, false);
        title.setText(R.string.received_text);
        where.setText(R.string.sent_text);
        textRow.addView(title);
        textRow.addView(where);
        card.addView(textRow);
        Look.add(page, card, 16);
    }

    private void refreshCard() {
        if (card == null) return;
        boolean isBusy = Inbox.isReceiving, hasProblem = Inbox.problem != 0, hasFiles = isBusy || hasProblem || Inbox.saved > 0;
        show(card, hasFiles || Inbox.hasText);
        show(filesRow, hasFiles);
        show((View) filesRow.getTag(), !isBusy && Inbox.last != null);
        show(cardProgress, isBusy);
        show(textRow, Inbox.hasText);
        if (isBusy) {
            cardTitle.setText(ReceiveService.receiving(this));
            cardDetail.setText(ReceiveService.progress(this));
            cardProgress.setProgress(Inbox.total > 0 ? (int) (Inbox.done * 1000 / Inbox.total) : 0);
        } else if (hasProblem) {
            cardTitle.setText(Inbox.problem);
            cardDetail.setText(R.string.still_on_mac);
        } else if (hasFiles) {
            cardTitle.setText(ReceiveService.title(this));
            cardDetail.setText(R.string.sent_where);
        }
        textRow.setPadding(0, hasFiles ? Look.px(this, 12) : 0, 0, 0);
    }

    /** The file, or Downloads if there are several or no app opens it. */
    private void openFiles() {
        Intent downloads = new Intent(DownloadManager.ACTION_VIEW_DOWNLOADS);
        Intent file = new Intent(Intent.ACTION_VIEW).setDataAndType(Inbox.last, getContentResolver().getType(Inbox.last)).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        for (Intent intent : Inbox.saved == 1 ? new Intent[] {file, downloads} : new Intent[] {downloads}) {
            try {
                startActivity(intent);
                return;
            } catch (ActivityNotFoundException e) {
                // The next one.
            }
        }
    }

    // MARK: The screen

    private static final int SCREEN = 3;

    /** Android's own question, each time. */
    private void askScreen() { startActivityForResult(getSystemService(MediaProjectionManager.class).createScreenCaptureIntent(), SCREEN); }

    @Override protected void onActivityResult(int code, int result, Intent answer) {
        if (code == SCREEN && result == RESULT_OK && answer != null) ScreenService.start(this, answer);
    }

    private void showSharing() {
        LinearLayout page = page();
        TextView title = Look.text(this, 18, true), shown = Look.text(this, 14, false);
        title.setText(ScreenService.isShown ? R.string.sharing : R.string.connecting);
        Look.add(page, title, 8);
        if (ScreenService.isShown) {
            shown.setText(getString(R.string.shown_on, Store.macName(this)));
            Look.add(page, shown, 24);
        }
        addCard(page);
        Look.add(page, button(R.string.stop, () -> ScreenService.stop(this)), 0);
        Inbox.open(this);
        refresh();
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
