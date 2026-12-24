package com.trianguloy.urlchecker.utilities.wrappers;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;
import android.graphics.drawable.Drawable;
import android.net.Uri;
import android.os.Build;
import android.util.Pair;

import com.trianguloy.urlchecker.modules.companions.Size;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

/** Represents a way to open something (A wrapper of {@link ResolveInfo}) */
public class IntentApp {

    /**
     * Returns a list of packages that can open an intent, removing this app from the list
     *
     * @param baseIntent intent that the packages will be able to open
     * @param cntx       base context (and the app that will be filtered)
     * @return the list of other packages
     */
    public static List<IntentApp> getOtherPackages(Intent baseIntent, Context cntx) {
        var pm = cntx.getPackageManager();
        var flags = Build.VERSION.SDK_INT >= Build.VERSION_CODES.M ? PackageManager.MATCH_ALL : 0;
        var ownPackage = cntx.getPackageName();

        var dedup = new LinkedHashMap<ComponentName, IntentApp>();

        // 1. Query handlers for the exact target intent
        addMatches(dedup, pm.queryIntentActivities(baseIntent, flags), ownPackage);

        // 2. For http/https links, also merge generic browsable & browser-category handlers so
        // installed browsers stay discoverable on Android 11+ even when URLCheck holds the browser role
        var data = baseIntent.getData();
        var scheme = data != null && data.getScheme() != null ? data.getScheme().toLowerCase(Locale.ROOT) : "";
        if (Intent.ACTION_VIEW.equals(baseIntent.getAction()) && ("http".equals(scheme) || "https".equals(scheme))) {
            var browsableProbe = new Intent(Intent.ACTION_VIEW, Uri.parse(scheme + "://example.com"))
                    .addCategory(Intent.CATEGORY_BROWSABLE);
            addMatches(dedup, pm.queryIntentActivities(browsableProbe, flags), ownPackage);

            var browserRoleProbe = new Intent(Intent.ACTION_MAIN)
                    .addCategory(Intent.CATEGORY_APP_BROWSER);
            addMatches(dedup, pm.queryIntentActivities(browserRoleProbe, flags), ownPackage);
        }

        return new ArrayList<>(dedup.values());
    }

    private static void addMatches(Map<ComponentName, IntentApp> out, List<ResolveInfo> resolveInfos, String ownPackage) {
        if (resolveInfos == null) return;
        for (var resolveInfo : resolveInfos) {
            if (resolveInfo == null || resolveInfo.activityInfo == null) continue;
            if (ownPackage.equals(resolveInfo.activityInfo.packageName)) continue;
            if (!resolveInfo.activityInfo.exported) continue;
            var component = new ComponentName(resolveInfo.activityInfo.packageName, resolveInfo.activityInfo.name);
            if (!out.containsKey(component)) {
                out.put(component, new IntentApp(resolveInfo));
            }
        }
    }

    /* ------------------- wrapper ------------------- */

    private final ResolveInfo resolveInfo;
    private static final Map<ComponentName, CharSequence> labelsCache = new HashMap<>();
    private static final Map<Pair<ComponentName, Integer>, Drawable> iconsCache = new HashMap<>();

    private IntentApp(ResolveInfo resolveInfo) {
        this.resolveInfo = resolveInfo;
    }

    /** Returns the package only */
    public String getPackage() {
        return resolveInfo.activityInfo.packageName;
    }

    /** Returns the component (package + class) */
    public ComponentName getComponent() {
        return new ComponentName(resolveInfo.activityInfo.packageName, resolveInfo.activityInfo.name);
    }

    /** Returns the label, cached */
    public CharSequence getLabel(Context activity) {
        var component = getComponent();
        if (!labelsCache.containsKey(component)) labelsCache.put(component, resolveInfo.loadLabel(activity.getPackageManager()));
        return labelsCache.get(component);
    }

    /** Returns the drawable, cached */
    public Drawable getIcon(Context activity, Size size) {
        // in dp, so it looks the same on any screen density. NORMAL matches the visible
        // size of the icons next to it: 24dp icons, but their glyph is about 20dp
        var dp = switch (size) {
            case NONE -> 0;
            case SMALL -> 10;
            case NORMAL -> 20;
            case BIG -> 30;
        };
        if (dp == 0) return null;

        var cacheKey = Pair.create(getComponent(), dp);
        if (!iconsCache.containsKey(cacheKey)) {
            var dim = Math.round(dp * activity.getResources().getDisplayMetrics().density);
            var icon = resolveInfo.loadIcon(activity.getPackageManager());
            icon.setBounds(0, 0, dim, dim);
            iconsCache.put(cacheKey, icon);
        }
        return iconsCache.get(cacheKey);
    }

    @Override
    public String toString() {
        return "IntentApp{" + resolveInfo + '}';
    }
}
