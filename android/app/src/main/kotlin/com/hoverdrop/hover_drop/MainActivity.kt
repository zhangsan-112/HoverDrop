package com.hoverdrop.hover_drop

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.PowerManager
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var wifiLock: WifiManager.WifiLock? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var mcastLock: WifiManager.MulticastLock? = null

    private var pendingExportSrc: String? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private val reqExport = 9021

    override fun onResume() {
        super.onResume()
        try {
            val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            mcastLock = (mcastLock ?: wifi.createMulticastLock("lan:mcast").apply { setReferenceCounted(false) }).apply { if (!isHeld) acquire() }
        } catch (_: Exception) {}
    }

    override fun onPause() {
        try { mcastLock?.let { if (it.isHeld) it.release() } } catch (_: Exception) {}
        super.onPause()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lan_transfer/perf_lock")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "acquire" -> {
                        val wifi = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        val power = applicationContext.getSystemService(Context.POWER_SERVICE) as PowerManager
                        wifiLock = (wifiLock ?: wifi.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "lan:wifi").apply { setReferenceCounted(false) }).apply { if (!isHeld) acquire() }
                        wakeLock = (wakeLock ?: power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "lan:wake").apply { setReferenceCounted(false) }).apply { if (!isHeld) acquire(3600_000L) }
                        result.success(true)
                    }
                    "release" -> {
                        wifiLock?.let { if (it.isHeld) it.release() }
                        wakeLock?.let { if (it.isHeld) it.release() }
                        result.success(true)
                    }
                    "openFile" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("ARG", "Missing path", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(path)
                            val uri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
                            val ext = file.extension.lowercase()
                            val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, mime)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(Intent.createChooser(intent, "预览 / 打开文件"))
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_ERR", e.message, null)
                        }
                    }
                    "exportFile" -> {
                        val srcPath = call.argument<String>("srcPath")
                        val fileName = call.argument<String>("fileName") ?: "file"
                        if (srcPath.isNullOrEmpty()) {
                            result.error("ARG", "Missing srcPath", null)
                            return@setMethodCallHandler
                        }
                        pendingExportSrc = srcPath
                        pendingExportResult = result
                        val ext = File(fileName).extension.lowercase()
                        val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "application/octet-stream"
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mime
                            putExtra(Intent.EXTRA_TITLE, fileName)
                        }
                        startActivityForResult(intent, reqExport)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != reqExport) return
        val res = pendingExportResult
        val src = pendingExportSrc
        pendingExportResult = null
        pendingExportSrc = null
        if (res == null) return
        if (resultCode != Activity.RESULT_OK || data?.data == null || src == null) {
            res.success(null)
            return
        }
        val destUri = data.data!!
        Thread {
            try {
                File(src).inputStream().use { input ->
                    contentResolver.openOutputStream(destUri)?.use { output ->
                        input.copyTo(output, 1024 * 1024)
                    } ?: throw IllegalStateException("Cannot open output stream")
                }
                runOnUiThread { res.success(destUri.toString()) }
            } catch (e: Exception) {
                runOnUiThread { res.error("EXPORT_ERR", e.message, null) }
            }
        }.start()
    }
}
