package com.colombe.appel;

import android.app.NotificationManager;
import android.content.Context;
import android.os.Build;
import android.os.Bundle;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** Le canal « colombe/sonnerie », présent aussi quand Firebase réveille COLOMBE fermée. */
public class AppelPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private MethodChannel channel;
    private Context context;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        context = binding.getApplicationContext();
        channel = new MethodChannel(binding.getBinaryMessenger(), "colombe/sonnerie");
        channel.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
    }

    @Override
    public void onMethodCall(MethodCall call, MethodChannel.Result result) {
        try {
            switch (call.method) {
                case "ring": {
                    Bundle ring = new Bundle();
                    for (String key : new String[] {"id", "title", "words", "answer", "refuse", "url", "key", "token"}) {
                        String value = call.argument(key);
                        ring.putString(key, value == null ? "" : value);
                    }
                    ring.putInt("number", ((Number) call.argument("number")).intValue());
                    ring.putBoolean("video", Boolean.TRUE.equals(call.argument("video")));
                    ring.putLong("until", System.currentTimeMillis() + ((Number) call.argument("left")).longValue());
                    Ring.start(context, ring);
                    result.success(null);
                    break;
                }
                case "stop": {
                    String id = call.argument("id");
                    Ring.stop(context, id, ((Number) call.argument("number")).intValue());
                    result.success(null);
                    break;
                }
                case "answered": {
                    String id = Ring.answered;
                    Ring.answered = null;
                    result.success(id);
                    break;
                }
                case "canFullScreen":
                    result.success(Build.VERSION.SDK_INT < 34
                            || context.getSystemService(NotificationManager.class).canUseFullScreenIntent());
                    break;
                default:
                    result.notImplemented();
            }
        } catch (RuntimeException error) {
            // COLOMBE montre alors sa notification simple.
            result.error("sonnerie", error.getMessage(), null);
        }
    }
}
