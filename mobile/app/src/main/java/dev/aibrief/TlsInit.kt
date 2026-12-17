package dev.aibrief

import android.content.Context

/** Hands the app Context to rustls-platform-verifier; must run before the bridge makes any HTTPS request. */
object TlsInit {
    init {
        System.loadLibrary("aibrief_bridge")
    }

    /** Implemented in mobile/bridge/src/lib.rs (`Java_dev_aibrief_TlsInit_init`). */
    @JvmStatic
    external fun init(context: Context)
}
