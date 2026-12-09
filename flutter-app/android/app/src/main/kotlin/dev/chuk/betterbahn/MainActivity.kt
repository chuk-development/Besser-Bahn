package dev.chuk.betterbahn

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val OAUTH_CHANNEL = "dev.chuk.betterbahn/oauth"
        private const val OAUTH_REQUEST = 7041
        private const val SHARE_CHANNEL = "dev.chuk.betterbahn/share_import"

        /** A shared ticket PDF larger than this is not a ticket. */
        private const val MAX_PDF_BYTES = 20 * 1024 * 1024
    }

    private var pendingOAuthResult: MethodChannel.Result? = null

    /** A ticket PDF / text handed to the app, waiting for Flutter to take it. */
    private var pendingShare: Map<String, Any>? = null
    private var shareChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Only a fresh launch carries the share; a re-created activity would
        // import the same ticket again.
        if (savedInstanceState == null) pendingShare = readShare(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val share = readShare(intent) ?: return
        val channel = shareChannel
        if (channel != null) {
            channel.invokeMethod("onShare", share)
        } else {
            pendingShare = share
        }
    }

    /**
     * The PDF bytes or the text of an "Öffnen mit" / "Teilen an" intent (#61).
     * Read here because a content:// grant only lasts while this activity
     * holds the intent. Never logged: it is the rider's ticket.
     */
    private fun readShare(intent: Intent?): Map<String, Any>? {
        if (intent == null) return null
        val action = intent.action
        if (action != Intent.ACTION_VIEW && action != Intent.ACTION_SEND) return null
        val type = intent.type ?: ""
        if (action == Intent.ACTION_SEND && type.startsWith("text/")) {
            val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
            if (text.isNullOrBlank()) return null
            return mapOf("kind" to "text", "text" to text)
        }
        val uri: Uri? = if (action == Intent.ACTION_VIEW) {
            intent.data
        } else if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        if (uri == null) return null
        return try {
            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val out = ByteArrayOutputStream()
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    out.write(buf, 0, n)
                    if (out.size() > MAX_PDF_BYTES) return mapOf("kind" to "error", "error" to "too_large")
                }
                out.toByteArray()
            } ?: return null
            mapOf("kind" to "pdf", "bytes" to bytes)
        } catch (e: Exception) {
            mapOf("kind" to "error", "error" to "unreadable")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        shareChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SHARE_CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                if (call.method == "takePending") {
                    result.success(pendingShare)
                    pendingShare = null
                } else {
                    result.notImplemented()
                }
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OAUTH_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method != "authenticate") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                val url = call.argument<String>("url")
                val callbackScheme = call.argument<String>("callbackUrlScheme")
                if (url.isNullOrBlank() || callbackScheme.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "OAuth URL or callback scheme is missing", null)
                    return@setMethodCallHandler
                }
                if (pendingOAuthResult != null) {
                    result.error("AUTH_IN_PROGRESS", "An OAuth login is already in progress", null)
                    return@setMethodCallHandler
                }

                pendingOAuthResult = result
                startActivityForResult(
                    OAuthManagementActivity.createIntent(this, url, callbackScheme),
                    OAUTH_REQUEST,
                )
            }
    }

    @Deprecated("Deprecated in Android, still required by FlutterActivity's result dispatch")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != OAUTH_REQUEST) return

        val result = pendingOAuthResult ?: return
        pendingOAuthResult = null
        when (resultCode) {
            Activity.RESULT_OK -> {
                val callbackUrl = data?.getStringExtra(OAuthManagementActivity.EXTRA_CALLBACK_URL)
                if (callbackUrl == null) {
                    result.error("FAILED", "Authentication returned no callback URL", null)
                } else {
                    result.success(callbackUrl)
                }
            }
            else -> result.error("CANCELED", "User canceled authentication", null)
        }
    }
}
