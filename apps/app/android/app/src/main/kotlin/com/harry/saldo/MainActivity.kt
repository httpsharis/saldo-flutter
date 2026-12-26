package com.harry.saldo

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var deepLinkChannel: MethodChannel? = null
    private var appUpdater: AppUpdater? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingMediaResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        deepLinkChannel = MethodChannel(messenger, "saldo/deep_links").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialLink" -> result.success(intent?.dataString)
                    else -> result.notImplemented()
                }
            }
        }

        MethodChannel(messenger, "saldo/prefs").setMethodCallHandler { call, result ->
            val prefs = getSharedPreferences("saldo_prefs", Context.MODE_PRIVATE)
            when (call.method) {
                "getString" -> {
                    val key = call.argument<String>("key")
                    if (key == null) {
                        result.error("INVALID_ARGS", "Missing key", null)
                    } else {
                        result.success(prefs.getString(key, null))
                    }
                }
                "setString" -> {
                    val key = call.argument<String>("key")
                    val value = call.argument<String>("value")
                    if (key == null || value == null) {
                        result.error("INVALID_ARGS", "Missing key or value", null)
                    } else {
                        prefs.edit().putString(key, value).apply()
                        result.success(null)
                    }
                }
                "remove" -> {
                    val key = call.argument<String>("key")
                    if (key == null) {
                        result.error("INVALID_ARGS", "Missing key", null)
                    } else {
                        prefs.edit().remove(key).apply()
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "saldo/notifications").setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                            PackageManager.PERMISSION_GRANTED
                    ) {
                        result.success(true)
                    } else {
                        pendingPermissionResult?.error("CANCELLED", "Superseded permission check", null)
                        pendingPermissionResult = result
                        requestPermissions(
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            REQ_NOTIFICATION_PERMISSION
                        )
                    }
                }
                "scheduleDailyReminders" -> {
                    val mHour = call.argument<Int>("morningHour") ?: ReminderReceiver.DEFAULT_MORNING_HOUR
                    val mMin = call.argument<Int>("morningMinute") ?: ReminderReceiver.DEFAULT_MORNING_MINUTE
                    val eHour = call.argument<Int>("eveningHour") ?: ReminderReceiver.DEFAULT_EVENING_HOUR
                    val eMin = call.argument<Int>("eveningMinute") ?: ReminderReceiver.DEFAULT_EVENING_MINUTE
                    ReminderReceiver.scheduleDailyReminders(
                        applicationContext,
                        mHour,
                        mMin,
                        eHour,
                        eMin
                    )
                    result.success(true)
                }
                "cancelDailyReminders" -> {
                    ReminderReceiver.cancelDailyReminders(applicationContext)
                    result.success(null)
                }
                "showTestReminder" -> {
                    val isEvening = call.argument<Boolean>("isEvening") ?: false
                    ReminderReceiver.showSampleReminder(applicationContext, isEvening)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "saldo/media").setMethodCallHandler { call, result ->
            when (call.method) {
                "pickImage" -> {
                    pendingMediaResult?.success(null)
                    pendingMediaResult = result
                    val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                        type = "image/*"
                        addCategory(Intent.CATEGORY_OPENABLE)
                    }
                    startActivityForResult(
                        Intent.createChooser(intent, "Select receipt image"),
                        REQ_PICK_IMAGE
                    )
                }
                "capturePhoto" -> {
                    pendingMediaResult?.success(null)
                    pendingMediaResult = result
                    val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE)
                    if (intent.resolveActivity(packageManager) != null) {
                        startActivityForResult(intent, REQ_CAPTURE_PHOTO)
                    } else {
                        pendingMediaResult = null
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        val updaterChannel = MethodChannel(messenger, "saldo/updater")
        val updater = AppUpdater(this, updaterChannel)
        appUpdater = updater
        updaterChannel.setMethodCallHandler { call, result ->
            updater.handle(call, result)
        }
    }

    override fun onDestroy() {
        appUpdater?.dispose()
        appUpdater = null
        super.onDestroy()
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode == REQ_PICK_IMAGE) {
            val result = pendingMediaResult
            pendingMediaResult = null
            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                result?.success(null)
                return
            }
            result?.success(readScaledImagePayload(data.data!!))
            return
        }
        if (requestCode == REQ_CAPTURE_PHOTO) {
            val result = pendingMediaResult
            pendingMediaResult = null
            @Suppress("DEPRECATION")
            val bitmap = data?.extras?.get("data") as? Bitmap
            if (resultCode != Activity.RESULT_OK || bitmap == null) {
                result?.success(null)
                return
            }
            val out = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.JPEG, 88, out)
            result?.success(
                mapOf(
                    "bytes" to out.toByteArray(),
                    "mimeType" to "image/jpeg",
                    "name" to "camera_receipt.jpg"
                )
            )
            return
        }
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun readScaledImagePayload(uri: Uri): Map<String, Any>? {
        return try {
            val rawBytes = contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts)

            var sampleSize = 1
            val maxDim = maxOf(opts.outWidth, opts.outHeight)
            while (maxDim / sampleSize > 1280) {
                sampleSize *= 2
            }
            val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val decoded = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decodeOpts)
            val jpegBytes = if (decoded != null) {
                val baos = ByteArrayOutputStream()
                decoded.compress(Bitmap.CompressFormat.JPEG, 85, baos)
                decoded.recycle()
                baos.toByteArray()
            } else {
                rawBytes
            }
            val name = queryDisplayName(uri) ?: "receipt.jpg"
            mapOf(
                "bytes" to jpegBytes,
                "mimeType" to "image/jpeg",
                "name" to name
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) cursor.getString(0) else null
            }
        } catch (_: Exception) {
            null
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == REQ_NOTIFICATION_PERMISSION) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermissionResult?.success(granted)
            pendingPermissionResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.dataString?.let { url ->
            deepLinkChannel?.invokeMethod("onLink", url)
        }
    }

    companion object {
        private const val REQ_NOTIFICATION_PERMISSION = 7042
        private const val REQ_PICK_IMAGE = 7043
        private const val REQ_CAPTURE_PHOTO = 7044
    }
}
