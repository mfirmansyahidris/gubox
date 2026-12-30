package io.github.mfirmansyahidris.gubox;

import android.app.Activity;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.View;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Views in the system's own colours, light and dark. */
final class Look {
    private Look() {}

    static int px(Activity activity, float dp) { return Math.round(dp * activity.getResources().getDisplayMetrics().density); }

    static int color(Activity activity, int attribute) {
        TypedValue value = new TypedValue();
        activity.getTheme().resolveAttribute(attribute, value, true);
        return value.resourceId != 0 ? activity.getColor(value.resourceId) : value.data;
    }

    static TextView text(Activity activity, int size, boolean isTitle) {
        TextView view = new TextView(activity);
        view.setTextSize(size);
        if (isTitle) view.setTypeface(Typeface.create("sans-serif-medium", Typeface.NORMAL));
        view.setTextColor(color(activity, isTitle ? android.R.attr.textColorPrimary : android.R.attr.textColorSecondary));
        return view;
    }

    static LinearLayout column(Activity activity, int padding) {
        LinearLayout column = new LinearLayout(activity);
        column.setOrientation(LinearLayout.VERTICAL);
        int side = px(activity, padding);
        column.setPadding(side, side, side, side / 2);
        return column;
    }

    /** For the one that matters most. */
    static void stress(Button button) {
        Activity activity = (Activity) button.getContext();
        button.setBackgroundTintList(ColorStateList.valueOf(color(activity, android.R.attr.textColorPrimary)));
        button.setTextColor(color(activity, android.R.attr.colorBackground));
    }

    /** Something on the page that comes and goes. */
    static LinearLayout card(Activity activity) {
        LinearLayout card = new LinearLayout(activity);
        card.setOrientation(LinearLayout.VERTICAL);
        int side = px(activity, 16);
        card.setPadding(side, side, side, side);
        GradientDrawable back = new GradientDrawable();
        back.setCornerRadius(side);
        back.setColor(color(activity, android.R.attr.textColorPrimary) & 0xFFFFFF | 0x12000000);
        card.setBackground(back);
        return card;
    }

    static void add(LinearLayout column, View view, int below) {
        LinearLayout.LayoutParams size = new LinearLayout.LayoutParams(-1, -2);
        size.bottomMargin = px((Activity) column.getContext(), below);
        column.addView(view, size);
    }
}
