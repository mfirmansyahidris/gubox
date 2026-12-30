package io.github.mfirmansyahidris.gubox;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.provider.Settings;

/** The Mac this phone is paired with. Not in backups. */
final class Store {
    private Store() {}

    private static SharedPreferences values(Context context) { return context.getSharedPreferences("mac", Context.MODE_PRIVATE); }

    static Pair pair(Context context) { return Pair.read(values(context).getString("pair", null)); }

    static String macName(Context context) { return values(context).getString("name", ""); }

    static void setPair(Context context, Pair pair) { values(context).edit().clear().putString("pair", pair == null ? null : pair.link).apply(); }

    static void setMacName(Context context, String name) { values(context).edit().putString("name", name).apply(); }

    /** What the Mac calls this phone. */
    static String phoneName(Context context) {
        String name = Settings.Global.getString(context.getContentResolver(), Settings.Global.DEVICE_NAME);
        return name == null || name.isEmpty() ? Build.MODEL : name;
    }
}
