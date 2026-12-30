package com.colombe.appel;

import android.animation.ObjectAnimator;
import android.animation.PropertyValuesHolder;
import android.animation.ValueAnimator;
import android.app.Activity;
import android.app.KeyguardManager;
import android.app.NotificationManager;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.content.res.ColorStateList;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Quelqu'un appelle : son nom, « Refuser » et « Répondre », même téléphone verrouillé. */
public class CallActivity extends Activity {
    static CallActivity shown;

    private final Handler clock = new Handler(Looper.getMainLooper());
    private Bundle ring;

    boolean shows(String id) {
        return ring != null && TextUtils.equals(id, ring.getString("id"));
    }

    @Override
    @SuppressWarnings("deprecation")
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        if (Build.VERSION.SDK_INT >= 27) {
            setShowWhenLocked(true);
            setTurnScreenOn(true);
        } else {
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED | WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON);
        }
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        getWindow().setStatusBarColor(Color.TRANSPARENT);
        getWindow().setNavigationBarColor(Color.TRANSPARENT);
        shown = this;
        show(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        show(intent);
    }

    private void show(Intent intent) {
        ring = intent.getExtras();
        clock.removeCallbacksAndMessages(null);
        long left = ring == null ? 0 : ring.getLong("until") - System.currentTimeMillis();
        if (left <= 0) {
            finishAndRemoveTask();
            return;
        }
        clock.postDelayed(this::finishAndRemoveTask, left);
        setContentView(page());
        if (intent.getBooleanExtra("now", false)) answer();
    }

    /** Le téléphone se déverrouille d'abord : personne d'autre n'entre dans COLOMBE. */
    private void answer() {
        getSystemService(NotificationManager.class).cancel(ring.getInt("number"));
        KeyguardManager lock = getSystemService(KeyguardManager.class);
        if (Build.VERSION.SDK_INT < 26 || !lock.isKeyguardLocked()) {
            open();
            return;
        }
        lock.requestDismissKeyguard(this, new KeyguardManager.KeyguardDismissCallback() {
            @Override
            public void onDismissSucceeded() {
                open();
            }
        });
    }

    @SuppressWarnings("deprecation")
    private void open() {
        Ring.answered = ring.getString("id");
        if (Build.VERSION.SDK_INT < 26) getWindow().addFlags(WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD);
        Intent home = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (home != null) startActivity(home);
        finishAndRemoveTask();
    }

    @Override
    protected void onDestroy() {
        clock.removeCallbacksAndMessages(null);
        if (shown == this) shown = null;
        super.onDestroy();
    }

    // L'écran ---------------------------------------------------------------------

    private int dp(int value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    private TextView words(String text, int size, int color, boolean strong) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setTextSize(size);
        view.setTextColor(color);
        view.setGravity(Gravity.CENTER);
        view.setMaxLines(2);
        view.setEllipsize(TextUtils.TruncateAt.END);
        if (strong) view.setTypeface(Typeface.create("sans-serif-medium", Typeface.BOLD));
        return view;
    }

    private static GradientDrawable shape(int form, int... colors) {
        GradientDrawable shape = new GradientDrawable(GradientDrawable.Orientation.TL_BR, colors);
        shape.setShape(form);
        return shape;
    }

    private View button(int icon, float turn, int color, String label, View.OnClickListener action) {
        ImageView round = new ImageView(this);
        round.setImageResource(icon);
        round.setRotation(turn);
        round.setPadding(dp(21), dp(21), dp(21), dp(21));
        round.setBackground(new RippleDrawable(ColorStateList.valueOf(0x55FFFFFF), shape(GradientDrawable.OVAL, color, color), null));
        round.setContentDescription(label);
        round.setOnClickListener(action);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setGravity(Gravity.CENTER_HORIZONTAL);
        column.addView(round, new LinearLayout.LayoutParams(dp(76), dp(76)));
        TextView name = words(label, 15, 0xFFE8ECF8, false);
        name.setPadding(0, dp(10), 0, 0);
        name.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        column.addView(name);
        return column;
    }

    private View page() {
        String person = ring.getString("title").isEmpty() ? "COLOMBE" : ring.getString("title");
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setGravity(Gravity.CENTER_HORIZONTAL);
        page.setPadding(dp(24), dp(72), dp(24), dp(72));
        page.setBackground(new GradientDrawable(GradientDrawable.Orientation.TOP_BOTTOM, new int[] {0xFF26307A, 0xFF111833, 0xFF090D18}));
        TextView brand = words("COLOMBE", 14, 0xFF5CE1F2, true);
        brand.setLetterSpacing(.28f);
        page.addView(brand);

        LinearLayout middle = new LinearLayout(this);
        middle.setOrientation(LinearLayout.VERTICAL);
        middle.setGravity(Gravity.CENTER);
        TextView face = words(person.substring(0, person.offsetByCodePoints(0, 1)).toUpperCase(), 52, Color.WHITE, true);
        face.setBackground(shape(GradientDrawable.OVAL, 0xFF2B6FE8, 0xFF7A4BE8));
        face.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        middle.addView(face, new LinearLayout.LayoutParams(dp(128), dp(128)));
        TextView name = words(person, 32, Color.WHITE, true);
        name.setPadding(0, dp(26), 0, dp(8));
        middle.addView(name);
        middle.addView(words(ring.getString("words"), 17, 0xFFB9C2DC, false));
        page.addView(middle, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        ObjectAnimator pulse = ObjectAnimator.ofPropertyValuesHolder(face,
                PropertyValuesHolder.ofFloat(View.SCALE_X, 1, 1.06f), PropertyValuesHolder.ofFloat(View.SCALE_Y, 1, 1.06f));
        pulse.setDuration(800);
        pulse.setRepeatCount(ValueAnimator.INFINITE);
        pulse.setRepeatMode(ValueAnimator.REVERSE);
        pulse.start();

        LinearLayout row = new LinearLayout(this);
        LinearLayout.LayoutParams half = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1);
        row.addView(button(R.drawable.colombe_appel, 135, 0xFFE5484D, ring.getString("refuse"),
                view -> Ring.refuse(getApplicationContext(), ring, null)), half);
        row.addView(button(ring.getBoolean("video") ? R.drawable.colombe_video : R.drawable.colombe_appel, 0, 0xFF22A565,
                ring.getString("answer"), view -> answer()), half);
        page.addView(row, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));
        return page;
    }
}
