package eu.gantdev.chordprosetlists

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
    private val keyAlias = "chordprosetlists.pcloud"
    private var authorization: MethodChannel.Result? = null
    private var browserOpened = false
    private var performanceFullscreen = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eu.gantdev.chordprosetlists/window")
            .setMethodCallHandler { call, result ->
                val enabled = call.arguments as? Boolean
                if (call.method != "setFullscreen") {
                    result.notImplemented()
                } else if (enabled == null) {
                    result.error("arguments", "Expected a boolean", null)
                } else {
                    performanceFullscreen = enabled
                    updateFullscreen()
                    result.success(null)
                }
            }
        configureCloudChannel(flutterEngine, "cloud", keyAlias)
        configureCloudChannel(flutterEngine, "dropbox", "chordprosetlists.dropbox")
    }

    private fun configureCloudChannel(flutterEngine: FlutterEngine, channel: String, alias: String) {
        val credentials = getSharedPreferences(alias, MODE_PRIVATE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "eu.gantdev.chordprosetlists/$channel")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "open" -> {
                            val url = Uri.parse(call.arguments as String)
                            require(channel == "dropbox" && url.scheme == "https" && url.host == "www.dropbox.com")
                            startActivity(Intent(Intent.ACTION_VIEW, url))
                            result.success(null)
                        }
                        "authorize" -> {
                            if (authorization != null) {
                                result.error("busy", "Sign-in is already in progress.", null)
                            } else {
                                val url = Uri.parse(call.arguments as String)
                                startActivity(Intent(Intent.ACTION_VIEW, url))
                                authorization = result
                                browserOpened = false
                            }
                        }
                        "save" -> {
                            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                            cipher.init(Cipher.ENCRYPT_MODE, secretKey(alias))
                            val ciphertext = cipher.doFinal((call.arguments as String).toByteArray(Charsets.UTF_8))
                            val saved = credentials.edit()
                                .putString("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
                                .putString("data", Base64.encodeToString(ciphertext, Base64.NO_WRAP))
                                .commit()
                            check(saved)
                            result.success(null)
                        }
                        "read" -> {
                            val data = credentials.getString("data", null)
                            val iv = credentials.getString("iv", null)
                            if (data == null || iv == null) {
                                result.success(null)
                            } else {
                                val cipher = Cipher.getInstance("AES/GCM/NoPadding")
                                val spec = GCMParameterSpec(128, Base64.decode(iv, Base64.NO_WRAP))
                                cipher.init(Cipher.DECRYPT_MODE, secretKey(alias), spec)
                                result.success(String(cipher.doFinal(Base64.decode(data, Base64.NO_WRAP)), Charsets.UTF_8))
                            }
                        }
                        "disconnect" -> {
                            check(credentials.edit().clear().commit())
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("cloud", "Could not complete the cloud operation.", null)
                }
            }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus && performanceFullscreen) updateFullscreen()
    }

    private fun updateFullscreen() {
        val controller = WindowCompat.getInsetsController(window, window.decorView)
        val bars = WindowInsetsCompat.Type.systemBars()
        if (performanceFullscreen) {
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            controller.hide(bars)
        } else {
            controller.show(bars)
            controller.systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_DEFAULT
        }
    }

    override fun onPause() {
        super.onPause()
        if (authorization != null) browserOpened = true
    }

    override fun onResume() {
        super.onResume()
        if (!browserOpened) return
        val pending = authorization
        Handler(Looper.getMainLooper()).postDelayed({
            if (pending != null && pending === authorization) {
                authorization = null
                pending.error("cancelled", "Sign-in was cancelled.", null)
            }
        }, 500)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val callback = intent.data ?: return
        if (callback.scheme == "eu.gantdev.chordprosetlists" && callback.host == "oauth") {
            val pending = authorization
            authorization = null
            pending?.success(callback.toString())
        }
    }

    private fun secretKey(alias: String): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(alias, null) as? SecretKey
        if (existing != null) return existing
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(
                alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
            ).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
        )
        return generator.generateKey()
    }
}
