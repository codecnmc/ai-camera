package app.smartphoto.smart_photo_camera

import android.annotation.SuppressLint
import android.content.res.AssetManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import com.k2fsa.sherpa.onnx.*
import java.util.concurrent.Executors

class LocalAsr(private val assets: AssetManager) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var model: OnlineRecognizer? = null
    private var current: Session? = null

    private class Session(val held: Boolean) {
        @Volatile var ending = false
        @Volatile var cancelled = false
    }

    // 模型和流只在同一工作线程访问，避免页面退出与解码同时释放本地对象。
    private fun engine(): OnlineRecognizer {
        model?.let { return it }
        val config = OnlineModelConfig(
            transducer = OnlineTransducerModelConfig(
                encoder = "zhstandard/encoder.int8.onnx",
                decoder = "zhstandard/decoder.onnx",
                joiner = "zhstandard/joiner.int8.onnx",
            ),
            tokens = "zhstandard/tokens.txt",
            modelType = "zipformer2",
            numThreads = 2,
        )
        return OnlineRecognizer(assets, OnlineRecognizerConfig(modelConfig = config)).also { model = it }
    }

    fun listen(held: Boolean, onReady: () -> Unit, onPartial: ((String) -> Unit)?, done: (String?, String?) -> Unit) {
        val session = Session(held)
        current = session
        worker.execute {
            var error: String? = null
            val text = try {
                recognize(session, onReady, onPartial)
            } catch (_: SecurityException) {
                error = "请允许麦克风权限后重试"
                null
            } catch (_: LinkageError) {
                error = "无法加载离线识别引擎"
                null
            } catch (_: Exception) {
                error = "离线识别启动失败，请检查麦克风是否被占用"
                null
            }
            main.post {
                if (session === current) {
                    current = null
                    done(text, error ?: if (text.isNullOrBlank()) "没有听清，请再说一次" else null)
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun recognize(session: Session, onReady: () -> Unit, onPartial: ((String) -> Unit)?): String {
        if (session.cancelled || session.ending) return ""
        val recognizer = engine()
        if (session.cancelled || session.ending) return ""
        val rate = 16000
        val channel = AudioFormat.CHANNEL_IN_MONO
        val format = AudioFormat.ENCODING_PCM_16BIT
        val minBuffer = AudioRecord.getMinBufferSize(rate, channel, format)
        require(minBuffer > 0)
        val mic = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, channel,
            format, maxOf(minBuffer, rate * 6))
        try {
            check(mic.state == AudioRecord.STATE_INITIALIZED)
            mic.startRecording()
            check(mic.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            main.post { if (session === current && !session.ending) onReady() }
            val stream = recognizer.createStream()
            try {
                val buffer = ShortArray(1280)
                var lastText = ""
                var samples = 0
                var tail = 4 // 松开后再接收约 320ms，覆盖麦克风缓冲中的尾字。
                while (!session.cancelled && samples < rate * 18) {
                    val drain = session.ending && tail-- <= 0
                    val n = mic.read(buffer, 0, buffer.size,
                        if (drain) AudioRecord.READ_NON_BLOCKING else AudioRecord.READ_BLOCKING)
                    check(n >= 0)
                    if (n == 0) break
                    samples += n
                    stream.acceptWaveform(FloatArray(n) { buffer[it] / 32768f }, rate)
                    while (!session.cancelled && recognizer.isReady(stream)) recognizer.decode(stream)
                    // 设置页只展示变化的中间文本，最终口令仍以结束解码的结果为准。
                    if (onPartial != null && !session.cancelled) {
                        val text = recognizer.getResult(stream).text.trim()
                        if (text.isNotEmpty() && text != lastText) {
                            lastText = text
                            main.post { if (session === current) onPartial(text) }
                        }
                    }
                    if (!session.held && !session.ending && recognizer.isEndpoint(stream) && (samples >= rate * 6 || recognizer.getResult(stream).text.isNotBlank())) break
                }
                mic.stop()
                if (session.cancelled || samples < 1600) return ""
                stream.acceptWaveform(FloatArray(12800), rate)
                stream.inputFinished()
                while (!session.cancelled && recognizer.isReady(stream)) recognizer.decode(stream)
                return recognizer.getResult(stream).text.trim()
            } finally {
                stream.release()
            }
        } finally {
            mic.release()
        }
    }

    fun endSpeech() { current?.ending = true }

    fun cancel() {
        current?.cancelled = true
        current = null
    }

    fun dispose() {
        cancel()
        worker.execute { model?.release(); model = null }
        worker.shutdown()
    }
}

