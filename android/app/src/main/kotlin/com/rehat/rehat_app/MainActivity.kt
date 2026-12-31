package com.rehat.rehat_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Channel ber-importance HIGH agar notifikasi FCM tampil sebagai
        // heads-up (popup), bukan hanya masuk ke tray secara senyap.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                "high_importance_channel",
                "Notifikasi Penting",
                NotificationManager.IMPORTANCE_HIGH,
            ).apply {
                description = "Notifikasi pesanan & promo Rehat Coffeehouse"
                enableVibration(true)
            }
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(channel)
        }
    }

    // Pembaruan aplikasi. Dipanggil hanya oleh build admin
    // (lib/features/app_update); build pelanggan tak punya izin memasang APK.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rehat/app_update")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "info" -> result.success(updateInfo())
                        "install" -> result.success(installUpdate(call.arguments as String))
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("APP_UPDATE_FAILED", e.message, null)
                }
            }
        // Layar tetap menyala selama HP kasir menunggu pesanan untuk dicetak
        // (lib/features/printer/application/self_order_print.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rehat/screen")
            .setMethodCallHandler { call, result ->
                if (call.method != "keepOn") return@setMethodCallHandler result.notImplemented()
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.arguments == true) window.addFlags(flag) else window.clearFlags(flag)
                result.success(null)
            }
    }

    private fun updateInfo(): Map<String, Any?> {
        val info = packageManager.getPackageInfo(packageName, 0)
        @Suppress("DEPRECATION")
        return mapOf(
            "versionCode" to info.versionCode,
            "versionName" to info.versionName,
            // APK rilis hanya dibuat untuk arm64.
            "supported" to Build.SUPPORTED_ABIS.contains("arm64-v8a"),
            "apkPath" to File(cacheDir, "updates").apply { mkdirs() }.resolve("rehat.apk").path,
        )
    }

    /** true = layar pemasangan terbuka; false = izin "sumber tidak dikenal" diminta dulu. */
    private fun installUpdate(path: String): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName")),
            )
            return false
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.app_update", File(path))
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
        return true
    }
}
