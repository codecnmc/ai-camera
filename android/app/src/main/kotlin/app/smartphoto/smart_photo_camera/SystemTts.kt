package app.smartphoto.smart_photo_camera

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import java.util.UUID

class SystemTts(context: Context, messenger: BinaryMessenger) {
    private val handler = Handler(Looper.getMainLooper())
    private var engine: TextToSpeech? = null
    private var ready = false
    private var initializing = false
    private var pending: MethodChannel.Result? = null
    private var utteranceId: String? = null
    private val timeout = Runnable { finish("tts_timeout", "系统朗读超时，请检查语音引擎") }
    private val channel = MethodChannel(messenger, "app.smartphoto/tts")

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "speak" -> {
                    val text = call.arguments as? String
                    if (text.isNullOrBlank() || text.length > 500) {
                        result.error("tts_text", "朗读文本无效", null)
                    } else if (pending != null) {
                        result.error("tts_busy", "正在朗读", null)
                    } else {
                        pending = result
                        handler.postDelayed(timeout, 20000)
                        if (ready) speak(text)
                        else if (initializing) finish("tts_busy", "语音引擎正在初始化，请重试")
                        else {
                            initializing = true
                            engine?.shutdown()
                            engine = TextToSpeech(context.applicationContext) { status ->
                                // 回调排入主线程，确保 engine 已完成赋值。
                                handler.post {
                                    initializing = false
                                    ready = status == TextToSpeech.SUCCESS
                                    if (pending != null) {
                                        if (ready) speak(text)
                                        else finish("tts_missing", "系统语音引擎不可用")
                                    }
                                }
                            }
                        }
                    }
                }
                "stop" -> {
                    engine?.stop()
                    finish("tts_cancelled", "朗读已停止")
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun speak(text: String) {
        val tts = engine ?: return finish("tts_missing", "系统语音引擎不可用")
        val voice = tts.voices?.firstOrNull {
            it.locale.language == Locale.CHINESE.language && !it.isNetworkConnectionRequired &&
                !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
        }
        if (voice == null || tts.setVoice(voice) != TextToSpeech.SUCCESS) {
            finish("tts_language", "未安装离线中文语音包")
            return
        }
        val id = UUID.randomUUID().toString()
        utteranceId = id
        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(utteranceId: String?) {}
            override fun onDone(utteranceId: String?) {
                handler.post { if (this@SystemTts.utteranceId == utteranceId) finish() }
            }
            @Deprecated("Required by Android")
            override fun onError(utteranceId: String?) {
                handler.post { if (this@SystemTts.utteranceId == utteranceId) finish("tts_error", "系统朗读失败") }
            }
        })
        if (tts.speak(text, TextToSpeech.QUEUE_FLUSH, null, id) == TextToSpeech.ERROR) {
            finish("tts_error", "无法开始朗读")
        }
    }

    private fun finish(code: String? = null, message: String? = null) {
        handler.removeCallbacks(timeout)
        val result = pending
        pending = null
        utteranceId = null
        if (code == null) result?.success(null) else {
            engine?.stop()
            result?.error(code, message, null)
        }
    }

    fun stop() { engine?.stop(); finish("tts_cancelled", "朗读已停止") }
    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
        engine?.shutdown()
        engine = null
        ready = false
    }
}
