package com.colombe.appel;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Person;
import android.content.Context;
import android.content.Intent;
import android.media.AudioAttributes;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.util.Log;

import org.json.JSONObject;

import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/** La sonnerie d'un appel : sa notification, son écran et son refus. */
final class Ring {
    private Ring() {}

    /** L'appel que la personne vient d'accepter, à ouvrir dans COLOMBE. */
    static volatile String answered;

    private static final String CHANNEL = "colombe_appels";

    private static PendingIntent screen(Context context, Bundle ring, boolean answer) {
        Intent intent = new Intent(context, CallActivity.class)
                .setData(Uri.parse("colombe-appel:" + Uri.encode(ring.getString("id")) + (answer ? "/repondre" : "/voir")))
                .putExtras(ring)
                .putExtra("now", answer)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NO_USER_ACTION);
        return PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    @SuppressWarnings("deprecation")
    static void start(Context context, Bundle ring) {
        NotificationManager manager = context.getSystemService(NotificationManager.class);
        AudioAttributes voice = new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build();
        long[] shake = {0, 900, 700, 900, 700};
        Notification.Builder builder;
        if (Build.VERSION.SDK_INT >= 26) {
            // S'il existe déjà, Android garde les réglages de la personne.
            NotificationChannel channel = new NotificationChannel(CHANNEL, "Appels entrants", NotificationManager.IMPORTANCE_HIGH);
            channel.setSound(Settings.System.DEFAULT_RINGTONE_URI, voice);
            channel.enableVibration(true);
            channel.setVibrationPattern(shake);
            channel.setLockscreenVisibility(Notification.VISIBILITY_PUBLIC);
            manager.createNotificationChannel(channel);
            builder = new Notification.Builder(context, CHANNEL)
                    .setTimeoutAfter(Math.max(1000, ring.getLong("until") - System.currentTimeMillis()));
        } else {
            builder = new Notification.Builder(context).setPriority(Notification.PRIORITY_MAX)
                    .setSound(Settings.System.DEFAULT_RINGTONE_URI, voice).setVibrate(shake);
        }
        int icon = context.getResources().getIdentifier("ic_notification", "drawable", context.getPackageName());
        String name = ring.getString("title").isEmpty() ? "COLOMBE" : ring.getString("title");
        PendingIntent open = screen(context, ring, false), answer = screen(context, ring, true);
        PendingIntent refuse = PendingIntent.getBroadcast(context, 0,
                new Intent(context, RefuseReceiver.class).setData(Uri.parse("colombe-appel:" + Uri.encode(ring.getString("id")))).putExtras(ring),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        builder.setSmallIcon(icon != 0 ? icon : R.drawable.colombe_appel)
                .setContentTitle(name).setContentText(ring.getString("words"))
                .setColor(0xFF5CE1F2).setCategory(Notification.CATEGORY_CALL).setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOngoing(true).setContentIntent(open).setFullScreenIntent(open, true);
        if (Build.VERSION.SDK_INT >= 31) {
            Person person = new Person.Builder().setName(name).setImportant(true).build();
            builder.setStyle(Notification.CallStyle.forIncomingCall(person, refuse, answer).setIsVideo(ring.getBoolean("video")));
        } else {
            builder.addAction(new Notification.Action.Builder(null, ring.getString("refuse"), refuse).build())
                    .addAction(new Notification.Action.Builder(null, ring.getString("answer"), answer).build());
        }
        Notification notification = builder.build();
        // La sonnerie se répète jusqu'à la réponse.
        notification.flags |= Notification.FLAG_INSISTENT;
        manager.notify(ring.getInt("number"), notification);
    }

    /** Plus de sonnerie, plus d'écran. */
    static void stop(Context context, String id, int number) {
        context.getSystemService(NotificationManager.class).cancel(number);
        new Handler(Looper.getMainLooper()).post(() -> {
            CallActivity shown = CallActivity.shown;
            if (shown != null && shown.shows(id)) shown.finishAndRemoveTask();
        });
    }

    /** Dit au serveur que la personne refuse, même COLOMBE fermée. */
    static void refuse(Context context, Bundle ring, Runnable done) {
        stop(context, ring.getString("id"), ring.getInt("number"));
        new Thread(() -> {
            try {
                HttpURLConnection line = (HttpURLConnection) new URL(ring.getString("url")).openConnection();
                line.setConnectTimeout(7000);
                line.setReadTimeout(7000);
                line.setRequestMethod("POST");
                line.setDoOutput(true);
                line.setRequestProperty("Content-Type", "application/json");
                line.setRequestProperty("apikey", ring.getString("key"));
                byte[] body = new JSONObject().put("p_token", ring.getString("token")).put("p_call", ring.getString("id"))
                        .toString().getBytes(StandardCharsets.UTF_8);
                try (OutputStream out = line.getOutputStream()) {
                    out.write(body);
                }
                Log.i("COLOMBE", "refus " + line.getResponseCode());
                line.disconnect();
            } catch (Exception error) {
                // Sans réseau, l'appel s'arrête seul après une minute.
                Log.w("COLOMBE", "refus non envoyé");
            } finally {
                if (done != null) done.run();
            }
        }).start();
    }
}
