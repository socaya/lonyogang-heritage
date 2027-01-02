package com.lonyogang.lonyogang_heritage

import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity

/**
 * Extends [FlutterFragmentActivity] (required by `local_auth` for Android
 * BiometricPrompt), applies [WindowManager.LayoutParams.FLAG_SECURE] so
 * financial balances, TOTP secrets, and decrypted attachments never leak into
 * the OS Recents switcher or screenshots, and disables OS heuristic Autofill
 * so password managers never inject wrong or auto-generated strings into local
 * vault passphrase fields.
 */
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            window.decorView.importantForAutofill =
                View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        }
    }
}
