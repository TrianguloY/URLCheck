package com.trianguloy.urlchecker.activities;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.widget.Toast;

import com.trianguloy.urlchecker.R;
import com.trianguloy.urlchecker.modules.AutomationRules;
import com.trianguloy.urlchecker.utilities.AndroidSettings;
import com.trianguloy.urlchecker.utilities.methods.LocaleUtils;

import org.json.JSONException;
import org.json.JSONObject;

/** Handles importing one automation supplied by another application or a web link. */
public class AutomationImportActivity extends Activity {

    private static final String IMPORT_SCHEME = "urlcheck";
    private static final String IMPORT_HOST = "automation";
    private static final String IMPORT_PATH = "/import";
    private static final String RULE_PARAMETER = "rule";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        AndroidSettings.setTheme(this, false);
        LocaleUtils.setLocale(this);

        var rule = Intent.ACTION_VIEW.equals(getIntent().getAction())
                ? getRule(getIntent().getData())
                : null;
        if (rule == null) {
            Toast.makeText(this, R.string.auto_import_invalid, Toast.LENGTH_SHORT).show();
            finish();
            return;
        }

        var rules = new AutomationRules(this);
        var key = rule.keys().next();
        var replaces = rules.containsRule(rule);
        var message = getString(replaces
                ? R.string.auto_import_replace
                : R.string.auto_import_message, key);

        new AlertDialog.Builder(this)
                .setTitle(R.string.auto_import_title)
                .setMessage(message)
                .setPositiveButton(R.string.auto_import, (dialog, which) -> {
                    if (rules.importRule(rule)) {
                        Toast.makeText(this, R.string.auto_import_success, Toast.LENGTH_SHORT).show();
                    } else {
                        Toast.makeText(this, R.string.auto_import_error, Toast.LENGTH_SHORT).show();
                    }
                    finish();
                })
                .setNegativeButton(android.R.string.cancel, (dialog, which) -> finish())
                .setOnCancelListener(dialog -> finish())
                .show();
    }

    /** Parses and validates the URLCheck automation import URI. */
    private static JSONObject getRule(Uri data) {
        if (data == null
                || !IMPORT_SCHEME.equals(data.getScheme())
                || !IMPORT_HOST.equals(data.getHost())
                || !IMPORT_PATH.equals(data.getPath())) {
            return null;
        }

        var content = data.getQueryParameter(RULE_PARAMETER);
        if (content == null) return null;

        try {
            var rule = new JSONObject(content);
            if (rule.length() != 1) return null;
            var key = rule.keys().next();
            return key.isEmpty() || !(rule.opt(key) instanceof JSONObject) ? null : rule;
        } catch (JSONException ignored) {
            return null;
        }
    }
}
