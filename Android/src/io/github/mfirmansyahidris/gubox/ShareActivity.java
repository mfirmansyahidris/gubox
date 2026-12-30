package io.github.mfirmansyahidris.gubox;

import android.app.Activity;
import android.content.ContentResolver;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import android.widget.Toast;
import java.util.ArrayList;
import java.util.List;

/** Behind "guBOX" in the share menu and beside Copy for selected text: hands the files or the text to the service and shows how far it is. */
public final class ShareActivity extends Activity {
    private TextView title, name, detail;
    private ProgressBar bar;
    private Button left, right;
    private boolean isShown;
    private final Runnable change = this::show;

    @Override protected void onCreate(Bundle saved) {
        super.onCreate(saved);
        if (saved == null) {
            if (Store.pair(this) == null) {
                Toast.makeText(this, R.string.pair_first, Toast.LENGTH_LONG).show();
                startActivity(new Intent(this, MainActivity.class));
                finish();
                return;
            }
            List<Uri> files = files(getIntent());
            String text = files.isEmpty() ? text(getIntent()) : "";
            if (files.isEmpty() && text.isEmpty()) {
                Toast.makeText(this, R.string.nothing, Toast.LENGTH_LONG).show();
                finish();
                return;
            }
            SendService.state = null;
            try {
                if (files.isEmpty()) SendService.send(this, text); else SendService.send(this, files);
            } catch (SecurityException e) {
                // The other app didn't let guBOX read it.
                Toast.makeText(this, R.string.unreadable, Toast.LENGTH_LONG).show();
                finish();
                return;
            }
        }
        title = Look.text(this, 18, true);
        name = Look.text(this, 14, false);
        detail = Look.text(this, 14, false);
        bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        bar.setMax(1000);
        left = new Button(this, null, android.R.attr.borderlessButtonStyle);
        right = new Button(this, null, android.R.attr.borderlessButtonStyle);
        LinearLayout buttons = new LinearLayout(this);
        buttons.setGravity(Gravity.END);
        buttons.addView(left);
        buttons.addView(right);
        LinearLayout all = Look.column(this, 24);
        for (View view : new View[] {title, name, bar, detail, buttons}) Look.add(all, view, 8);
        setContentView(all);
        // A tap beside it only hides it, so that is what it says.
        setFinishOnTouchOutside(true);
    }

    private static String text(Intent intent) {
        CharSequence text = intent.getCharSequenceExtra(Intent.ACTION_PROCESS_TEXT.equals(intent.getAction()) ? Intent.EXTRA_PROCESS_TEXT : Intent.EXTRA_TEXT);
        return text == null ? "" : text.toString();
    }

    private static List<Uri> files(Intent intent) {
        List<Uri> all = new ArrayList<>(), files = new ArrayList<>();
        if (Intent.ACTION_SEND_MULTIPLE.equals(intent.getAction())) {
            List<Uri> many = intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM);
            if (many != null) all.addAll(many);
        } else {
            all.add(intent.getParcelableExtra(Intent.EXTRA_STREAM));
        }
        // Only what another app gives access to, never a path in this one.
        for (Uri uri : all) if (uri != null && ContentResolver.SCHEME_CONTENT.equals(uri.getScheme())) files.add(uri);
        return files;
    }

    @Override protected void onStart() {
        super.onStart();
        if (title == null) return;
        SendService.onChange = change;
        show();
    }

    @Override protected void onStop() {
        super.onStop();
        // The next share window may have started already.
        if (SendService.onChange == change) SendService.onChange = null;
    }

    private void show() {
        SendService.State now = SendService.state;
        if (now == null) {
            if (isShown) { finish(); return; }
            now = new SendService.State();
        } else {
            isShown = true;
        }
        boolean isSending = now.step == SendService.Step.SENDING;
        title.setText(now.title());
        name.setText(now.name);
        detail.setText(now.detail(this));
        bar.setVisibility(isSending ? View.VISIBLE : View.GONE);
        bar.setIndeterminate(now.done == 0 || now.total <= 0);
        if (now.total > 0) bar.setProgress((int) (Math.min(now.done, now.total) * 1000 / now.total));
        left.setVisibility(isSending || now.canRetry() ? View.VISIBLE : View.GONE);
        left.setText(R.string.cancel);
        left.setOnClickListener(v -> { SendService.cancel(this); finish(); });
        right.setText(isSending ? R.string.hide : now.canRetry() ? R.string.try_again : R.string.done);
        boolean canRetry = now.canRetry();
        right.setOnClickListener(v -> { if (canRetry) SendService.retry(this); else finish(); });
        if (now.step == SendService.Step.SENT) new Handler(Looper.getMainLooper()).postDelayed(this::finish, 1500);
    }
}
