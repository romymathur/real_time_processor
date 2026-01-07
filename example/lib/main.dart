import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:real_time_processor/real_time_processor.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Audio ML Processor',
      theme: ThemeData(
        primarySwatch: Colors.purple,
        useMaterial3: true,
      ),
      home: const AudioMLDemo(),
    );
  }
}

class AudioMLDemo extends StatefulWidget {
  const AudioMLDemo({Key? key}) : super(key: key);

  @override
  State<AudioMLDemo> createState() => _AudioMLDemoState();
}

class _AudioMLDemoState extends State<AudioMLDemo> {
  bool _isProcessing = false;
  bool _hasPermission = false;
  bool _modelLoaded = false;
  bool _playbackEnabled = true;

  ModelInfo? _modelInfo;
  ProcessingStats? _stats;
  Timer? _statsTimer;

  final String _modelPath = 'assets/audio_model.ptl';  // Change to your model
  final int _inputSize = 512;  // Change based on your model

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  @override
  void dispose() {
    _statsTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkPermission() async {
    final hasPermission = await AudioMLProcessor.hasPermission();
    setState(() {
      _hasPermission = hasPermission;
    });
  }

  Future<void> _requestPermission() async {
    try {
      final granted = await AudioMLProcessor.requestPermission();
      setState(() {
        _hasPermission = granted;
      });

      if (!granted) {
        _showMessage('Microphone permission denied', isError: true);
      }
    } catch (e) {
      _showMessage('Error requesting permission: $e', isError: true);
    }
  }

  Future<void> _loadModel() async {
    try {
      _showMessage('Loading model...');

      final modelInfo = await AudioMLProcessor.loadModel(
        _modelPath,
        inputSize: _inputSize,
      );

      setState(() {
        _modelInfo = modelInfo;
        _modelLoaded = modelInfo.loaded;
      });

      _showMessage('Model loaded successfully!');
    } catch (e) {
      _showMessage('Failed to load model: $e', isError: true);
    }
  }

  Future<void> _startProcessing() async {
    if (!_hasPermission) {
      await _requestPermission();
      if (!_hasPermission) return;
    }

    if (!_modelLoaded) {
      _showMessage('Please load model first', isError: true);
      return;
    }

    try {
      await AudioMLProcessor.startProcessing();

      setState(() {
        _isProcessing = true;
      });

      // Start polling for statistics
      _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        _updateStats();
      });

      _showMessage('Real-time processing started');
    } catch (e) {
      _showMessage('Failed to start processing: $e', isError: true);
    }
  }

  Future<void> _stopProcessing() async {
    try {
      _statsTimer?.cancel();

      await AudioMLProcessor.stopProcessing();

      setState(() {
        _isProcessing = false;
      });

      // Get final stats
      await _updateStats();

      _showMessage('Processing stopped');
    } catch (e) {
      _showMessage('Failed to stop processing: $e', isError: true);
    }
  }

  Future<void> _updateStats() async {
    try {
      final stats = await AudioMLProcessor.getStats();
      setState(() {
        _stats = stats;
      });
    } catch (e) {
      // Silently fail stats update
    }
  }

  Future<void> _togglePlayback() async {
    try {
      final newState = !_playbackEnabled;
      await AudioMLProcessor.setPlaybackEnabled(newState);
      setState(() {
        _playbackEnabled = newState;
      });
      _showMessage(newState ? 'Playback enabled' : 'Playback disabled');
    } catch (e) {
      _showMessage('Failed to toggle playback: $e', isError: true);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Audio ML Processor'),
        elevation: 2,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Permission Card
            _buildPermissionCard(),
            const SizedBox(height: 16),

            // Model Status Card
            _buildModelCard(),
            const SizedBox(height: 16),

            // Processing Control Card
            _buildControlCard(),
            const SizedBox(height: 16),

            // Statistics Card
            if (_stats != null) ...[
              _buildStatsCard(),
              const SizedBox(height: 16),
            ],

            // Info Card
            _buildInfoCard(),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _hasPermission ? Icons.check_circle : Icons.warning,
                  color: _hasPermission ? Colors.green : Colors.orange,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    _hasPermission
                        ? 'Microphone permission granted'
                        : 'Microphone permission required',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!_hasPermission)
                  ElevatedButton(
                    onPressed: _requestPermission,
                    child: const Text('Grant'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelCard() {
    return Card(
      color: _modelLoaded ? Colors.green.shade50 : null,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _modelLoaded ? Icons.cloud_done : Icons.cloud_upload,
                  color: _modelLoaded ? Colors.green : Colors.grey,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'PyTorch Model',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!_modelLoaded)
                  ElevatedButton(
                    onPressed: _hasPermission ? _loadModel : null,
                    child: const Text('Load Model'),
                  ),
              ],
            ),
            if (_modelInfo != null) ...[
              const SizedBox(height: 12),
              Text('Input Size: ${_modelInfo!.inputSize} samples'),
              Text('Sample Rate: 16kHz'),
              const SizedBox(height: 8),
              Text(
                'Path: ${_modelInfo!.modelPath}',
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey.shade600,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildControlCard() {
    return Card(
      color: _isProcessing ? Colors.purple.shade50 : null,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          children: [
            Icon(
              _isProcessing ? Icons.graphic_eq : Icons.stop_circle_outlined,
              size: 64,
              color: _isProcessing ? Colors.purple : Colors.grey,
            ),
            const SizedBox(height: 16),
            Text(
              _isProcessing ? 'Processing Audio...' : 'Ready',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _modelLoaded && !_isProcessing
                      ? _startProcessing
                      : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    foregroundColor: Colors.white,
                  ),
                ),
                const SizedBox(width: 16),
                ElevatedButton.icon(
                  onPressed: _isProcessing ? _stopProcessing : null,
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    foregroundColor: Colors.white,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              title: const Text('Enable Playback'),
              subtitle: const Text('Output processed audio to speaker'),
              value: _playbackEnabled,
              onChanged: _isProcessing ? null : (value) => _togglePlayback(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatsCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Performance Statistics',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            _buildStatRow(
              'Processed Frames',
              '${_stats!.processedFrames}',
              Icons.check_circle,
              Colors.green,
            ),
            _buildStatRow(
              'Dropped Frames',
              '${_stats!.droppedFrames} (${(_stats!.dropRate * 100).toStringAsFixed(1)}%)',
              Icons.error,
              _stats!.droppedFrames > 0 ? Colors.red : Colors.grey,
            ),
            _buildStatRow(
              'Avg Inference Time',
              '${_stats!.averageInferenceTimeMs.toStringAsFixed(2)} ms',
              Icons.speed,
              _stats!.isRealtime ? Colors.green : Colors.orange,
            ),
            _buildStatRow(
              'Real-time Capable',
              _stats!.isRealtime ? 'Yes' : 'No',
              Icons.timer,
              _stats!.isRealtime ? Colors.green : Colors.red,
            ),
            const Divider(height: 24),
            Text(
              'Frame Duration: ${((_stats!.modelInputSize / _stats!.sampleRate) * 1000).toStringAsFixed(1)} ms',
              style: TextStyle(color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatRow(String label, String value, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInfoCard() {
    return Card(
      color: Colors.blue.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.info_outline, color: Colors.blue.shade700),
                const SizedBox(width: 12),
                const Text(
                  'How It Works',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              '🎤 Audio capture, ML processing, and playback all happen in native Kotlin code for maximum performance.',
            ),
            const SizedBox(height: 8),
            const Text(
              '⚡ Zero Flutter bridge overhead during processing - only control commands go through the platform channel.',
            ),
            const SizedBox(height: 8),
            const Text(
              '🧠 Uses ExecuTorch for optimized on-device PyTorch inference with hardware acceleration.',
            ),
          ],
        ),
      ),
    );
  }
}