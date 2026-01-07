//package nz.co.tuneout.real_time_processor
//
//import android.media.AudioFormat
//import android.media.AudioRecord
//import android.media.AudioTrack
//import android.media.MediaRecorder
//import kotlinx.coroutines.*
//import kotlinx.coroutines.cancel
//import kotlinx.coroutines.isActive
//import kotlinx.coroutines.launch
//import org.pytorch.IValue
//import org.pytorch.Module
//import org.pytorch.Tensor
//import java.nio.FloatBuffer
//
//class AudioProcessorService {
//    private val sampleRate = 16000
//    private val channelConfig = AudioFormat.CHANNEL_IN_MONO
//    private val audioFormat = AudioFormat.ENCODING_PCM_16BIT
//    private val bufferSize = AudioRecord.getMinBufferSize(sampleRate, channelConfig, audioFormat)
//
//    private var audioRecord: AudioRecord? = null
//    private var audioTrack: AudioTrack? = null
//    private var pytorchModule: Module? = null
//    private var processingJob: Job? = null
//    private var isProcessing = false
//
//    private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())
//
//    // Callback for status updates
//    var onStatusChange: ((String) -> Unit)? = null
//    var onError: ((String) -> Unit)? = null
//
//    fun loadModel(modelPath: String): Boolean {
//        return try {
//            pytorchModule = Module.load(modelPath)
//            onStatusChange?.invoke("Model loaded successfully")
//            true
//        } catch (e: Exception) {
//            onError?.invoke("Failed to load model: ${e.message}")
//            false
//        }
//    }
//
//    fun startProcessing() {
//        if (isProcessing) {
//            onStatusChange?.invoke("Already processing")
//            return
//        }
//
//        if (pytorchModule == null) {
//            onError?.invoke("Model not loaded")
//            return
//        }
//
//        try {
//            // Initialize AudioRecord
//            audioRecord = AudioRecord(
//                MediaRecorder.AudioSource.MIC,
//                sampleRate,
//                channelConfig,
//                audioFormat,
//                bufferSize * 2
//            )
//
//            // Initialize AudioTrack for playback
//            val playbackBufferSize = AudioTrack.getMinBufferSize(
//                sampleRate,
//                AudioFormat.CHANNEL_OUT_MONO,
//                audioFormat
//            )
//
//            audioTrack = AudioTrack.Builder()
//                .setAudioFormat(
//                    AudioFormat.Builder()
//                        .setSampleRate(sampleRate)
//                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
//                        .setEncoding(audioFormat)
//                        .build()
//                )
//                .setBufferSizeInBytes(playbackBufferSize * 2)
//                .build()
//
//            audioRecord?.startRecording()
//            audioTrack?.play()
//
//            isProcessing = true
//            onStatusChange?.invoke("Processing started")
//
//            // Start processing loop
//            processingJob = scope.launch {
//                processAudioLoop()
//            }
//
//        } catch (e: Exception) {
//            onError?.invoke("Failed to start processing: ${e.message}")
//            stopProcessing()
//        }
//    }
//
//    private suspend fun processAudioLoop() = withContext(Dispatchers.IO) {
//        val audioBuffer = ShortArray(bufferSize)
//
//        while (isProcessing && isActive) {
//            try {
//                // Read audio from microphone
//                val readSize = audioRecord?.read(audioBuffer, 0, bufferSize) ?: 0
//
//                if (readSize > 0) {
//                    // Convert to float array for PyTorch
//                    val floatBuffer = FloatArray(readSize) { i ->
//                        audioBuffer[i].toFloat() / Short.MAX_VALUE.toFloat()
//                    }
//
//                    // Process with PyTorch model
//                    val processedAudio = processWithModel(floatBuffer)
//
//                    // Convert back to short array
//                    val outputBuffer = ShortArray(processedAudio.size) { i ->
//                        (processedAudio[i] * Short.MAX_VALUE).toInt().coerceIn(
//                            Short.MIN_VALUE.toInt(),
//                            Short.MAX_VALUE.toInt()
//                        ).toShort()
//                    }
//
//                    // Play processed audio
//                    audioTrack?.write(outputBuffer, 0, outputBuffer.size)
//                }
//
//            } catch (e: Exception) {
//                if (isActive) {
//                    onError?.invoke("Processing error: ${e.message}")
//                }
//            }
//        }
//    }
//
//    private fun processWithModel(audioData: FloatArray): FloatArray {
//        return try {
//            // Create input tensor
//            val inputTensor = Tensor.fromBlob(
//                audioData,
//                longArrayOf(1, audioData.size.toLong())
//            )
//
//            // Run inference
//            val outputTensor = pytorchModule?.forward(IValue.from(inputTensor))?.toTensor()
//
//            // Extract output
//            val outputArray = FloatArray(audioData.size)
//            outputTensor?.dataAsFloatArray?.copyInto(outputArray)
//
//            outputArray
//        } catch (e: Exception) {
//            onError?.invoke("Model inference error: ${e.message}")
//            // Return original audio on error
//            audioData
//        }
//    }
//
//    fun stopProcessing() {
//        isProcessing = false
//        processingJob?.cancel()
//
//        try {
//            audioRecord?.stop()
//            audioRecord?.release()
//            audioRecord = null
//
//            audioTrack?.stop()
//            audioTrack?.release()
//            audioTrack = null
//
//            onStatusChange?.invoke("Processing stopped")
//        } catch (e: Exception) {
//            onError?.invoke("Error stopping: ${e.message}")
//        }
//    }
//
//    fun cleanup() {
//        stopProcessing()
//        pytorchModule = null
//        scope.cancel()
//    }
//
//    fun isCurrentlyProcessing(): Boolean = isProcessing
//}