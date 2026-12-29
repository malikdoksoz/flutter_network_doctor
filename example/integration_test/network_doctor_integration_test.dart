import 'package:flutter/foundation.dart';
import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('diagnostics complete through the registered platform plugins', (
    WidgetTester tester,
  ) async {
    final doctor = FlutterNetworkDoctor(
      httpClient: MockClient(
        (http.Request request) async =>
            http.Response('', 204, request: request),
      ),
    );
    addTearDown(doctor.dispose);
    final progress = <NetworkDoctorProgress>[];

    final report = await doctor.diagnose(
      config: NetworkDoctorConfig(
        internetEndpoints: <Uri>[
          Uri.https('integration.example', '/network-doctor-smoke'),
        ],
        timeout: const Duration(seconds: 2),
        overallTimeout: const Duration(seconds: 8),
        includeWifiInfo: false,
        includeDnsProbe: false,
        includeTcpProbe: false,
        includeTlsProbe: false,
        includeIpVersionProbes: false,
      ),
      onProgress: progress.add,
    );

    expect(report.probes.map((probe) => probe.name), contains('platform'));
    expect(report.totalDuration, isNotNull);
    expect(report.totalDuration!, lessThan(const Duration(seconds: 12)));
    expect(report.toJson()['schemaVersion'], 1);
    expect(progress.first.stage, NetworkDoctorProgressStage.starting);
    expect(progress.last.stage, NetworkDoctorProgressStage.completed);

    final platformProbe = report.probes.singleWhere(
      (probe) => probe.name == 'platform',
    );
    if (kIsWeb) {
      expect(platformProbe.status, ProbeStatus.unsupported);
      expect(report.platform, isNull);
      return;
    }
    expect(platformProbe.status, ProbeStatus.success);
    expect(report.platform, isNotNull);

    if (defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.windows) {
      final platform = report.platform!;
      final description = platform.toJson().toString();
      expect(platform.interfaceName, isNotEmpty, reason: description);
      expect(platform.mtu, inInclusiveRange(576, 65535), reason: description);
      expect(platform.supportsIpv4, isTrue, reason: description);
      expect(platform.dnsServers, isNotEmpty, reason: description);
      for (final server in platform.dnsServers) {
        expect(
          () => Uri.parseIPv4Address(server),
          server.contains(':') ? throwsFormatException : returnsNormally,
          reason: description,
        );
      }
      expect(
        platform.routes,
        contains(matches(r'^0\.0\.0\.0/0 -> \d+\.\d+\.\d+\.\d+ \S')),
        reason: description,
      );
    }
  });

  testWidgets('ICMP quality samples reach the loopback interface', (
    WidgetTester tester,
  ) async {
    final doctor = FlutterNetworkDoctor(
      httpClient: MockClient(
        (http.Request request) async =>
            http.Response('', 204, request: request),
      ),
    );
    addTearDown(doctor.dispose);

    for (final host in <String>['127.0.0.1', '::1']) {
      final report = await doctor.diagnose(
        config: NetworkDoctorConfig(
          internetEndpoints: <Uri>[
            Uri.https('integration.example', '/network-doctor-smoke'),
          ],
          includeWifiInfo: false,
          includeDnsProbe: false,
          includeTcpProbe: false,
          includeTlsProbe: false,
          includeIpVersionProbes: false,
          includePlatformInfo: false,
          includeNetworkQualityProbe: true,
          networkQualityMethod: NetworkQualityMeasurementMethod.icmpEcho,
          networkQualityHost: host,
          networkQualitySampleCount: 2,
        ),
      );
      final probe = report.probes.singleWhere(
        (probe) => probe.name == 'networkQuality',
      );
      final description = '$host: ${probe.toJson()}';

      if (kIsWeb) {
        expect(probe.status, ProbeStatus.unsupported, reason: description);
        continue;
      }
      expect(
        report.networkQuality?.method,
        NetworkQualityMeasurementMethod.icmpEcho,
        reason: description,
      );
      final mayBeFiltered =
          // The firewall of a Mac, which simulators share, can be configured
          // to leave every ping unanswered.
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          // Not every machine has an IPv6 loopback address.
          host == '::1';
      if (!mayBeFiltered) {
        expect(probe.status, ProbeStatus.success, reason: description);
      }
    }
  });

  testWidgets('a monitor observes state through the registered plugins', (
    WidgetTester tester,
  ) async {
    final doctor = FlutterNetworkDoctor(
      httpClient: MockClient(
        (http.Request request) async =>
            http.Response('', 204, request: request),
      ),
    );
    addTearDown(doctor.dispose);

    final monitor = doctor.monitor(
      config: NetworkMonitorConfig(
        check: NetworkCheckConfig(
          endpoints: <Uri>[
            Uri.https('integration.example', '/network-doctor-smoke'),
          ],
          timeout: const Duration(seconds: 2),
          overallTimeout: const Duration(seconds: 6),
        ),
        periodicCheckInterval: const Duration(seconds: 1),
        runDeepDiagnosisOnFailure: false,
      ),
    );

    final status = await monitor.start();

    expect(monitor.isRunning, isTrue);
    expect(status, isNotNull);
    expect(status!.hasInternet, isTrue);
    expect(status.health, NetworkHealth.healthy);
    expect(status.toJson()['schemaVersion'], 1);
    expect(monitor.currentStatus, isNotNull);

    // The connectivity stream must survive a stop/start cycle on every
    // platform, including desktop and web.
    await monitor.stop();
    expect(monitor.isRunning, isFalse);
    expect(await monitor.start(), isNotNull);

    await monitor.dispose();
    expect(monitor.isRunning, isFalse);

    // The borrowed doctor stays usable after the monitor is disposed.
    final afterDispose = await doctor.check(
      config: NetworkCheckConfig(
        endpoints: <Uri>[
          Uri.https('integration.example', '/network-doctor-smoke'),
        ],
        timeout: const Duration(seconds: 2),
      ),
    );
    expect(afterDispose.hasInternet, isTrue);
  });
}
