import 'dart:convert';

import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_test/flutter_test.dart';

NetworkDoctorReport buildReport() => NetworkDoctorReport(
  generatedAt: DateTime.utc(2026, 12, 29, 12, 30),
  transports: const <NetworkTransport>[
    NetworkTransport.wifi,
    NetworkTransport.vpn,
  ],
  hasInternet: true,
  health: NetworkHealth.degraded,
  probes: const <NetworkProbeResult>[
    NetworkProbeResult(
      name: 'http:probe.example',
      status: ProbeStatus.success,
      duration: Duration(milliseconds: 12),
      message: 'HTTP endpoint reachable.',
      metadata: <String, Object?>{
        'uri': 'https://probe.example',
        'statusCode': 204,
      },
    ),
    NetworkProbeResult(
      name: 'dns',
      status: ProbeStatus.failure,
      errorCode: NetworkProbeErrorCode.dnsLookup,
    ),
  ],
  ipv4Available: true,
  ipv6Available: false,
  totalDuration: const Duration(milliseconds: 40),
  wifi: const WifiNetworkInfo(
    ssid: 'Office Wi-Fi',
    bssid: 'aa:bb:cc:dd:ee:ff',
    ipv4: '192.168.1.20',
    ipv6: 'fe80::1',
    subnetMask: '255.255.255.0',
    broadcast: '192.168.1.255',
    gateway: '192.168.1.1',
  ),
  platform: const PlatformNetworkInfo(
    dnsServers: <String>['192.168.1.1'],
    routes: <String>['0.0.0.0/0 -> 192.168.1.1 wlan0'],
    interfaceName: 'wlan0',
    mtu: 1500,
    proxy: 'proxy.example:8080',
    privateDnsServerName: 'dns.example',
    isMetered: false,
    isExpensive: true,
    isConstrained: false,
    isValidated: true,
    captivePortalDetected: false,
    supportsIpv4: true,
    supportsIpv6: false,
    supportsDns: true,
    pathStatus: NetworkPathStatus.satisfied,
    localNetworkPermission: LocalNetworkPermissionStatus.granted,
  ),
  gatewayReachability: GatewayReachabilityResult(
    address: '192.168.1.1',
    testedPorts: const <int>[53, 443],
    reachability: GatewayReachability.reachable,
    duration: const Duration(milliseconds: 8),
  ),
  networkQuality: NetworkQualityResult(
    method: NetworkQualityMeasurementMethod.icmpEcho,
    targetHost: '1.1.1.1',
    targetPort: 0,
    sampleCount: 3,
    successfulSamples: 2,
    failedSamples: 1,
    packetLossPercent: 100 / 3,
    samplesMs: const <double?>[10, null, 12.5],
    minimumLatencyMs: 10,
    averageLatencyMs: 11.25,
    p95LatencyMs: 12.5,
    maximumLatencyMs: 12.5,
    jitterMs: 2.5,
  ),
  captivePortalSuspected: true,
);

Map<String, Object?> decode(Object? json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  test('a report survives a round trip through JSON', () {
    final json = decode(buildReport().toJson());
    final restored = NetworkDoctorReport.fromJson(json);

    // Every field is part of the JSON, so equal JSON means nothing was lost.
    expect(decode(restored.toJson()), json);
    expect(restored.health, NetworkHealth.degraded);
    expect(restored.generatedAt, DateTime.utc(2026, 12, 29, 12, 30));
    expect(restored.totalDuration, const Duration(milliseconds: 40));
    expect(restored.probes.last.errorCode, NetworkProbeErrorCode.dnsLookup);
    expect(restored.probes.last.duration, isNull);
    expect(restored.networkQuality?.samplesMs, <double?>[10, null, 12.5]);
  });

  test('a redacted report can be restored', () {
    final json = decode(
      buildReport().toJson(
        redactWifiIdentifiers: true,
        redactNetworkAddresses: true,
      ),
    );
    final restored = NetworkDoctorReport.fromJson(json);

    expect(decode(restored.toJson()), json);
    expect(restored.wifi?.ssid, '<redacted>');
    expect(restored.hasInternet, isTrue);
  });

  test('a report without optional sections can be restored', () {
    final json = decode(
      NetworkDoctorReport(
        generatedAt: DateTime.utc(2026),
        transports: const <NetworkTransport>[],
        hasInternet: false,
        health: NetworkHealth.offline,
        probes: const <NetworkProbeResult>[],
        ipv4Available: false,
        ipv6Available: false,
      ).toJson(),
    );
    final restored = NetworkDoctorReport.fromJson(json);

    expect(decode(restored.toJson()), json);
    expect(restored.wifi, isNull);
    expect(restored.networkQuality, isNull);
  });

  test('a status survives a round trip through JSON', () {
    final json = decode(NetworkStatus.fromReport(buildReport()).toJson());
    final restored = NetworkStatus.fromJson(json);

    expect(decode(restored.toJson()), json);
    expect(restored.captivePortalSuspected, isTrue);
  });

  test('a speed result survives a round trip through JSON', () {
    final json = decode(
      NetworkSpeedResult(
        measuredAt: DateTime.utc(2026, 12, 29),
        download: const NetworkTransferResult(
          status: ProbeStatus.success,
          bytes: 1000000,
          duration: Duration(milliseconds: 160),
        ),
        upload: const NetworkTransferResult(
          status: ProbeStatus.failure,
          bytes: 0,
          duration: Duration.zero,
          message: 'The connection failed.',
          errorCode: NetworkProbeErrorCode.connection,
        ),
      ).toJson(),
    );
    final restored = NetworkSpeedResult.fromJson(json);

    expect(decode(restored.toJson()), json);
    expect(restored.download?.megabitsPerSecond, 50);
    expect(restored.upload?.megabitsPerSecond, isNull);
  });

  test('values added by a newer version fall back instead of failing', () {
    final json = decode(buildReport().toJson());
    json['health'] = 'fromTheFuture';
    json['transports'] = <String>['wifi', 'laser'];
    (json['platform']! as Map<String, Object?>)['pathStatus'] = 'bent';
    json['somethingNew'] = 1;

    final restored = NetworkDoctorReport.fromJson(json);

    expect(restored.health, NetworkHealth.unknown);
    expect(restored.transports, <NetworkTransport>[
      NetworkTransport.wifi,
      NetworkTransport.other,
    ]);
    expect(restored.platform?.pathStatus, NetworkPathStatus.unknown);
  });

  test('input that is not a report is rejected', () {
    final valid = decode(buildReport().toJson());
    for (final MapEntry<String, Object?>(:key, :value) in <String, Object?>{
      'schemaVersion': 2,
      'generatedAt': 'yesterday',
      'hasInternet': 'yes',
      'transports': <Object?>[1],
      'probes': <Object?>['dns'],
      'wifi': <Object?>[],
    }.entries) {
      expect(
        () => NetworkDoctorReport.fromJson(<String, Object?>{
          ...valid,
          key: value,
        }),
        throwsFormatException,
        reason: '$key: $value',
      );
    }
    expect(
      () => NetworkDoctorReport.fromJson(const <String, Object?>{}),
      throwsFormatException,
    );
  });
}
