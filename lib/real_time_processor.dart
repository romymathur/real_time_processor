import 'dart:async';
import 'package:flutter/services.dart';

/// Flutter interface for real-time audio ML processing
/// All audio capture, processing, and playback happens in native Kotlin
class AudioMLProcessor {
  static const MethodChannel _channel = MethodChannel('audio_ml_processor');

  /// Load a PyTorch model for audio processing
  ///
  /// [modelPath] can be:
  /// - Asset path: "assets/model.ptl"
  /// - Absolute file path: "/data/user/0/.../model.ptl"
  ///
  /// [inputSize] is the number of audio samples the model expects (e.g., 512, 1024)
  ///
  /// Returns model info if successful
  static Future<ModelInfo> loadModel(String modelPath, {int inputSize = 512}) async {
    try {
      final result = await _channel.invokeMethod('loadModel', {
        'modelPath': modelPath,
        'inputSize': inputSize,
      });

      return ModelInfo(
        loaded: result['loaded'] as bool,
        inputSize: result['inputSize'] as int,
        modelPath: result['modelPath'] as String,
      );
    } on PlatformException catch (e) {
      throw AudioMLException('Failed to load model: ${e.message}', e.code);
    }
  }

  /// Start real-time audio processing
  ///
  /// Audio flow (all in Kotlin):
  /// Microphone → AudioRecord → Model Inference → AudioTrack → Speaker
  ///
  /// Returns true if processing started successfully
  static Future<bool> startProcessing() async {
    try {
      return await _channel.invokeMethod('startProcessing');
    } on PlatformException catch (e) {
      throw AudioMLException('Failed to start processing: ${e.message}', e.code);
    }
  }

  /// Stop audio processing
  static Future<bool> stopProcessing() async {
    try {
      return await _channel.invokeMethod('stopProcessing');
    } on PlatformException catch (e) {
      throw AudioMLException('Failed to stop processing: ${e.message}', e.code);
    }
  }

  /// Check if audio processing is currently running
  static Future<bool> isProcessing() async {
    return await _channel.invokeMethod('isProcessing');
  }

  /// Check if microphone permission is granted
  static Future<bool> hasPermission() async {
    return await _channel.invokeMethod('hasPermission');
  }

  /// Request microphone permission
  static Future<bool> requestPermission() async {
    return await _channel.invokeMethod('requestPermission');
  }

  /// Get processing statistics
  static Future<ProcessingStats> getStats() async {
    try {
      final result = await _channel.invokeMethod('getStats');
      return ProcessingStats.fromMap(result);
    } on PlatformException catch (e) {
      throw AudioMLException('Failed to get stats: ${e.message}', e.code);
    }
  }

  /// Enable or disable audio playback (output to speaker)
  ///
  /// When disabled, model still processes audio but doesn't play it back
  /// Useful for silent inference or when you only need the side effects
  static Future<bool> setPlaybackEnabled(bool enabled) async {
    try {
      return await _channel.invokeMethod('setPlaybackEnabled', {
        'enabled': enabled,
      });
    } on PlatformException catch (e) {
      throw AudioMLException('Failed to set playback: ${e.message}', e.code);
    }
  }

  /// Change the model input size
  /// Must be called before startProcessing()
  static Future<bool> setModelInputSize(int size) async {
    try {
      return await _channel.invokeMethod('setModelInputSize', {
        'size': size,
      });
    } on PlatformException catch (e) {
      throw AudioMLException('Failed to set input size: ${e.message}', e.code);
    }
  }
}

/// Information about the loaded model
class ModelInfo {
  final bool loaded;
  final int inputSize;
  final String modelPath;

  ModelInfo({
    required this.loaded,
    required this.inputSize,
    required this.modelPath,
  });

  @override
  String toString() {
    return 'ModelInfo(loaded: $loaded, inputSize: $inputSize, path: $modelPath)';
  }
}

/// Real-time processing statistics
class ProcessingStats {
  final int processedFrames;
  final int droppedFrames;
  final double averageInferenceTimeMs;
  final bool isProcessing;
  final bool modelLoaded;
  final int sampleRate;
  final int modelInputSize;

  ProcessingStats({
    required this.processedFrames,
    required this.droppedFrames,
    required this.averageInferenceTimeMs,
    required this.isProcessing,
    required this.modelLoaded,
    required this.sampleRate,
    required this.modelInputSize,
  });

  factory ProcessingStats.fromMap(Map<dynamic, dynamic> map) {
    return ProcessingStats(
      processedFrames: map['processedFrames'] as int,
      droppedFrames: map['droppedFrames'] as int,
      averageInferenceTimeMs: (map['averageInferenceTimeMs'] as num).toDouble(),
      isProcessing: map['isProcessing'] as bool,
      modelLoaded: map['modelLoaded'] as bool,
      sampleRate: map['sampleRate'] as int,
      modelInputSize: map['modelInputSize'] as int,
    );
  }

  double get dropRate {
    if (processedFrames == 0) return 0.0;
    return droppedFrames / (processedFrames + droppedFrames);
  }

  bool get isRealtime {
    // Check if inference is fast enough for real-time processing
    // At 16kHz with 512 samples, each frame is 32ms
    final frameTimeMs = (modelInputSize / sampleRate) * 1000;
    return averageInferenceTimeMs < frameTimeMs;
  }

  @override
  String toString() {
    return 'ProcessingStats(\n'
        '  processedFrames: $processedFrames,\n'
        '  droppedFrames: $droppedFrames,\n'
        '  dropRate: ${(dropRate * 100).toStringAsFixed(2)}%,\n'
        '  avgInferenceTime: ${averageInferenceTimeMs.toStringAsFixed(2)}ms,\n'
        '  isRealtime: $isRealtime,\n'
        '  sampleRate: $sampleRate Hz,\n'
        '  modelInputSize: $modelInputSize samples\n'
        ')';
  }
}

/// Exception thrown by AudioMLProcessor
class AudioMLException implements Exception {
  final String message;
  final String? code;

  AudioMLException(this.message, [this.code]);

  @override
  String toString() {
    return 'AudioMLException: $message${code != null ? ' (Code: $code)' : ''}';
  }
}