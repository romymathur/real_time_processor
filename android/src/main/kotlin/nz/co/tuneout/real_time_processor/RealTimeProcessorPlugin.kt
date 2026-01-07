package nz.co.tuneout.real_time_processor

import android.Manifest
import android.media.*

import android.content.Context
import androidx.core.content.ContextCompat
import android.content.pm.PackageManager
import android.os.Build
import androidx.annotation.RequiresPermission
import androidx.core.app.ActivityCompat
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import kotlinx.coroutines.*
import org.pytorch.Module
import org.pytorch.Tensor
import org.pytorch.IValue

/** RealTimeProcessorPlugin */
class RealTimeProcessorPlugin :
    FlutterPlugin,
    MethodCallHandler, ActivityAware, PluginRegistry.RequestPermissionsResultListener{
    // The MethodChannel that will the communication between Flutter and native Android
    //
    // This local reference serves to register the plugin with the Flutter Engine and unregister it
    // when the Flutter Engine is detached from the Activity
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activityBinding: ActivityPluginBinding? = null

    // ML Model
    private var model: Module? = null
    private var modelInputSize = 512
    private var modelLoaded = false

    // Processing state
    private var isProcessing = false
    private var processingJob: Job? = null
    private val scope = CoroutineScope(Dispatchers.Default + SupervisorJob())

    // Audio components
    private var audioRecord: AudioRecord? = null
    private var audioTrack: AudioTrack? = null

    // Audio configuration
    private val sampleRate = 16000
    private val channelConfig = AudioFormat.CHANNEL_IN_MONO
    private val audioFormat = AudioFormat.ENCODING_PCM_16BIT
    private val recordBufferSize = AudioRecord.getMinBufferSize(sampleRate, channelConfig, audioFormat) * 2

    private val playbackChannelConfig = AudioFormat.CHANNEL_OUT_MONO
    private val playbackBufferSize = AudioTrack.getMinBufferSize(
        sampleRate,
        playbackChannelConfig,
        audioFormat
    ) * 2

    // Statistics
    private var processedFrames = 0L
    private var totalInferenceTime = 0L
    private var droppedFrames = 0L
    private var playbackEnabled = true


    override fun onAttachedToEngine(flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "audio_ml_processor")
        channel.setMethodCallHandler(this)
        context = flutterPluginBinding.applicationContext
    }

    @RequiresPermission(Manifest.permission.RECORD_AUDIO)
    override fun onMethodCall(
        call: MethodCall,
        result: Result
    ) {
        when (call.method) {
            "getPlatformVersion" -> {
                    result.success("Android ${Build.VERSION.RELEASE}}")
            }
            "checkPermissions" -> {
                result.success(checkPermission())
            }

            "loadModel" -> {
                val modelPath = call.argument<String>("modelPath")
                val inputSize = call.argument<Int>("inputSize")
                if (modelPath != null) {
                    loadModel(modelPath, inputSize ?: modelInputSize, result)
                } else {
                    result.error("INVALID_ARGS", "Model path required", null)
                }
            }

            "startProcessing" -> {
                if (checkPermission()) {
                    startProcessing(result)
                } else {
                    result.error("PERMISSION_DENIED", "Microphone permission not granted", null)
                }
            }
            "stopProcessing" -> stopProcessing(result)
            "isProcessing" -> result.success(isProcessing)
            "hasPermission" -> result.success(checkPermission())
            "requestPermission" -> requestPermission(result)
            "getStats" -> getStats(result)
            "setPlaybackEnabled" -> {
                val enabled = call.argument<Boolean>("enabled") ?: true
                playbackEnabled = enabled
                result.success(true)
            }
            "setModelInputSize" -> {
                val size = call.argument<Int>("size")
                if (size != null && size > 0) {
                    modelInputSize = size
                    result.success(true)
                } else {
                    result.error("INVALID_SIZE", "Invalid input size", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }
    private fun checkPermission(): Boolean {
        val activity = activityBinding?.activity ?: return false
        return ActivityCompat.checkSelfPermission(
            activity,
            Manifest.permission.RECORD_AUDIO
        ) == PackageManager.PERMISSION_GRANTED
    }
    private fun requestPermission(result: Result) {
        val activity = activityBinding?.activity
        if (activity == null) {
            result.error("NO_ACTIVITY", "Activity not available", null)
            return
        }

        ActivityCompat.requestPermissions(
            activity,
            arrayOf(Manifest.permission.RECORD_AUDIO),
            PERMISSION_REQUEST_CODE
        )
        pendingResult = result
    }
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode == PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingResult?.success(granted)
            pendingResult = null
            return true
        }
        return false
    }

    @RequiresPermission(Manifest.permission.RECORD_AUDIO)
    private fun startProcessing(result: Result) {
        if (isProcessing) {
            result.error("ALREADY_PROCESSING", "Audio processing already running", null)
            return
        }

        if (!modelLoaded) {
            result.error("MODEL_NOT_LOADED", "Model must be loaded before processing", null)
            return
        }

        try {
            audioRecord = AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                sampleRate,
                channelConfig,
                audioFormat,
                recordBufferSize
            )

            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) {
                result.error("INIT_FAILED", "AudioRecord initialization failed", null)
                return
            }

            if (playbackEnabled) {
                audioTrack = AudioTrack.Builder()
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    .setAudioFormat(
                        AudioFormat.Builder()
                            .setEncoding(audioFormat)
                            .setSampleRate(sampleRate)
                            .setChannelMask(playbackChannelConfig)
                            .build()
                    )
                    .setBufferSizeInBytes(playbackBufferSize)
                    .setTransferMode(AudioTrack.MODE_STREAM)
                    .build()

                audioTrack?.play()
            }

            audioRecord?.startRecording()
            isProcessing = true

            processedFrames = 0
            totalInferenceTime = 0
            droppedFrames = 0

            processingJob = scope.launch {
                processAudioLoop()
            }

            result.success(true)
        } catch (e: Exception) {
            result.error("START_FAILED", "Failed to start processing: ${e.message}", null)
        }
    }
    private suspend fun processAudioLoop() {
        val inputBuffer = ShortArray(modelInputSize)
        val audioBuffer = ShortArray(recordBufferSize / 2)
        var bufferPosition = 0

        while (isProcessing && audioRecord != null) {
            val readSize = audioRecord?.read(audioBuffer, 0, audioBuffer.size) ?: 0

            if (readSize > 0) {
                var i = 0
                while (i < readSize && bufferPosition < modelInputSize) {
                    inputBuffer[bufferPosition] = audioBuffer[i]
                    bufferPosition++
                    i++
                }

                if (bufferPosition >= modelInputSize) {
                    try {
                        val startTime = System.nanoTime()
                        val outputAudio = processWithModel(inputBuffer)
                        val inferenceTime = (System.nanoTime() - startTime) / 1_000_000

                        totalInferenceTime += inferenceTime
                        processedFrames++

                        if (playbackEnabled && audioTrack != null && outputAudio != null) {
                            val written = audioTrack?.write(outputAudio, 0, outputAudio.size) ?: 0
                            if (written < 0) {
                                droppedFrames++
                            }
                        }

                        val overlap = modelInputSize / 2
                        System.arraycopy(inputBuffer, modelInputSize - overlap, inputBuffer, 0, overlap)
                        bufferPosition = overlap

                    } catch (_: Exception) {
                        if (playbackEnabled && audioTrack != null) {
                            audioTrack?.write(inputBuffer, 0, inputBuffer.size)
                        }
                        droppedFrames++
                    }
                }
            } else if (readSize < 0) {
                droppedFrames++
            }

            yield()
        }
    }
    private fun processWithModel(audioInput: ShortArray): ShortArray? {
        try {
            // Convert to float array normalized to [-1, 1]
            val floatInput = FloatArray(audioInput.size) { i ->
                audioInput[i].toFloat() / 32768.0f
            }

            // Create tensor [1, samples]
            val inputTensor = Tensor.fromBlob(
                floatInput,
                longArrayOf(1, floatInput.size.toLong())
            )

            // Run inference
            val outputTensor = model?.forward(IValue.from(inputTensor))?.toTensor()

            // Convert back to short array
            if (outputTensor != null) {
                val outputFloats = outputTensor.dataAsFloatArray
                return ShortArray(outputFloats.size) { i ->
                    (outputFloats[i] * 32767.0f).toInt().coerceIn(-32768, 32767).toShort()
                }
            }

            return null
        } catch (_: Exception) {
            return audioInput
        }
    }
    private fun loadModel(modelPath: String, inputSize: Int, result: Result) {
        scope.launch {
            try {
                val modelFile = if (modelPath.startsWith("/")) {
                    File(modelPath)
                } else {
                    // Load from assets
                    println("The downloaded file will be stored in ${context.filesDir}")
                    val assetFile = File(context.filesDir, "model.ptl")
                    context.assets.open(modelPath).use { input ->
                        assetFile.outputStream().use { output ->
                            input.copyTo(output)
                        }
                    }
                    assetFile
                }

                if (!modelFile.exists()) {
                    withContext(Dispatchers.Main) {
                        result.error("MODEL_NOT_FOUND", "Model file not found: $modelPath", null)
                    }
                    return@launch
                }

                // Load PyTorch Mobile model
                model = Module.load(modelFile.absolutePath)
                modelInputSize = inputSize
                modelLoaded = true

                withContext(Dispatchers.Main) {
                    result.success(mapOf(
                        "loaded" to true,
                        "inputSize" to modelInputSize,
                        "modelPath" to modelFile.absolutePath
                    ))
                }
            } catch (e: Exception) {
                withContext(Dispatchers.Main) {
                    result.error("LOAD_FAILED", "Failed to load model: ${e.message}", null)
                }
            }
        }
    }
    private fun stopProcessing(result: Result) {
        isProcessing = false
        processingJob?.cancel()

        try {
            audioRecord?.stop()
            audioRecord?.release()
            audioRecord = null

            audioTrack?.stop()
            audioTrack?.release()
            audioTrack = null

            result.success(true)
        } catch (e: Exception) {
            result.error("STOP_FAILED", "Failed to stop processing: ${e.message}", null)
        }
    }
    private fun getStats(result: Result) {
        val avgInferenceTime = if (processedFrames > 0) {
            totalInferenceTime.toDouble() / processedFrames
        } else {
            0.0
        }

        result.success(mapOf(
            "processedFrames" to processedFrames,
            "droppedFrames" to droppedFrames,
            "averageInferenceTimeMs" to avgInferenceTime,
            "isProcessing" to isProcessing,
            "modelLoaded" to modelLoaded,
            "sampleRate" to sampleRate,
            "modelInputSize" to modelInputSize
        ))
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }
    override fun onDetachedFromActivityForConfigChanges() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
    }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }
    override fun onDetachedFromActivity() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
    }
    companion object {
        private const val PERMISSION_REQUEST_CODE = 2001
        private var pendingResult: Result? = null
    }
}
