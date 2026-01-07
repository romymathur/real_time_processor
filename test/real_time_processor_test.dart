import 'package:flutter_test/flutter_test.dart';
import 'package:real_time_processor/real_time_processor.dart';
import 'package:real_time_processor/real_time_processor_platform_interface.dart';
import 'package:real_time_processor/real_time_processor_method_channel.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class MockRealTimeProcessorPlatform
    with MockPlatformInterfaceMixin
    implements RealTimeProcessorPlatform {

  @override
  Future<String?> getPlatformVersion() => Future.value('42');
}

void main() {
  final RealTimeProcessorPlatform initialPlatform = RealTimeProcessorPlatform.instance;

  test('$MethodChannelRealTimeProcessor is the default instance', () {
    expect(initialPlatform, isInstanceOf<MethodChannelRealTimeProcessor>());
  });

  test('getPlatformVersion', () async {
    RealTimeProcessor realTimeProcessorPlugin = RealTimeProcessor();
    MockRealTimeProcessorPlatform fakePlatform = MockRealTimeProcessorPlatform();
    RealTimeProcessorPlatform.instance = fakePlatform;

    expect(await realTimeProcessorPlugin.getPlatformVersion(), '42');
  });
}
