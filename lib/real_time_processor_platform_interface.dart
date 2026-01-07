// import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'real_time_processor_method_channel.dart';

abstract class RealTimeProcessorPlatform extends PlatformInterface {
  /// Constructs a RealTimeProcessorPlatform.
  RealTimeProcessorPlatform() : super(token: _token);

  static final Object _token = Object();

  static RealTimeProcessorPlatform _instance = MethodChannelRealTimeProcessor();

  /// The default instance of [RealTimeProcessorPlatform] to use.
  ///
  /// Defaults to [MethodChannelRealTimeProcessor].
  static RealTimeProcessorPlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [RealTimeProcessorPlatform] when
  /// they register themselves.
  static set instance(RealTimeProcessorPlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
