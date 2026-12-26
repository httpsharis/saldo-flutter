package com.harry.saldo

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

/**
 * Streams a verified Saldo release APK from the pinned Vercel host into private
 * cache storage and triggers Android's native 1-tap package update installer.
 */
class AppUpdater(
    private val activity: Activity,
    private val channel: MethodChannel,
) {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    @Volatile
    private var downloading = false

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "downloadAndInstall" -> {
                val apkUrl = call.argument<String>("apkUrl")?.trim().orEmpty()
                val expectedSha = call.argument<String>("expectedSha256")?.trim()?.lowercase().orEmpty()
                if (!apkUrl.startsWith(ALLOWED_PREFIX)) {
                    result.error("INVALID_URL", "Update URL must use the official Saldo release host.", null)
                    return
                }
                if (downloading) {
                    result.error("BUSY", "An update download is already in progress.", null)
                    return
                }
                downloading = true
                executor.execute { runDownloadAndInstall(apkUrl, expectedSha, result) }
            }
            "installDownloaded" -> {
                val apkFile = cachedApkFile()
                if (!apkFile.exists() || apkFile.length() <= 0L) {
                    result.error("MISSING_APK", "No downloaded update found yet.", null)
                    return
                }
                val expectedSha = call.argument<String>("expectedSha256")?.trim()?.lowercase().orEmpty()
                if (expectedSha.isNotEmpty() && computeSha256(apkFile) != expectedSha) {
                    apkFile.delete()
                    result.error("SHA_MISMATCH", "Downloaded update failed verification. Please retry.", null)
                    return
                }
                result.success(launchInstallerOrPermission(apkFile))
            }
            else -> result.notImplemented()
        }
    }

    fun dispose() {
        executor.shutdownNow()
    }

    private fun runDownloadAndInstall(
        apkUrl: String,
        expectedSha: String,
        result: MethodChannel.Result,
    ) {
        var conn: HttpURLConnection? = null
        val updatesDir = File(activity.cacheDir, "updates").apply { mkdirs() }
        val partFile = File(updatesDir, "saldo-update.apk.part")
        val finalFile = cachedApkFile()
        try {
            val url = URL(apkUrl)
            conn = (url.openConnection() as HttpURLConnection).apply {
                connectTimeout = 15_000
                readTimeout = 30_000
                instanceFollowRedirects = true
                requestMethod = "GET"
            }
            val code = conn.responseCode
            if (code !in 200..299) {
                postError(result, "HTTP_$code", "Could not download update (HTTP $code).")
                return
            }
            val totalBytes = conn.contentLengthLong
            val digest = MessageDigest.getInstance("SHA-256")
            var received = 0L
            var lastReportedPct = -1

            conn.inputStream.use { input ->
                FileOutputStream(partFile).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                        digest.update(buffer, 0, read)
                        received += read
                        val progress = if (totalBytes > 0L) {
                            (received.toDouble() / totalBytes.toDouble()).coerceIn(0.0, 1.0)
                        } else {
                            -1.0
                        }
                        val pct = if (progress >= 0.0) (progress * 100).toInt() else -1
                        if (pct != lastReportedPct || received == totalBytes) {
                            lastReportedPct = pct
                            mainHandler.post {
                                channel.invokeMethod(
                                    "onProgress",
                                    mapOf(
                                        "progress" to progress,
                                        "receivedBytes" to received,
                                        "totalBytes" to totalBytes,
                                    ),
                                )
                            }
                        }
                    }
                    output.flush()
                }
            }

            val actualSha = digest.digest().joinToString("") { "%02x".format(it) }
            if (expectedSha.isNotEmpty() && actualSha != expectedSha) {
                partFile.delete()
                postError(result, "SHA_MISMATCH", "Downloaded update failed integrity check.")
                return
            }

            if (finalFile.exists()) finalFile.delete()
            if (!partFile.renameTo(finalFile)) {
                partFile.copyTo(finalFile, overwrite = true)
                partFile.delete()
            }

            mainHandler.post {
                if (activity.isFinishing || activity.isDestroyed) {
                    result.error("ACTIVITY_GONE", "App closed before installer opened.", null)
                } else {
                    result.success(launchInstallerOrPermission(finalFile))
                }
            }
        } catch (e: Exception) {
            partFile.delete()
            postError(result, "DOWNLOAD_FAILED", e.message ?: "Download failed.")
        } finally {
            conn?.disconnect()
            downloading = false
        }
    }

    private fun launchInstallerOrPermission(apkFile: File): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${activity.packageName}"),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(settingsIntent)
            return "needs_permission"
        }

        val apkUri = FileProvider.getUriForFile(
            activity,
            "${activity.packageName}.fileprovider",
            apkFile,
        )
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        activity.startActivity(installIntent)
        return "launched"
    }

    private fun cachedApkFile(): File = File(File(activity.cacheDir, "updates"), "saldo-update.apk")

    private fun computeSha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buf = ByteArray(16 * 1024)
            while (true) {
                val read = input.read(buf)
                if (read <= 0) break
                digest.update(buf, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private fun postError(result: MethodChannel.Result, code: String, message: String) {
        mainHandler.post { result.error(code, message, null) }
    }

    companion object {
        private const val ALLOWED_PREFIX = "https://saldo-finance-iota.vercel.app/"
    }
}
