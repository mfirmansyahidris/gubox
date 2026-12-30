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

    /** Things from the Mac that are here. It may not know yet, so they aren't taken twice. */
    static boolean has(Context context, long id) { return values(context).getString("has", "").contains(Long.toHexString(id) + ","); }

    static void setHas(Context context, long id) {
        String all = Long.toHexString(id) + "," + values(context).getString("has", "");
        // The last ones are enough. At once, as the app may be closed any time.
        values(context).edit().putString("has", all.substring(0, Math.min(all.length(), 4000))).commit();
    }

    /** What the Mac calls this phone. */
    static String phoneName(Context context) {
        String name = Settings.Global.getString(context.getContentResolver(), Settings.Global.DEVICE_NAME);
        return name == null || name.isEmpty() ? Build.MODEL : name;
    }
}
