package com.vakildesk.vakildesk

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import android.util.Log
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID

class MainActivity : FlutterActivity() {
    private var speech: OnDeviceSpeechBridge? = null
    private var noteSpeech: OnDeviceSpeechBridge? = null
    private var resumed = false

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        // Permit synthetic demos only when both native identity checks agree.
        val synthetic = packageName == "com.vakildesk.vakildesk.evaluation" &&
            resources.getBoolean(R.bool.vakildesk_evaluation_build)
        if (!synthetic) {
            window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
        }
        super.onCreate(savedInstanceState)
    }

    override fun onResume() {
        super.onResume()
        resumed = true
    }

    override fun onPause() {
        resumed = false
        speech?.interrupt()
        noteSpeech?.interrupt()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        if (!hasFocus) {
            speech?.interrupt()
            noteSpeech?.interrupt()
        }
        super.onWindowFocusChanged(hasFocus)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        speech?.permissionResult(requestCode, permissions, grantResults)
        noteSpeech?.permissionResult(requestCode, permissions, grantResults)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (pendingResult != null) {
            // Leave any in-flight owned files for guarded startup recovery.
            clearPendingSelection()
        }
        speech?.dispose()
        speech = null
        noteSpeech?.dispose()
        noteSpeech = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var pendingResult: MethodChannel.Result? = null
    private var pendingSource: String? = null
    private var pendingOperationDirectory: File? = null
    private var pendingCameraFile: File? = null
    private val pendingUriPermissions = linkedMapOf<Uri, Int>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val foregroundCheck = {
            resumed && hasWindowFocus() && !isFinishing && !isDestroyed
        }
        speech = OnDeviceSpeechBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
            foregroundCheck,
        )
        noteSpeech = OnDeviceSpeechBridge(
            this,
            flutterEngine.dartExecutor.binaryMessenger,
            foregroundCheck,
            "vakildesk/note_speech",
            OnDeviceSpeechBridge.NOTE_REQUEST_AUDIO,
        )
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "vakildesk/app_config",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "buildConfig" -> result.success(
                    mapOf(
                        "applicationId" to packageName,
                        "evaluation" to resources.getBoolean(R.bool.vakildesk_evaluation_build),
                    ),
                )
                "localTimeZone" -> result.success(java.util.TimeZone.getDefault().id)
                else -> result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        ).setMethodCallHandler { call, result ->
            if (call.method != "pickDiaryImage") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val source = call.argument<String>("source")
            if (source != "gallery" && source != "camera") {
                result.error("invalid_source", "Unsupported image source.", null)
                return@setMethodCallHandler
            }
            if (pendingResult != null) {
                result.error("picker_busy", "An image selection is already active.", null)
                return@setMethodCallHandler
            }
            beginImageSelection(source, result)
        }
    }

    private fun beginImageSelection(source: String, result: MethodChannel.Result) {
        val operation = try {
            createOwnedOperationDirectory(source)
        } catch (error: IOException) {
            result.error("picker_storage", "Unable to prepare private image storage.", null)
            return
        } catch (error: SecurityException) {
            result.error("picker_storage", "Unable to prepare private image storage.", null)
            return
        }

        pendingResult = result
        pendingSource = source
        pendingOperationDirectory = operation
        try {
            val intent = if (source == "gallery") {
                Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "image/*"
                    putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
            } else {
                val cameraFile = File(operation, "capture.jpg")
                if (!cameraFile.createNewFile()) {
                    throw IOException("Unable to create the camera output file.")
                }
                pendingCameraFile = cameraFile
                val cameraUri = FileProvider.getUriForFile(
                    this,
                    "$packageName.diary_picker_file_provider",
                    cameraFile,
                )
                pendingUriPermissions[cameraUri] =
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                    putExtra(MediaStore.EXTRA_OUTPUT, cameraUri)
                    addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or
                            Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                    )
                }
            }
            startActivityForResult(intent, REQUEST_CODE_DIARY_IMAGE)
        } catch (error: ActivityNotFoundException) {
            finishWithError("no_picker", "No compatible image picker is available.")
        } catch (error: IOException) {
            finishWithError("picker_storage", "Unable to prepare private image storage.")
        } catch (error: SecurityException) {
            finishWithError("picker_denied", "The image picker could not be opened.")
        } catch (error: IllegalArgumentException) {
            finishWithError("picker_storage", "Unable to prepare private image storage.")
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CODE_DIARY_IMAGE) return

        val result = pendingResult
        val operation = pendingOperationDirectory
        data?.data?.let { uri ->
            // A camera can echo EXTRA_OUTPUT. Keep its write grant for revocation.
            pendingUriPermissions[uri] =
                (pendingUriPermissions[uri] ?: 0) or Intent.FLAG_GRANT_READ_URI_PERMISSION
        }
        if (result == null || operation == null) {
            try {
                operation?.let(::removeOwnedOperation)
            } catch (error: IOException) {
                Log.e(LOG_TAG, "Could not remove an abandoned picker operation.")
            }
            clearPendingSelection()
            return
        }
        if (resultCode != Activity.RESULT_OK) {
            finishWithCancellation()
            return
        }

        if (pendingSource == "gallery") {
            val uri = data?.data
            if (uri == null || uri.scheme != "content") {
                finishWithError("image_copy_failed", "The picker returned no image.")
                return
            }
            // A documents provider may block. Keep the URI grant until copying finishes.
            Thread {
                val copy = try {
                    copySelectedImage(uri, operation)
                } catch (_: IOException) {
                    null
                } catch (_: RuntimeException) {
                    null
                }
                runOnUiThread {
                    if (pendingResult !== result) return@runOnUiThread
                    if (copy == null) {
                        finishWithError("image_copy_failed", "Unable to copy the selected image.")
                    } else {
                        result.success(copy.absolutePath)
                        clearPendingSelection()
                    }
                }
            }.start()
            return
        }
        val capture = pendingCameraFile
        if (pendingSource != "camera" || capture == null || !capture.isFile || capture.length() == 0L) {
            finishWithError("image_copy_failed", "The camera returned no image.")
            return
        }
        result.success(capture.absolutePath)
        clearPendingSelection()
    }

    private fun copySelectedImage(uri: Uri, operation: File): File {
        val mimeType = contentResolver.getType(uri)
            ?: throw IOException("The selected image type is unknown.")
        val extension = MimeTypeMap.getSingleton()
            .getExtensionFromMimeType(mimeType)
            ?.lowercase()
            ?.takeIf { it in SUPPORTED_EXTENSIONS }
            ?: throw IOException("The selected image type is unsupported.")
        val outputFile = File(operation, "picked.$extension")
        val input = contentResolver.openInputStream(uri)
            ?: throw IOException("The selected image is unavailable.")
        input.use { source ->
            outputFile.outputStream().use { target ->
                val buffer = ByteArray(COPY_BUFFER_SIZE)
                var copied = 0
                while (copied <= MAXIMUM_IMAGE_BYTES) {
                    val remaining = MAXIMUM_IMAGE_BYTES + 1 - copied
                    val count = source.read(buffer, 0, minOf(buffer.size, remaining))
                    if (count < 0) break
                    if (count == 0) throw IOException("Image provider stalled.")
                    target.write(buffer, 0, count)
                    copied += count
                }
            }
        }
        return outputFile
    }

    private fun createOwnedOperationDirectory(source: String): File {
        val pickerRoot = File(cacheDir, PICKER_DIRECTORY_NAME)
        if (!pickerRoot.exists() && !pickerRoot.mkdirs()) {
            throw IOException("Unable to create the diary picker directory.")
        }
        if (!pickerRoot.isDirectory ||
            pickerRoot.canonicalFile != File(cacheDir.canonicalFile, PICKER_DIRECTORY_NAME)
        ) {
            throw IOException("The diary picker directory is unsafe.")
        }
        val rootMarker = File(pickerRoot, PICKER_OWNER_MARKER)
        if (rootMarker.exists()) {
            if (rootMarker.canonicalFile !=
                File(pickerRoot.canonicalFile, PICKER_OWNER_MARKER) ||
                !rootMarker.isFile ||
                rootMarker.readText() != PICKER_OWNER_VALUE
            ) {
                throw IOException("The diary picker directory is not app-owned.")
            }
        } else {
            if (pickerRoot.list()?.isNotEmpty() == true) {
                throw IOException("The diary picker directory contains unknown files.")
            }
            rootMarker.writeText(PICKER_OWNER_VALUE)
        }

        val operation = File(pickerRoot, "${source}_${UUID.randomUUID()}")
        if (!operation.mkdir()) throw IOException("Unable to create a picker operation.")
        try {
            File(operation, PICKER_OPERATION_MARKER).writeText(PICKER_OPERATION_VALUE)
        } catch (error: IOException) {
            operation.deleteRecursively()
            throw error
        }
        return operation
    }

    private fun finishWithCancellation() {
        val result = pendingResult
        try {
            pendingOperationDirectory?.let(::removeOwnedOperation)
            result?.success(null)
        } catch (error: IOException) {
            result?.error(
                "picker_cleanup_failed",
                "The canceled image operation could not be cleaned up.",
                null,
            )
        } finally {
            clearPendingSelection()
        }
    }

    private fun finishWithError(code: String, message: String) {
        val result = pendingResult
        try {
            pendingOperationDirectory?.let(::removeOwnedOperation)
            result?.error(code, message, null)
        } catch (error: IOException) {
            result?.error(
                "picker_cleanup_failed",
                "The temporary image could not be cleaned up; recovery will retry on app start.",
                null,
            )
        } finally {
            clearPendingSelection()
        }
    }

    private fun removeOwnedOperation(operation: File) {
        val pickerRoot = File(cacheDir, PICKER_DIRECTORY_NAME).canonicalFile
        val canonicalOperation = operation.canonicalFile
        val rootMarker = File(pickerRoot, PICKER_OWNER_MARKER)
        if (canonicalOperation != File(pickerRoot, operation.name) ||
            canonicalOperation.parentFile != pickerRoot ||
            !OPERATION_DIRECTORY_PATTERN.matches(canonicalOperation.name)
        ) {
            throw IOException("Refusing to remove an unowned image operation.")
        }
        if (rootMarker.canonicalFile != File(pickerRoot, PICKER_OWNER_MARKER) ||
            !rootMarker.isFile ||
            rootMarker.readText() != PICKER_OWNER_VALUE
        ) {
            throw IOException("Refusing to remove an unowned picker directory.")
        }
        val marker = File(canonicalOperation, PICKER_OPERATION_MARKER)
        if (marker.canonicalFile !=
            File(canonicalOperation, PICKER_OPERATION_MARKER) ||
            !marker.isFile ||
            marker.readText() != PICKER_OPERATION_VALUE
        ) {
            throw IOException("Refusing to remove an unowned image operation.")
        }
        if (canonicalOperation.exists() && !canonicalOperation.deleteRecursively()) {
            throw IOException("Unable to remove a private image operation.")
        }
    }

    private fun clearPendingSelection() {
        pendingUriPermissions.forEach { (uri, flags) ->
            try {
                revokeUriPermission(uri, flags)
            } catch (error: SecurityException) {
                Log.e(LOG_TAG, "Could not revoke a temporary image URI grant.")
            }
        }
        pendingUriPermissions.clear()
        pendingResult = null
        pendingSource = null
        pendingOperationDirectory = null
        pendingCameraFile = null
    }

    companion object {
        private const val CHANNEL_NAME = "com.vakildesk/diary_image_picker"
        private const val REQUEST_CODE_DIARY_IMAGE = 43217
        private const val PICKER_DIRECTORY_NAME = "vakildesk_diary_picker"
        private const val PICKER_OWNER_MARKER = ".vakildesk_picker_owner"
        private const val PICKER_OWNER_VALUE = "vakildesk diary picker cache v1"
        private const val PICKER_OPERATION_MARKER = ".vakildesk_picker_operation"
        private const val PICKER_OPERATION_VALUE =
            "vakildesk diary picker operation v1"
        private val OPERATION_DIRECTORY_PATTERN = Regex(
            "^(gallery|camera)_[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
            RegexOption.IGNORE_CASE,
        )
        private const val LOG_TAG = "VakilDeskDiaryPicker"
        private const val MAXIMUM_IMAGE_BYTES = 10 * 1024 * 1024
        private const val COPY_BUFFER_SIZE = 16 * 1024
        private val SUPPORTED_EXTENSIONS = setOf("jpg", "jpeg", "png", "webp")
    }
}
