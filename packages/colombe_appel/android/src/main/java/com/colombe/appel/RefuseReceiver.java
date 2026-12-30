package com.colombe.appel;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** « Refuser », touché dans la notification. */
public class RefuseReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent.getExtras() == null) return;
        PendingResult wait = goAsync();
        Ring.refuse(context.getApplicationContext(), intent.getExtras(), wait::finish);
    }
}
