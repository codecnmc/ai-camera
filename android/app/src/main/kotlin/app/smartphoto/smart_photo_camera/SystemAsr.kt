package app.smartphoto.smart_photo_camera

import android.Manifest
import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.provider.Settings
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

class SystemAsr(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "app.smartphoto/asr")
    private val handler = Handler(Looper.getMainLooper())
    private var recognizer: SpeechRecognizer? = null
    private var pending: MethodChannel.Result? = null
    private val local = LocalAsr(activity.assets)
    private var useLocal = false
    private var held = false
    private var preview = false
    private var recording = false
    private var offline = true
    private var finishing = false
    private val timeout = Runnable {
        finish(error = if (offline) "离线识别超时，请重试" else "系统识别超时，请检查语音服务的联网权限或切换网络")
    }

    private fun hasOffline() = Build.VERSION.SDK_INT >= 31 && SpeechRecognizer.isOnDeviceRecognitionAvailable(activity)

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "capabilities" -> result.success(mapOf(
                    "available" to SpeechRecognizer.isRecognitionAvailable(activity),
                    "offline" to hasOffline(),
                ))
                "listen", "listenLocal" -> {
                    if (pending != null) result.error("asr_busy", "正在识别，请稍候", null)
                    else {
                        useLocal = call.method == "listenLocal"
                        held = useLocal && call.arguments == true
                        preview = useLocal && call.arguments == "preview"
                        offline = useLocal || call.arguments != false
                        when {
                            offline && !useLocal && !hasOffline() -> result.error("asr_offline", "系统没有提供可确认的离线识别能力", null)
                            !offline && !SpeechRecognizer.isRecognitionAvailable(activity) -> result.error("asr_missing", "系统未安装语音识别服务", null)
                            else -> {
                                finishing = false
                                pending = result
                                if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                                    activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), PERMISSION)
                                } else start()
                            }
                        }
                    }
                }
                "endSpeech" -> {
                    // 厂商服务可能已经收音但未发送 ready 回调。仅在权限仍待确认时取消。
                    if (pending != null && !finishing) {
                        finishing = true
                        if (useLocal && recording) local.endSpeech()
                        else if (recognizer == null) finish(error = "请允许麦克风权限后重新按住说话")
                        else try {
                            recognizer?.stopListening()
                            handler.removeCallbacks(timeout)
                            handler.postDelayed(timeout, 12000)
                        } catch (_: Exception) { finish(error = "识别服务已断开，请重试") }
                    }
                    result.success(null)
                }
                "stop" -> { stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    fun onPermissionResult(requestCode: Int, granted: Boolean): Boolean {
        if (requestCode != PERMISSION) return false
        if (pending != null) {
            if (granted) start() else finish(error = "麦克风权限被拒绝，请允许后重试")
        }
        return true
    }

    private fun start() {
        if (useLocal) {
            recording = true
            handler.postDelayed(timeout, 23000)
            val partial: ((String) -> Unit)? = if (preview) {
                { text -> channel.invokeMethod("partial", text) }
            } else null
            local.listen(held, { channel.invokeMethod("ready", null) }, partial) { text, error -> finish(text, error) }
            return
        }
        try {
            recognizer = if (offline && Build.VERSION.SDK_INT >= 31) {
                SpeechRecognizer.createOnDeviceSpeechRecognizer(activity)
            } else {
                // 使用系统当前选中的服务，兼容厂商自带识别器。
                val selected = Settings.Secure.getString(activity.contentResolver, "voice_recognition_service")
                    ?.let { ComponentName.unflattenFromString(it) }
                if (selected == null) SpeechRecognizer.createSpeechRecognizer(activity)
                else SpeechRecognizer.createSpeechRecognizer(activity, selected)
            }
            val session = recognizer
            recognizer!!.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {
                    if (session === recognizer) finishing = true
                }
                override fun onPartialResults(partialResults: Bundle?) {}
                override fun onEvent(eventType: Int, params: Bundle?) {}
                override fun onResults(results: Bundle?) {
                    if (session !== recognizer) return
                    val text = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                    if (text.isNullOrBlank()) finish(error = "没有识别到文字，请重试") else finish(text = text)
                }
                override fun onError(error: Int) {
                    if (session !== recognizer) return
                    val message = when (error) {
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "没有麦克风权限，请允许后重试"
                        SpeechRecognizer.ERROR_NO_MATCH, SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "没有听清，请靠近手机再说一次"
                        SpeechRecognizer.ERROR_LANGUAGE_NOT_SUPPORTED, SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE -> "系统中文识别模型不可用"
                        SpeechRecognizer.ERROR_NETWORK, SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "系统识别服务需要网络或网络不可用"
                        SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "系统识别正忙，请稍后重试"
                        SpeechRecognizer.ERROR_SERVER_DISCONNECTED, SpeechRecognizer.ERROR_CLIENT -> "系统识别服务已断开，请重新按住说话"
                        else -> "系统识别失败（$error），请重试"
                    }
                    finish(error = message)
                }
            })
            handler.postDelayed(timeout, 20000)
            recognizer!!.startListening(Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE, "zh-CN")
                putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
                putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                // 系统服务可忽略此偏好，严格离线入口仍使用端侧识别器。
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
            })
        } catch (_: Exception) { finish(error = "无法启动系统识别，请检查系统语音服务") }
    }

    private fun finish(text: String? = null, error: String? = null) {
        handler.removeCallbacks(timeout)
        val result = pending
        pending = null
        recording = false
        local.cancel()
        // 先断开旧会话，避免迟到的回调结束下一次识别。
        val previous = recognizer
        recognizer = null
        // destroy 已释放识别会话，结果回调后再次 cancel 会向已断开的服务发指令。
        previous?.destroy()
        if (error == null) result?.success(text) else result?.error("asr_error", error, null)
    }

    fun stop() { finish(error = "识别已停止") }
    fun onPause() {
        if (recognizer != null || recording) finish(error = "录音被系统中断，请返回页面重试")
    }
    fun dispose() { stop(); local.dispose(); channel.setMethodCallHandler(null) }
    companion object { const val PERMISSION = 4530 }
}
