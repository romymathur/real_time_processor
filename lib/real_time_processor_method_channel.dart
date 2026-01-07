import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'real_time_processor_platform_interface.dart';

/// An implementation of [RealTimeProcessorPlatform] that uses method channels.
class MethodChannelRealTimeProcessor extends RealTimeProcessorPlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('real_time_processor');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
