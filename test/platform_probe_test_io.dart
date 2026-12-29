import 'dart:async';
import 'dart:io';

import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_network_doctor/src/probes/platform_probe_io.dart';
import 'package:flutter_network_doctor/src/run_cancellation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whether the system lets ordinary applications open ICMP sockets.
///
/// Linux allows them for a range of groups, and an empty range such as `1 0`
/// disables them.
bool _allowsIcmpSockets() {
  if (!Platform.isLinux) {
    return true;
  }
  final range = File(
    '/proc/sys/net/ipv4/ping_group_range',
  ).readAsStringSync().trim().split(RegExp(r'\s+')).map(int.parse);
  return range.first <= range.last;
}

void registerPlatformProbeTests() {
  test('gateway probe accepts a successful local TCP connection', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((Socket socket) => socket.destroy());
    final cancellation = NetworkDoctorRunCancellation(
      overallTimeout: const Duration(seconds: 5),
    );
    addTearDown(() async {
      await cancellation.finish();
      await subscription.cancel();
      await server.close();
    });

    final outcome = await PlatformNetworkProbeImpl().gateway(
      InternetAddress.loopbackIPv4.address,
      <int>[server.port],
      const Duration(seconds: 1),
      cancellation,
    );

    expect(outcome.probe.status, ProbeStatus.success);
    expect(outcome.result?.reachability, GatewayReachability.reachable);
    expect(outcome.result?.testedPorts, <int>[server.port]);
  });

  test('quality probe collects the configured number of TCP samples', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((Socket socket) => socket.destroy());
    final cancellation = NetworkDoctorRunCancellation(
      overallTimeout: const Duration(seconds: 5),
    );
    addTearDown(() async {
      await cancellation.finish();
      await subscription.cancel();
      await server.close();
    });

    final outcome = await PlatformNetworkProbeImpl().networkQuality(
      NetworkQualityMeasurementMethod.tcpConnect,
      InternetAddress.loopbackIPv4.address,
      server.port,
      4,
      const Duration(seconds: 1),
      Duration.zero,
      cancellation,
    );

    expect(outcome.probe.status, ProbeStatus.success);
    expect(outcome.result?.sampleCount, 4);
    expect(outcome.result?.successfulSamples, 4);
    expect(outcome.result?.failedSamples, 0);
    expect(outcome.result?.packetLossPercent, 0);
    expect(outcome.result?.samplesMs, hasLength(4));
  });

  test('quality probe collects ICMP samples', () async {
    final outcome = await PlatformNetworkProbeImpl().networkQuality(
      NetworkQualityMeasurementMethod.icmpEcho,
      InternetAddress.loopbackIPv4.address,
      443,
      3,
      const Duration(milliseconds: 300),
      Duration.zero,
      _cancellation(),
    );

    if (!_allowsIcmpSockets()) {
      expect(outcome.probe.status, ProbeStatus.unsupported);
      expect(outcome.result, isNull);
      return;
    }
    expect(outcome.result?.method, NetworkQualityMeasurementMethod.icmpEcho);
    expect(outcome.result?.targetPort, 0);
    expect(outcome.result?.samplesMs, hasLength(3));
    // The macOS firewall can run in stealth mode, which leaves every ping
    // unanswered, including those the machine sends to itself.
    if (!Platform.isMacOS || outcome.probe.isSuccess) {
      expect(outcome.probe.status, ProbeStatus.success);
      expect(outcome.result?.packetLossPercent, 0);
      expect(outcome.result?.averageLatencyMs, inExclusiveRange(0, 300));
    }
  });

  test('ICMP sampling reports a host that cannot be resolved', () async {
    final outcome = await PlatformNetworkProbeImpl().networkQuality(
      NetworkQualityMeasurementMethod.icmpEcho,
      'host.invalid',
      443,
      3,
      const Duration(seconds: 5),
      Duration.zero,
      _cancellation(),
    );

    expect(outcome.result, isNull);
    expect(outcome.probe.status, ProbeStatus.failure);
    expect(outcome.probe.errorCode, NetworkProbeErrorCode.dnsLookup);
  });

  test('an expired connection timeout is reported as a timeout', () async {
    final cancellation = _cancellation();

    await IOOverrides.runZoned(
      () async {
        final probe = PlatformNetworkProbeImpl();
        const timeout = Duration(milliseconds: 50);
        final results = <NetworkProbeResult>[
          await probe.tcp('host.example', 443, timeout, cancellation),
          await probe.ipRoute('ipv4', '192.0.2.1', 443, timeout, cancellation),
        ];

        for (final result in results) {
          expect(result.status, ProbeStatus.failure);
          expect(result.errorCode, NetworkProbeErrorCode.timeout);
        }
      },
      // The exception `dart:io` throws when `Socket.connect` times out.
      socketConnect:
          (
            dynamic host,
            int port, {
            dynamic sourceAddress,
            int sourcePort = 0,
            Duration? timeout,
          }) => throw const SocketException(
            'Connection timed out',
            osError: OSError('Connection timed out', 110),
          ),
    );
  });

  test('a refused TLS connection is not a handshake failure', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close();

    final result = await PlatformNetworkProbeImpl().tls(
      InternetAddress.loopbackIPv4.address,
      port,
      const Duration(seconds: 3),
      _cancellation(),
    );

    expect(result.status, ProbeStatus.failure);
    expect(result.errorCode, NetworkProbeErrorCode.connection);
  });

  test('a peer that does not speak TLS is a handshake failure', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((Socket socket) {
      socket
        ..write('not a TLS record')
        ..listen((_) {}, onError: (_) {});
    });
    addTearDown(() async {
      await subscription.cancel();
      await server.close();
    });

    final result = await PlatformNetworkProbeImpl().tls(
      InternetAddress.loopbackIPv4.address,
      server.port,
      const Duration(seconds: 3),
      _cancellation(),
    );

    expect(result.status, ProbeStatus.failure);
    expect(result.errorCode, NetworkProbeErrorCode.tlsHandshake);
  });

  test('a stalled TLS handshake is bounded and releases its socket', () async {
    final released = Completer<void>();
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    // Accepts the connection and never answers the handshake.
    final subscription = server.listen((Socket socket) {
      socket.listen(
        (_) {},
        onError: (_) => released.isCompleted ? null : released.complete(),
        onDone: () => released.isCompleted ? null : released.complete(),
      );
    });
    addTearDown(() async {
      await subscription.cancel();
      await server.close();
    });

    final result = await PlatformNetworkProbeImpl().tls(
      InternetAddress.loopbackIPv4.address,
      server.port,
      const Duration(milliseconds: 200),
      _cancellation(),
    );

    expect(result.status, ProbeStatus.failure);
    expect(result.errorCode, NetworkProbeErrorCode.timeout);
    await released.future.timeout(const Duration(seconds: 2));
  });

  test('probes release their sockets even when the peer holds on', () async {
    final accepted = <Socket>[];
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final subscription = server.listen((Socket socket) {
      accepted.add(socket);
      socket.listen((_) {}, onError: (_) {});
    });
    addTearDown(() async {
      for (final socket in accepted) {
        socket.destroy();
      }
      await subscription.cancel();
      await server.close();
    });
    final opened = <_RecordingSocket>[];
    final cancellation = _cancellation();

    await IOOverrides.runZoned(
      () async {
        final probe = PlatformNetworkProbeImpl();
        final address = InternetAddress.loopbackIPv4.address;
        final port = server.port;
        const timeout = Duration(seconds: 1);
        await probe.tcp(address, port, timeout, cancellation);
        await probe.ipRoute('ipv4', address, port, timeout, cancellation);
        await probe.gateway(address, <int>[port], timeout, cancellation);
        await probe.networkQuality(
          NetworkQualityMeasurementMethod.tcpConnect,
          address,
          port,
          2,
          timeout,
          Duration.zero,
          cancellation,
        );
      },
      socketConnect:
          (
            dynamic host,
            int port, {
            dynamic sourceAddress,
            int sourcePort = 0,
            Duration? timeout,
          }) async {
            final socket = _RecordingSocket(
              await Zone.root.run(
                () => Socket.connect(host, port, timeout: timeout),
              ),
            );
            opened.add(socket);
            return socket;
          },
    );

    expect(opened, hasLength(5));
    expect(
      opened.where((_RecordingSocket socket) => !socket.destroyed),
      isEmpty,
      reason: 'closing only half-closes; the descriptor stays until destroyed',
    );
  });
}

NetworkDoctorRunCancellation _cancellation() {
  final cancellation = NetworkDoctorRunCancellation(
    overallTimeout: const Duration(seconds: 5),
  );
  addTearDown(cancellation.finish);
  return cancellation;
}

/// Records whether a probe fully released the socket it opened.
final class _RecordingSocket implements Socket {
  _RecordingSocket(this._inner);

  final Socket _inner;
  bool destroyed = false;

  @override
  void destroy() {
    destroyed = true;
    _inner.destroy();
  }

  @override
  Future<void> close() => _inner.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
