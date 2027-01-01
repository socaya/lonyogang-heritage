package com.lonyogang.lonyogang_heritage

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity

/**
 * Extends [FlutterFragmentActivity] (required by `local_auth` for Android
 * BiometricPrompt) and applies [WindowManager.LayoutParams.FLAG_SECURE] so
 * financial balances, TOTP secrets, and decrypted attachments never leak into
 * the OS Recents switcher or screenshots.
 */
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(
            WindowManager.LayoutParams.FLAG_SECURE,
            WindowManager.LayoutParams.FLAG_SECURE,
        )
    }
}
