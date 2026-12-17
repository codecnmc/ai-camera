package app.smartphoto.smart_photo_camera

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaScannerConnection
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val galleryIo = Executors.newSingleThreadExecutor()
    private var thumbnailPermission: MethodChannel.Result? = null
    private var systemTts: SystemTts? = null
    private var systemAsr: SystemAsr? = null
    private var permissionRequest: Pair<String, MethodChannel.Result>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.smartphoto/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "version" -> {
                        val info = packageManager.getPackageInfo(packageName, 0)
                        result.success(mapOf("version" to info.versionName, "code" to info.versionCode,
                            "source" to applicationInfo.sourceDir, "cache" to cacheDir.path))
                    }
                    "install" -> installUpdate(result)
                    else -> result.notImplemented()
                }
            }
        io.flutter.plugins.camerax.SmartPhotoCameraControls.attach(flutterEngine, this)
        systemTts = SystemTts(this, flutterEngine.dartExecutor.binaryMessenger)
        systemAsr = SystemAsr(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.smartphoto/gallery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "save" -> {
                        val path = call.arguments as? String
                        if (path == null) result.error("gallery_save", "Missing photo path", null)
                        else requestSave(path, result)
                    }
                    "latest" -> latestPhoto(result)
                    "startupPermission", "allowPreview" -> {
                        val startup = call.method == "startupPermission"
                        val preferences = getSharedPreferences("gallery", MODE_PRIVATE)
                        if (startup && preferences.getBoolean("asked", false)) {
                            result.success(null)
                            return@setMethodCallHandler
                        }
                        if (startup) preferences.edit().putBoolean("asked", true).apply()
                        val permission = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES
                            else Manifest.permission.READ_EXTERNAL_STORAGE
                        if (Build.VERSION.SDK_INT < 23 || checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
                            if (startup) result.success(null) else latestPhoto(result)
                        } else if (thumbnailPermission == null) {
                            if (!startup) thumbnailPermission = result
                            requestPermissions(arrayOf(permission), if (startup) 7825 else 7824)
                            if (startup) result.success(null)
                        } else result.success(null)
                    }
                    "open" -> openGallery(result)
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun installUpdate(result: MethodChannel.Result) {
        val apk = File(cacheDir, "updates/yingka.apk")
        galleryIo.execute {
            val valid = runCatching {
                val installed = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                val next = packageManager.getPackageArchiveInfo(apk.path, PackageManager.GET_SIGNATURES)
                next != null && next.packageName == packageName && next.versionCode > installed.versionCode &&
                    !installed.signatures.isNullOrEmpty() && installed.signatures.contentEquals(next.signatures)
            }.getOrDefault(false)
            runOnUiThread {
                if (!valid) {
                    result.error("signature", "版本或签名不匹配，请使用原安装渠道更新", null)
                    return@runOnUiThread
                }
                try {
                    if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                        startActivity(Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                            android.net.Uri.parse("package:$packageName")))
                        result.success(false)
                    } else {
                        val uri = androidx.core.content.FileProvider.getUriForFile(this, "$packageName.updates", apk)
                        startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                        result.success(true)
                    }
                } catch (error: Exception) {
                    result.error("install", "无法打开系统安装器", null)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun requestSave(path: String, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            if (permissionRequest != null) {
                result.error("gallery_save", "Another save is pending", null)
                return
            }
            permissionRequest = path to result
            requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), SAVE_PERMISSION)
        } else {
            save(path, result)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (systemAsr?.onPermissionResult(requestCode, grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) == true) return
        if (requestCode == 7824) {
            thumbnailPermission?.let { latestPhoto(it) }
            thumbnailPermission = null
            return
        }
        if (requestCode != SAVE_PERMISSION) return
        val (path, result) = permissionRequest ?: return
        permissionRequest = null
        if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) save(path, result)
        else result.error("gallery_permission", "Storage permission denied", null)
    }

    private fun save(path: String, result: MethodChannel.Result) {
        galleryIo.execute {
            try {
                val source = File(path)
                if (!source.isFile || source.length() == 0L) throw IOException("Photo missing or empty")
                val extension = when (source.extension.lowercase()) {
                    "png", "webp", "gif" -> source.extension.lowercase()
                    else -> "jpg"
                }
                val fileName = "SmartPhoto_${System.currentTimeMillis()}.$extension"
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) saveWithMediaStore(source, fileName)
                else saveLegacy(source, fileName)
                runOnUiThread { result.success(null) }
            } catch (error: Exception) {
                runOnUiThread { result.error("gallery_save", error.message, null) }
            }
        }
    }

    private fun photoMimeType(fileName: String): String =
        android.webkit.MimeTypeMap.getSingleton().getMimeTypeFromExtension(fileName.substringAfterLast('.')) ?: "image/jpeg"

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun saveWithMediaStore(source: File, fileName: String) {
        val metadata = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
            put(MediaStore.Images.Media.MIME_TYPE, photoMimeType(fileName))
            put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/SmartPhoto")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, metadata)
            ?: throw IOException("Could not create a gallery entry")
        try {
            val output = contentResolver.openOutputStream(uri) ?: throw IOException("Could not open a gallery entry")
            output.use { stream -> source.inputStream().use { it.copyTo(stream) } }
            val published = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            if (contentResolver.update(uri, published, null, null) != 1) throw IOException("Could not publish photo")
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }

    @Suppress("DEPRECATION")
    private fun saveLegacy(source: File, fileName: String) {
        val directory = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "SmartPhoto")
        if (!directory.isDirectory && !directory.mkdirs()) throw IOException("Could not create gallery directory")
        val photo = File(directory, fileName)
        try {
            source.copyTo(photo)
        } catch (error: IOException) {
            photo.delete()
            throw error
        }
        MediaScannerConnection.scanFile(this, arrayOf(photo.absolutePath), arrayOf(photoMimeType(fileName)), null)
    }

    // 只查询系统允许访问的最新照片。
    @Suppress("DEPRECATION")
    private fun latestPhoto(result: MethodChannel.Result) {
        galleryIo.execute {
            val bytes = runCatching {
                val images = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
                val id = contentResolver.query(images, arrayOf("_id"), null, null,
                    "date_added DESC, _id DESC")?.use {
                    if (it.moveToFirst()) it.getLong(0) else null
                } ?: return@runCatching null
                val bitmap = if (Build.VERSION.SDK_INT >= 29) {
                    contentResolver.loadThumbnail(android.content.ContentUris.withAppendedId(images, id),
                        android.util.Size(160, 160), null)
                } else {
                    MediaStore.Images.Thumbnails.getThumbnail(contentResolver, id,
                        MediaStore.Images.Thumbnails.MICRO_KIND, null)
                } ?: return@runCatching null
                try {
                    java.io.ByteArrayOutputStream().use {
                        bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 88, it)
                        it.toByteArray()
                    }
                } finally {
                    bitmap.recycle()
                }
            }.getOrNull()
            runOnUiThread { result.success(bytes) }
        }
    }

    private fun openGallery(result: MethodChannel.Result) {
        try {
            startActivity(Intent.makeMainSelectorActivity(Intent.ACTION_MAIN, Intent.CATEGORY_APP_GALLERY))
        } catch (_: ActivityNotFoundException) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, MediaStore.Images.Media.EXTERNAL_CONTENT_URI))
            } catch (_: ActivityNotFoundException) {
                result.error("gallery_open", "No gallery app installed", null)
                return
            }
        }
        result.success(null)
    }

    override fun onPause() {
        systemAsr?.onPause()
        systemTts?.stop()
        super.onPause()
    }

    override fun onDestroy() {
        systemAsr?.dispose()
        systemTts?.dispose()
        galleryIo.shutdown()
        super.onDestroy()
    }

    private companion object {
        const val SAVE_PERMISSION = 4529
    }
}
