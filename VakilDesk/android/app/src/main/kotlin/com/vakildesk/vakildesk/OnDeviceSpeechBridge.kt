package com.vakildesk.vakildesk

import android.Manifest.permission.RECORD_AUDIO
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** All calls, service callbacks and lifecycle transitions run on the main thread. */
internal class OnDeviceSpeechBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val foreground: () -> Boolean,
    channelName: String = "vakildesk/speech",
    private val requestCode: Int = REQUEST_AUDIO,
) {
    private val channel = MethodChannel(messenger, channelName)
    private val main = Handler(Looper.getMainLooper())
    private var active: Session? = null
    private var permissionReply: MethodChannel.Result? = null
    private var blocked = false
    private val permissionTimeout = Runnable { completePermission("unavailable") }

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun hasPermission() = activity.checkSelfPermission(RECORD_AUDIO) == PERMISSION_GRANTED

    // A permission grant only completes the request. Recording needs a separate start.
    private fun permission(request: Boolean, reply: MethodChannel.Result) {
        when {
            Build.VERSION.SDK_INT < 33 -> reply.success("unavailable")
            hasPermission() -> reply.success("granted")
            !request -> reply.success(if (blocked) "blocked" else "denied")
            !foreground() || permissionReply != null || active != null -> reply.success("unavailable")
            else -> {
                permissionReply = reply
                main.postDelayed(permissionTimeout, 45_000)
                try {
                    activity.requestPermissions(arrayOf(RECORD_AUDIO), requestCode)
                } catch (_: RuntimeException) {
                    completePermission("unavailable")
                }
            }
        }
    }

    fun permissionResult(requestCode: Int, permissions: Array<out String>, grants: IntArray) {
        if (requestCode != this.requestCode || permissionReply == null) return
        val index = permissions.indexOf(RECORD_AUDIO)
        if (index !in grants.indices) return completePermission("denied")
        val granted = grants[index] == PERMISSION_GRANTED && hasPermission()
        blocked = !granted && !activity.shouldShowRequestPermissionRationale(RECORD_AUDIO)
        completePermission(if (granted) "granted" else if (blocked) "blocked" else "denied")
    }

    private fun completePermission(status: String) {
        main.removeCallbacks(permissionTimeout)
        val reply = permissionReply
        permissionReply = null
        reply?.success(status)
    }

    private fun handle(call: MethodCall, reply: MethodChannel.Result) {
        if (call.method == "permission" || call.method == "requestPermission") {
            return permission(call.method == "requestPermission", reply)
        }
        val args = call.arguments as? Map<*, *> ?: return reply.error("error", null, null)
        val id = when (val value = args["id"]) {
            is Int -> value.toLong()
            is Long -> value
            else -> return reply.error("error", null, null)
        }
        val session = active?.takeIf { it.id == id }
        when (call.method) {
            "stop" -> {
                session?.stop()
                reply.success(null)
            }
            "cancel" -> {
                session?.finish("interrupted", silent = true)
                reply.success(null)
            }
            "availability", "start" -> {
                val probe = call.method == "availability"
                val language = args["language"] as? String
                fun reject(code: String) {
                    if (probe) reply.success(code) else reply.error(code, null, null)
                }
                when {
                    Build.VERSION.SDK_INT < 33 -> reject("unavailable")
                    language == null || language !in LANGUAGES -> reject("unavailable")
                    active != null || permissionReply != null -> reject("busy")
                    !foreground() -> reject(if (probe) "unavailable" else "interrupted")
                    !hasPermission() -> reject("permissionDenied")
                    else -> {
                        val next = Session(id, probe, reply)
                        active = next
                        next.check(language)
                    }
                }
            }
            else -> reply.notImplemented()
        }
    }

    fun interrupt() {
        active?.finish("interrupted")
    }

    fun dispose() {
        interrupt()
        completePermission("unavailable")
        channel.setMethodCallHandler(null)
    }

    // A fresh recognizer/listener pair per operation prevents late callbacks from
    // being attributed to a new session, even if the caller reuses a numeric ID.
    private inner class Session(
        val id: Long,
        private val probe: Boolean,
        private val reply: MethodChannel.Result,
    ) : RecognitionListener {
        private var recognizer: SpeechRecognizer? = null
        private var listening = false
        private var stopping = false
        private val timeout = Runnable { finish("timeout") }

        @RequiresApi(33)
        fun check(language: String) {
            try {
                if (!SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)) {
                    return finish("unavailable")
                }
                val engine = SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
                recognizer = engine
                engine.setRecognitionListener(this)
                val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE, language)
                    putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                    putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
                    putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                }
                main.postDelayed(timeout, 5_000)
                engine.checkRecognitionSupport(
                    intent,
                    activity.mainExecutor,
                    object : RecognitionSupportCallback {
                        override fun onError(error: Int) {
                            if (!listening) finish(errorCode(error))
                        }

                        override fun onSupportResult(support: RecognitionSupport) {
                            if (active !== this@Session || listening) return
                            try {
                                // The offline preference alone is never evidence.
                                if (support.onlineLanguages.isNotEmpty()) return finish("unavailable")
                                if (support.installedOnDeviceLanguages.none { it.equals(language, true) }) {
                                    return finish("modelMissing")
                                }
                                if (!foreground()) return finish("interrupted")
                                if (!hasPermission()) return finish("permissionDenied")
                                if (probe) return finish("available")
                                engine.startListening(intent)
                                listening = true
                                main.removeCallbacks(timeout)
                                main.postDelayed(timeout, 30_000)
                                reply.success(null)
                            } catch (_: SecurityException) {
                                finish("permissionDenied")
                            } catch (_: RuntimeException) {
                                finish("unavailable")
                            }
                        }
                    },
                )
            } catch (_: SecurityException) {
                finish("permissionDenied")
            } catch (_: RuntimeException) {
                finish("unavailable")
            }
        }

        fun stop() {
            if (!listening) return finish("interrupted")
            if (stopping) return
            stopping = true
            main.postDelayed(timeout, 5_000)
            try {
                recognizer?.stopListening()
            } catch (_: RuntimeException) {
                finish("interrupted")
            }
        }

        fun finish(code: String, text: String? = null, silent: Boolean = false) {
            if (active !== this) return
            active = null
            main.removeCallbacks(timeout)
            val engine = recognizer
            recognizer = null
            // Invalidate callbacks before cancellation and always attempt destruction.
            try {
                engine?.cancel()
            } catch (_: RuntimeException) {
                // The recognition service may already have disconnected.
            }
            try {
                engine?.destroy()
            } catch (_: RuntimeException) {
                // Never expose provider exceptions or their payloads.
            }
            when {
                probe -> reply.success(if (code in PROBE_CODES) code else "error")
                !listening -> reply.error(code, null, null)
                silent -> return
                text == null -> event("error", "code", code)
                else -> event("final", "text", text)
            }
        }

        private fun event(type: String, key: String, value: String) {
            channel.invokeMethod("event", mapOf("id" to id, "type" to type, key to value))
        }

        private fun transcript(bundle: Bundle?, finalResult: Boolean) {
            if (active !== this || !listening) return
            if (!foreground()) return finish("interrupted")
            if (!hasPermission()) return finish("permissionDenied")
            val text = try {
                bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()?.trim()
            } catch (_: RuntimeException) {
                return finish("error")
            }
            when {
                text.isNullOrEmpty() -> if (finalResult) finish("noMatch")
                text.length > 1024 -> finish("error")
                finalResult -> finish("final", text)
                !stopping -> event("partial", "text", text)
            }
        }

        override fun onResults(results: Bundle?) = transcript(results, true)
        override fun onPartialResults(partialResults: Bundle?) = transcript(partialResults, false)
        override fun onError(error: Int) = finish(errorCode(error))
        override fun onReadyForSpeech(params: Bundle?) = Unit
        override fun onBeginningOfSpeech() = Unit
        override fun onRmsChanged(rmsdB: Float) = Unit
        override fun onBufferReceived(buffer: ByteArray?) = Unit
        override fun onEndOfSpeech() = Unit
        override fun onEvent(eventType: Int, params: Bundle?) = Unit
    }

    internal companion object {
        const val REQUEST_AUDIO = 43218
        const val NOTE_REQUEST_AUDIO = 43219
        val LANGUAGES = setOf("mr-IN", "hi-IN", "en-IN")
        val PROBE_CODES = setOf(
            "available", "unavailable", "modelMissing", "permissionDenied",
            "busy", "timeout", "interrupted",
        )

        fun errorCode(error: Int) = when (error) {
            SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "permissionDenied"
            SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED,
            SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "modelMissing"
            SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "busy"
            SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "timeout"
            SpeechRecognizer.ERROR_NO_MATCH -> "noMatch"
            SpeechRecognizer.ERROR_AUDIO,
            SpeechRecognizer.ERROR_SERVER_DISCONNECTED -> "interrupted"
            SpeechRecognizer.ERROR_NETWORK,
            SpeechRecognizer.ERROR_NETWORK_TIMEOUT,
            SpeechRecognizer.ERROR_CANNOT_CHECK_SUPPORT -> "unavailable"
            else -> "error"
        }
    }
}
