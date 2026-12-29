import 'dart:async';
import 'dart:io';

import '../cancellation.dart';
import '../models.dart';
import '../quality_metrics.dart';
import '../run_cancellation.dart';
import 'icmp_echo.dart';
import 'platform_probe_interface.dart';

/// `dart:io` implementation of lower-level network probes.
final class PlatformNetworkProbeImpl implements PlatformNetworkProbe {
  @override
  Future<NetworkProbeResult> dns(
    String host,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    try {
      final addresses = await cancellation.guard(
        InternetAddress.lookup(host).timeout(timeout),
      );
      stopwatch.stop();
      return NetworkProbeResult(
        name: 'dns',
        status: addresses.isEmpty ? ProbeStatus.failure : ProbeStatus.success,
        duration: stopwatch.elapsed,
        message: addresses.isEmpty
            ? 'No DNS records returned.'
            : 'DNS resolved.',
        errorCode: addresses.isEmpty ? NetworkProbeErrorCode.dnsLookup : null,
        metadata: <String, Object?>{
          'host': host,
          'addresses': addresses.map((InternetAddress e) => e.address).toList(),
        },
      );
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object catch (error) {
      stopwatch.stop();
      return NetworkProbeResult(
        name: 'dns',
        status: ProbeStatus.failure,
        duration: stopwatch.elapsed,
        message: error.toString(),
        errorCode: error is TimeoutException
            ? NetworkProbeErrorCode.timeout
            : NetworkProbeErrorCode.dnsLookup,
        metadata: <String, Object?>{'host': host},
      );
    }
  }

  @override
  Future<NetworkProbeResult> ipRoute(
    String name,
    String address,
    int port,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await _connect(address, port, timeout, cancellation);
      stopwatch.stop();
      return NetworkProbeResult(
        name: name,
        status: ProbeStatus.success,
        duration: stopwatch.elapsed,
        message: 'Route verified with a TCP connection.',
        metadata: <String, Object?>{'address': address, 'port': port},
      );
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object catch (error) {
      stopwatch.stop();
      return NetworkProbeResult(
        name: name,
        status: ProbeStatus.failure,
        duration: stopwatch.elapsed,
        message: error.toString(),
        errorCode: _connectionErrorCode(error),
        metadata: <String, Object?>{'address': address, 'port': port},
      );
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<GatewayProbeOutcome> gateway(
    String? address,
    List<int> ports,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    if (address == null || address.trim().isEmpty) {
      return const GatewayProbeOutcome(
        probe: NetworkProbeResult(
          name: 'gateway',
          status: ProbeStatus.skipped,
          message: 'No local Wi-Fi gateway address is available.',
        ),
      );
    }

    final stopwatch = Stopwatch()..start();
    final testedPorts = <int>[];
    Object? lastError;
    for (final port in ports) {
      cancellation.throwIfCancelled();
      testedPorts.add(port);
      Socket? socket;
      try {
        socket = await _connect(address, port, timeout, cancellation);
        stopwatch.stop();
        return _reachableGatewayOutcome(
          address: address,
          testedPorts: testedPorts,
          duration: stopwatch.elapsed,
          message: 'Gateway accepted a TCP connection.',
        );
      } on NetworkDoctorCancelledException {
        rethrow;
      } on NetworkDoctorTimeoutException {
        rethrow;
      } on SocketException catch (error) {
        lastError = error;
        if (isConnectionRefusedErrorCode(error.osError?.errorCode)) {
          stopwatch.stop();
          return _reachableGatewayOutcome(
            address: address,
            testedPorts: testedPorts,
            duration: stopwatch.elapsed,
            message: 'Gateway actively refused a TCP connection.',
          );
        }
      } on Object catch (error) {
        lastError = error;
      } finally {
        socket?.destroy();
      }
    }

    stopwatch.stop();
    final result = GatewayReachabilityResult(
      address: address,
      testedPorts: testedPorts,
      reachability: GatewayReachability.unreachable,
      duration: stopwatch.elapsed,
    );
    return GatewayProbeOutcome(
      result: result,
      probe: NetworkProbeResult(
        name: 'gateway',
        status: ProbeStatus.failure,
        duration: stopwatch.elapsed,
        message: lastError?.toString() ?? 'Gateway did not respond.',
        errorCode: NetworkProbeErrorCode.connection,
        metadata: result.toJson(),
      ),
    );
  }

  @override
  Future<NetworkQualityProbeOutcome> networkQuality(
    NetworkQualityMeasurementMethod method,
    String host,
    int port,
    int sampleCount,
    Duration sampleTimeout,
    Duration sampleInterval,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final totalStopwatch = Stopwatch()..start();
    final samples = <Duration?>[];
    final isIcmp = method == NetworkQualityMeasurementMethod.icmpEcho;
    final InternetAddress? pingTarget;
    if (isIcmp) {
      final lookup = await dns(host, sampleTimeout, cancellation);
      if (!lookup.isSuccess) {
        return NetworkQualityProbeOutcome(
          probe: NetworkProbeResult(
            name: 'networkQuality',
            status: ProbeStatus.failure,
            duration: totalStopwatch.elapsed,
            message: lookup.message,
            errorCode: lookup.errorCode,
            metadata: <String, Object?>{
              'method': method.name,
              'targetHost': host,
            },
          ),
        );
      }
      pingTarget = InternetAddress(
        (lookup.metadata['addresses']! as List<String>).first,
      );
    } else {
      pingTarget = null;
    }

    for (var index = 0; index < sampleCount; index += 1) {
      cancellation.throwIfCancelled();
      try {
        samples.add(
          pingTarget == null
              ? await _tcpSample(host, port, sampleTimeout, cancellation)
              : await cancellation.guard(icmpEcho(pingTarget, sampleTimeout)),
        );
      } on IcmpUnsupportedException catch (error) {
        return NetworkQualityProbeOutcome(
          probe: NetworkProbeResult(
            name: 'networkQuality',
            status: ProbeStatus.unsupported,
            message: error.toString(),
            metadata: <String, Object?>{
              'method': method.name,
              'targetHost': host,
            },
          ),
        );
      }

      if (index + 1 < sampleCount && sampleInterval > Duration.zero) {
        await cancellation.guard(Future<void>.delayed(sampleInterval));
      }
    }

    totalStopwatch.stop();
    final result = calculateNetworkQuality(
      method: method,
      host: host,
      port: isIcmp ? 0 : port,
      samples: samples,
    );
    final success = result.successfulSamples > 0;
    final sampleName = isIcmp ? 'ICMP echo' : 'TCP connection';
    return NetworkQualityProbeOutcome(
      result: result,
      probe: NetworkProbeResult(
        name: 'networkQuality',
        status: success ? ProbeStatus.success : ProbeStatus.failure,
        duration: totalStopwatch.elapsed,
        message: success
            ? '$sampleName quality samples collected.'
            : 'Every $sampleName quality sample failed.',
        errorCode: success ? null : NetworkProbeErrorCode.connection,
        metadata: result.toJson(),
      ),
    );
  }

  /// Measures one TCP connection setup, or returns `null` when it failed.
  static Future<Duration?> _tcpSample(
    String host,
    int port,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await _connect(host, port, timeout, cancellation);
      return stopwatch.elapsed;
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  @override
  Future<NetworkProbeResult> tcp(
    String host,
    int port,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await _connect(host, port, timeout, cancellation);
      stopwatch.stop();
      return NetworkProbeResult(
        name: 'tcp',
        status: ProbeStatus.success,
        duration: stopwatch.elapsed,
        message: 'TCP connection established.',
        metadata: <String, Object?>{'host': host, 'port': port},
      );
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object catch (error) {
      stopwatch.stop();
      return NetworkProbeResult(
        name: 'tcp',
        status: ProbeStatus.failure,
        duration: stopwatch.elapsed,
        message: error.toString(),
        errorCode: _connectionErrorCode(error),
        metadata: <String, Object?>{'host': host, 'port': port},
      );
    } finally {
      socket?.destroy();
    }
  }

  /// Opens a TCP connection that the caller must release with
  /// [Socket.destroy].
  ///
  /// `Socket.close` only shuts down the sending half. A probe never reads, so
  /// a closed probe socket would keep its file descriptor until the peer
  /// decides to hang up; destroying it releases the descriptor immediately.
  static Future<Socket> _connect(
    String host,
    int port,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) => cancellation.guard<Socket>(
    Socket.connect(host, port, timeout: timeout),
    onLateValue: (Socket value) => value.destroy(),
  );

  /// Opens a TLS connection, spending at most [timeout] on the TCP connection
  /// and the handshake together.
  ///
  /// The `timeout` of `SecureSocket.connect` covers the TCP connection only,
  /// so a peer that accepts the connection but never answers the handshake
  /// would otherwise stall the probe until the overall deadline fails the
  /// complete run.
  static Future<RawSecureSocket> _connectTls(
    String host,
    int port,
    Duration timeout,
  ) async {
    final stopwatch = Stopwatch()..start();
    final socket = await RawSocket.connect(host, port, timeout: timeout);
    return RawSecureSocket.secure(socket).timeout(
      timeout - stopwatch.elapsed,
      onTimeout: () {
        unawaited(socket.close());
        throw TimeoutException('TLS handshake timed out.', timeout);
      },
    );
  }

  /// Classifies a failure that happened while a connection was being opened.
  ///
  /// `dart:io` reports an expired connection timeout as a [SocketException]
  /// rather than a [TimeoutException].
  static NetworkProbeErrorCode _connectionErrorCode(Object error) =>
      error is TimeoutException ||
          (error is SocketException &&
              isConnectionTimedOutErrorCode(error.osError?.errorCode))
      ? NetworkProbeErrorCode.timeout
      : NetworkProbeErrorCode.connection;

  static GatewayProbeOutcome _reachableGatewayOutcome({
    required String address,
    required List<int> testedPorts,
    required Duration duration,
    required String message,
  }) {
    final result = GatewayReachabilityResult(
      address: address,
      testedPorts: testedPorts,
      reachability: GatewayReachability.reachable,
      duration: duration,
    );
    return GatewayProbeOutcome(
      result: result,
      probe: NetworkProbeResult(
        name: 'gateway',
        status: ProbeStatus.success,
        duration: duration,
        message: message,
        metadata: result.toJson(),
      ),
    );
  }

  @override
  Future<NetworkProbeResult> tls(
    String host,
    int port,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    RawSecureSocket? socket;
    try {
      socket = await cancellation.guard<RawSecureSocket>(
        _connectTls(host, port, timeout),
        onLateValue: (RawSecureSocket value) => unawaited(value.close()),
      );
      stopwatch.stop();
      return NetworkProbeResult(
        name: 'tls',
        status: ProbeStatus.success,
        duration: stopwatch.elapsed,
        message: 'TLS connection established.',
        metadata: <String, Object?>{
          'host': host,
          'port': port,
          'selectedProtocol': socket.selectedProtocol,
        },
      );
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object catch (error) {
      stopwatch.stop();
      return NetworkProbeResult(
        name: 'tls',
        status: ProbeStatus.failure,
        duration: stopwatch.elapsed,
        message: error.toString(),
        errorCode: error is TlsException
            ? NetworkProbeErrorCode.tlsHandshake
            : _connectionErrorCode(error),
        metadata: <String, Object?>{'host': host, 'port': port},
      );
    } finally {
      unawaited(socket?.close());
    }
  }
}
