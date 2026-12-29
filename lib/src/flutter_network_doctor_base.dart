import 'dart:async';

import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:network_info_plus_platform_interface/network_info_plus_platform_interface.dart';

import 'cancellation.dart';
import 'config.dart';
import 'connectivity_source.dart';
import 'models.dart';
import 'monitor_config.dart';
import 'native_network_probe.dart';
import 'network_doctor_monitor.dart';
import 'network_status.dart';
import 'probes/platform_probe.dart';
import 'run_cancellation.dart';
import 'speed_test.dart';
import 'speed_test_runner.dart';

/// Runs a structured set of network diagnostics and returns one report.
final class FlutterNetworkDoctor {
  /// Creates a network doctor.
  ///
  /// Supplying an [httpClient] is useful when the host application has custom
  /// proxy, certificate, or testing requirements. The client remains owned by
  /// the caller and is never closed by this class.
  FlutterNetworkDoctor({http.Client? httpClient})
    : _httpClient = httpClient ?? http.Client(),
      _ownsHttpClient = httpClient == null,
      _connectivity = const ConnectivitySource(),
      _networkInfo = const _NetworkInfoReader(),
      _platformProbe = createPlatformNetworkProbe();

  final http.Client _httpClient;
  final bool _ownsHttpClient;
  final ConnectivitySource _connectivity;
  final _NetworkInfoReader _networkInfo;
  final PlatformNetworkProbe _platformProbe;
  final NativeNetworkProbe _nativeNetworkProbe = const NativeNetworkProbe();

  /// Waits inserted before each read that confirms a no-transport answer.
  ///
  /// A restarted Apple path monitor was measured settling roughly 30ms after
  /// the read that restarted it, so this schedule leaves an order of magnitude
  /// of headroom for a loaded machine. The cost is paid only by a device that
  /// keeps reporting no transport, which produces no network traffic either
  /// way, and it keeps such a check well under a second.
  static const List<Duration> _connectivitySettleDelays = <Duration>[
    Duration(milliseconds: 25),
    Duration(milliseconds: 75),
    Duration(milliseconds: 200),
  ];

  /// Part of the overall deadline the captive portal probe leaves unused.
  ///
  /// The probe runs after the others, so it must not turn a run that was about
  /// to report a missing connection into one that exceeds its deadline.
  static const Duration _captivePortalMargin = Duration(milliseconds: 150);

  /// Runs all enabled checks and produces a single immutable report.
  ///
  /// The run throws [NetworkDoctorCancelledException] when [cancellationToken]
  /// is cancelled and [NetworkDoctorTimeoutException] when the configured
  /// overall deadline is exceeded. Exceptions thrown by [onProgress] are
  /// ignored so observers cannot interrupt diagnostics accidentally.
  Future<NetworkDoctorReport> diagnose({
    NetworkDoctorConfig? config,
    NetworkDoctorCancellationToken? cancellationToken,
    NetworkDoctorProgressCallback? onProgress,
  }) async {
    final effectiveConfig = config ?? NetworkDoctorConfig();
    final totalProbes = _probeCount(effectiveConfig);
    final stopwatch = Stopwatch()..start();
    final cancellation = NetworkDoctorRunCancellation(
      overallTimeout: effectiveConfig.overallTimeout,
      externalToken: cancellationToken,
    );

    _emitProgress(
      onProgress,
      NetworkDoctorProgress(
        stage: NetworkDoctorProgressStage.starting,
        completedProbes: 0,
        totalProbes: totalProbes,
      ),
    );

    try {
      final report = await _diagnose(
        config: effectiveConfig,
        cancellation: cancellation,
        onProgress: onProgress,
        totalProbes: totalProbes,
        stopwatch: stopwatch,
      );
      _emitProgress(
        onProgress,
        NetworkDoctorProgress(
          stage: NetworkDoctorProgressStage.completed,
          completedProbes: report.probes.length,
          totalProbes: report.probes.length,
        ),
      );
      return report;
    } on Object {
      _emitProgress(
        onProgress,
        NetworkDoctorProgress(
          stage: NetworkDoctorProgressStage.failed,
          completedProbes: 0,
          totalProbes: totalProbes,
        ),
      );
      cancellation.throwIfCancelled();
      rethrow;
    } finally {
      stopwatch.stop();
      await cancellation.finish();
    }
  }

  Future<NetworkDoctorReport> _diagnose({
    required NetworkDoctorConfig config,
    required NetworkDoctorRunCancellation cancellation,
    required NetworkDoctorProgressCallback? onProgress,
    required int totalProbes,
    required Stopwatch stopwatch,
  }) async {
    _emitProgress(
      onProgress,
      NetworkDoctorProgress(
        stage: NetworkDoctorProgressStage.collectingContext,
        completedProbes: 0,
        totalProbes: totalProbes,
      ),
    );

    final connectivityFuture = _readConnectivity(config.timeout, cancellation);
    final wifiFuture = config.includeWifiInfo
        ? _collectWifiInfo(config.timeout, cancellation)
        : Future<WifiNetworkInfo?>.value();
    final (connectivity, wifi) = await (connectivityFuture, wifiFuture).wait;

    final transports = _toTransports(connectivity.results);

    final probeFutures = <Future<NetworkProbeResult>>[];
    Future<NativeNetworkProbeOutcome>? nativeOutcomeFuture;
    Future<GatewayProbeOutcome>? gatewayOutcomeFuture;
    Future<NetworkQualityProbeOutcome>? networkQualityOutcomeFuture;

    for (final endpoint in config.internetEndpoints) {
      probeFutures.add(
        _httpProbe(endpoint, config.httpHeaders, config.timeout, cancellation),
      );
    }

    if (config.includeDnsProbe) {
      probeFutures.add(
        _platformProbe.dns(config.dnsHost, config.timeout, cancellation),
      );
    }
    if (config.includeTcpProbe) {
      probeFutures.add(
        _platformProbe.tcp(
          config.tcpHost,
          config.tcpPort,
          config.timeout,
          cancellation,
        ),
      );
    }
    if (config.includeTlsProbe) {
      probeFutures.add(
        _platformProbe.tls(
          config.tlsHost,
          config.tlsPort,
          config.timeout,
          cancellation,
        ),
      );
    }
    if (config.includeIpVersionProbes) {
      probeFutures
        ..add(
          _platformProbe.ipRoute(
            'ipv4',
            config.ipv4Host,
            443,
            config.timeout,
            cancellation,
          ),
        )
        ..add(
          _platformProbe.ipRoute(
            'ipv6',
            config.ipv6Host,
            443,
            config.timeout,
            cancellation,
          ),
        );
    }
    if (config.includePlatformInfo) {
      nativeOutcomeFuture = _nativeNetworkProbe.collect(
        config.timeout,
        cancellation,
      );
      probeFutures.add(
        nativeOutcomeFuture.then(
          (NativeNetworkProbeOutcome outcome) => outcome.probe,
        ),
      );
    }
    if (config.includeGatewayProbe) {
      gatewayOutcomeFuture = _platformProbe.gateway(
        wifi?.gateway,
        config.gatewayPorts,
        config.gatewayProbeTimeout,
        cancellation,
      );
      probeFutures.add(
        gatewayOutcomeFuture.then(
          (GatewayProbeOutcome outcome) => outcome.probe,
        ),
      );
    }
    if (config.includeNetworkQualityProbe) {
      networkQualityOutcomeFuture = _platformProbe.networkQuality(
        config.networkQualityMethod,
        config.networkQualityHost,
        config.networkQualityPort,
        config.networkQualitySampleCount,
        config.networkQualitySampleTimeout,
        config.networkQualitySampleInterval,
        cancellation,
      );
      probeFutures.add(
        networkQualityOutcomeFuture.then(
          (NetworkQualityProbeOutcome outcome) => outcome.probe,
        ),
      );
    }

    var completedProbes = 0;
    final trackedProbes = probeFutures.map((Future<NetworkProbeResult> future) {
      return future.then((NetworkProbeResult result) {
        completedProbes += 1;
        _emitProgress(
          onProgress,
          NetworkDoctorProgress(
            stage: NetworkDoctorProgressStage.probing,
            completedProbes: completedProbes,
            totalProbes: totalProbes,
            latestProbe: result,
          ),
        );
        return result;
      });
    });

    final probes = <NetworkProbeResult>[...await Future.wait(trackedProbes)];
    final platformInfo = (await nativeOutcomeFuture)?.info;
    final gatewayReachability = (await gatewayOutcomeFuture)?.result;
    final networkQuality = (await networkQualityOutcomeFuture)?.result;
    final httpProbes = probes.where(
      (NetworkProbeResult result) => result.name.startsWith('http:'),
    );
    final successfulHttpProbes = httpProbes
        .where((NetworkProbeResult result) => result.isSuccess)
        .length;
    final hasInternet = successfulHttpProbes >= config.minimumInternetSuccesses;

    final ipv4Result = _findProbe(probes, 'ipv4');
    final ipv6Result = _findProbe(probes, 'ipv6');
    final hasTransport = transports.any(
      (NetworkTransport transport) => transport != NetworkTransport.none,
    );
    final captivePortal =
        config.includeCaptivePortalProbe &&
            !hasInternet &&
            (hasTransport || !connectivity.succeeded)
        ? await _captivePortalProbe(
            config.captivePortalEndpoint,
            config.timeout,
            config.overallTimeout - stopwatch.elapsed,
            cancellation,
          )
        : null;
    if (captivePortal != null) {
      probes.add(captivePortal.probe);
      _emitProgress(
        onProgress,
        NetworkDoctorProgress(
          stage: NetworkDoctorProgressStage.probing,
          completedProbes: probes.length,
          totalProbes: probes.length,
          latestProbe: captivePortal.probe,
        ),
      );
    }
    final captivePortalSuspected = _suspectsCaptivePortal(
      hasInternet: hasInternet,
      httpProbes: httpProbes,
      captivePortalDetected:
          (platformInfo?.captivePortalDetected ?? false) ||
          (captivePortal?.detected ?? false),
    );
    final health = _evaluateHealth(
      hasTransport: hasTransport,
      hasInternet: hasInternet,
      captivePortalSuspected: captivePortalSuspected,
      probes: probes,
      policy: config.healthPolicy,
    );

    stopwatch.stop();
    return NetworkDoctorReport(
      generatedAt: DateTime.now(),
      transports: transports,
      hasInternet: hasInternet,
      health: health,
      probes: List<NetworkProbeResult>.unmodifiable(probes),
      ipv4Available:
          ipv4Result?.isSuccess ?? platformInfo?.supportsIpv4 ?? false,
      ipv6Available:
          ipv6Result?.isSuccess ?? platformInfo?.supportsIpv6 ?? false,
      totalDuration: stopwatch.elapsed,
      wifi: (wifi?.hasData ?? false) ? wifi : null,
      platform: platformInfo,
      gatewayReachability: gatewayReachability,
      networkQuality: networkQuality,
      captivePortalSuspected: captivePortalSuspected,
    );
  }

  /// Runs a lightweight reachability check and returns a status snapshot.
  ///
  /// A check answers "can this application reach the internet right now?" and
  /// is designed to complete well under a second, which makes it suitable for
  /// running on every network change. Use [diagnose] when the answer is "no"
  /// and the application needs to know why.
  ///
  /// When the operating system reports no active transport and
  /// [NetworkCheckConfig.skipProbesWhenOffline] is enabled, the check returns
  /// immediately without producing any network traffic.
  ///
  /// Throws [NetworkDoctorCancelledException] when [cancellationToken] is
  /// cancelled and [NetworkDoctorTimeoutException] when the configured overall
  /// deadline is exceeded.
  Future<NetworkStatus> check({
    NetworkCheckConfig? config,
    NetworkDoctorCancellationToken? cancellationToken,
  }) async {
    final effectiveConfig = config ?? NetworkCheckConfig();
    final stopwatch = Stopwatch()..start();
    final cancellation = NetworkDoctorRunCancellation(
      overallTimeout: effectiveConfig.overallTimeout,
      externalToken: cancellationToken,
    );

    try {
      final connectivity = await _readConnectivity(
        effectiveConfig.timeout,
        cancellation,
      );
      final transports = _toTransports(connectivity.results);
      final hasTransport = transports.any(
        (NetworkTransport transport) => transport != NetworkTransport.none,
      );

      if (effectiveConfig.skipProbesWhenOffline &&
          connectivity.succeeded &&
          !hasTransport) {
        stopwatch.stop();
        return NetworkStatus(
          timestamp: DateTime.now(),
          transports: transports,
          hasInternet: false,
          health: NetworkHealth.offline,
          probes: const <NetworkProbeResult>[],
          duration: stopwatch.elapsed,
        );
      }

      final probes = <NetworkProbeResult>[
        ...await Future.wait(<Future<NetworkProbeResult>>[
          for (final endpoint in effectiveConfig.endpoints)
            _httpProbe(
              endpoint,
              effectiveConfig.httpHeaders,
              effectiveConfig.timeout,
              cancellation,
            ),
          if (effectiveConfig.includeDnsProbe)
            _platformProbe.dns(
              effectiveConfig.dnsHost,
              effectiveConfig.timeout,
              cancellation,
            ),
        ]),
      ];

      final httpProbes = probes.where(
        (NetworkProbeResult result) => result.name.startsWith('http:'),
      );
      final successfulHttpProbes = httpProbes
          .where((NetworkProbeResult result) => result.isSuccess)
          .length;
      final hasInternet =
          successfulHttpProbes >= effectiveConfig.minimumInternetSuccesses;
      final captivePortal =
          effectiveConfig.includeCaptivePortalProbe &&
              !hasInternet &&
              (hasTransport || !connectivity.succeeded)
          ? await _captivePortalProbe(
              effectiveConfig.captivePortalEndpoint,
              effectiveConfig.timeout,
              effectiveConfig.overallTimeout - stopwatch.elapsed,
              cancellation,
            )
          : null;
      if (captivePortal != null) {
        probes.add(captivePortal.probe);
      }
      final captivePortalSuspected = _suspectsCaptivePortal(
        hasInternet: hasInternet,
        httpProbes: httpProbes,
        captivePortalDetected: captivePortal?.detected ?? false,
      );

      stopwatch.stop();
      return NetworkStatus(
        timestamp: DateTime.now(),
        transports: transports,
        hasInternet: hasInternet,
        health: _evaluateHealth(
          hasTransport: hasTransport,
          hasInternet: hasInternet,
          captivePortalSuspected: captivePortalSuspected,
          probes: probes,
          policy: effectiveConfig.healthPolicy,
        ),
        probes: List<NetworkProbeResult>.unmodifiable(probes),
        duration: stopwatch.elapsed,
        captivePortalSuspected: captivePortalSuspected,
      );
    } on Object {
      cancellation.throwIfCancelled();
      rethrow;
    } finally {
      stopwatch.stop();
      await cancellation.finish();
    }
  }

  /// Measures download and upload throughput.
  ///
  /// This transfers up to 30 MB with the default configuration. Start it from an
  /// explicit user action, and never from a monitor event or a timer.
  ///
  /// A direction that could not be measured is reported in the result rather
  /// than thrown. Throws [NetworkDoctorCancelledException] when
  /// [cancellationToken] is cancelled.
  Future<NetworkSpeedResult> measureSpeed({
    NetworkSpeedTestConfig? config,
    NetworkDoctorCancellationToken? cancellationToken,
  }) async {
    final effectiveConfig = config ?? NetworkSpeedTestConfig();
    final cancellation = NetworkDoctorRunCancellation(
      // Each direction already ends at its own limit; this is a safety net.
      overallTimeout:
          effectiveConfig.maximumDuration * 2 + const Duration(seconds: 5),
      externalToken: cancellationToken,
    );
    try {
      return await SpeedTestRunner(
        _httpClient,
        effectiveConfig,
        cancellation,
      ).run();
    } finally {
      await cancellation.finish();
    }
  }

  /// Creates a monitor that watches network state continuously.
  ///
  /// The returned monitor reuses this doctor and never disposes it, so this
  /// instance stays valid for further [diagnose] and [check] calls. Call
  /// `NetworkDoctorMonitor.start` to begin watching.
  NetworkDoctorMonitor monitor({NetworkMonitorConfig? config}) =>
      NetworkDoctorMonitor.attached(this, config: config);

  /// Releases resources owned by this instance.
  ///
  /// A caller-supplied HTTP client is never closed.
  void dispose() {
    if (_ownsHttpClient) {
      _httpClient.close();
    }
  }

  /// Reads operating-system connectivity, reporting whether the read itself
  /// succeeded.
  ///
  /// Callers must not treat the `none` fallback of a failed read as proof that
  /// the device is offline.
  ///
  /// A first read that reports no transport is confirmed by further reads.
  /// Apple platforms tear down their network path monitor when the last
  /// connectivity stream listener is cancelled; the next read restarts the
  /// monitor and observes its still-unsatisfied initial path, which reports
  /// `none` on a device that is online. A restarted monitor settles on its own
  /// dispatch queue rather than in response to being read, so each confirming
  /// read waits first; reading again immediately just races the same
  /// unsatisfied path.
  Future<({List<ConnectivityResult> results, bool succeeded})>
  _readConnectivity(
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final first = await _readConnectivityOnce(timeout, cancellation);
    if (!first.succeeded || _reportsAnyTransport(first.results)) {
      return first;
    }

    for (final delay in _connectivitySettleDelays) {
      await cancellation.guard(Future<void>.delayed(delay));
      final confirming = await _readConnectivityOnce(timeout, cancellation);
      if (!confirming.succeeded) {
        return first;
      }
      if (_reportsAnyTransport(confirming.results)) {
        return confirming;
      }
    }
    return first;
  }

  Future<({List<ConnectivityResult> results, bool succeeded})>
  _readConnectivityOnce(
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    try {
      final results = await cancellation.guard(
        _connectivity.checkConnectivity().timeout(timeout),
      );
      return (results: results, succeeded: true);
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object {
      return (
        results: const <ConnectivityResult>[ConnectivityResult.none],
        succeeded: false,
      );
    }
  }

  Future<WifiNetworkInfo?> _collectWifiInfo(
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    if (kIsWeb) {
      return null;
    }

    final reads = <Future<String?>>[
      _safeWifiValue(_networkInfo.getWifiName, timeout, cancellation),
      _safeWifiValue(_networkInfo.getWifiBSSID, timeout, cancellation),
      _safeWifiValue(_networkInfo.getWifiIP, timeout, cancellation),
      _safeWifiValue(_networkInfo.getWifiIPv6, timeout, cancellation),
      _safeWifiValue(_networkInfo.getWifiSubmask, timeout, cancellation),
      _safeWifiValue(_networkInfo.getWifiBroadcast, timeout, cancellation),
      _safeWifiValue(_networkInfo.getWifiGatewayIP, timeout, cancellation),
    ];
    final values = await Future.wait(reads);

    return WifiNetworkInfo(
      ssid: _normalizeSsid(values[0]),
      bssid: values[1],
      ipv4: values[2],
      ipv6: values[3],
      subnetMask: values[4],
      broadcast: values[5],
      gateway: values[6],
    );
  }

  static Future<String?> _safeWifiValue(
    Future<String?> Function() read,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    try {
      return await cancellation.guard(read().timeout(timeout));
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object {
      return null;
    }
  }

  Future<NetworkProbeResult> _httpProbe(
    Uri uri,
    Map<String, String> headers,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final stopwatch = Stopwatch()..start();
    try {
      final (response, _) = await _get(
        uri,
        headers,
        timeout,
        cancellation,
        (Stream<List<int>> body) => body.drain<void>(),
      );
      stopwatch.stop();

      final statusCode = response.statusCode;
      final success = statusCode >= 200 && statusCode < 300;
      return NetworkProbeResult(
        name: 'http:${uri.host}',
        status: success ? ProbeStatus.success : ProbeStatus.failure,
        duration: stopwatch.elapsed,
        message: success
            ? 'HTTP endpoint reachable.'
            : 'Unexpected HTTP status $statusCode.',
        errorCode: success ? null : NetworkProbeErrorCode.httpStatus,
        metadata: <String, Object?>{
          'uri': uri.toString(),
          'statusCode': statusCode,
          'location': response.headers['location'],
        },
      );
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object catch (error) {
      cancellation.throwIfCancelled();
      stopwatch.stop();
      return _failedHttpProbe(
        'http:${uri.host}',
        uri,
        stopwatch.elapsed,
        error,
      );
    }
  }

  /// Requests an endpoint that answers with an empty 204 response, so any other
  /// successful answer or redirect comes from a captive portal.
  ///
  /// Returns `null` when the probe cannot run: browsers block it, and too little
  /// of the overall deadline may be left.
  Future<({NetworkProbeResult probe, bool detected})?> _captivePortalProbe(
    Uri uri,
    Duration timeout,
    Duration remaining,
    NetworkDoctorRunCancellation cancellation,
  ) async {
    final available = remaining - _captivePortalMargin;
    if (kIsWeb || available <= Duration.zero) {
      return null;
    }
    final stopwatch = Stopwatch()..start();
    const name = 'captivePortal';
    try {
      final (response, hasBody) = await _get(
        uri,
        const <String, String>{},
        available < timeout ? available : timeout,
        cancellation,
        // The first bytes already tell a sign-in page from an empty answer.
        (Stream<List<int>> body) =>
            body.any((List<int> chunk) => chunk.isNotEmpty),
      );
      final statusCode = response.statusCode;
      // Transparent proxies are known to turn an empty 204 into an empty 200.
      final expected = statusCode == 204 || (statusCode == 200 && !hasBody);
      const networkAuthenticationRequired = 511;
      final detected =
          !expected &&
          ((statusCode >= 200 && statusCode < 400) ||
              statusCode == networkAuthenticationRequired);
      return (
        detected: detected,
        probe: NetworkProbeResult(
          name: name,
          status: expected ? ProbeStatus.success : ProbeStatus.failure,
          duration: stopwatch.elapsed,
          message: expected
              ? 'No captive portal answered.'
              : detected
              ? 'A captive portal answered instead of the endpoint.'
              : 'Unexpected HTTP status $statusCode.',
          errorCode: expected ? null : NetworkProbeErrorCode.httpStatus,
          metadata: <String, Object?>{
            'uri': uri.toString(),
            'statusCode': statusCode,
            'location': response.headers['location'],
          },
        ),
      );
    } on NetworkDoctorCancelledException {
      rethrow;
    } on NetworkDoctorTimeoutException {
      rethrow;
    } on Object catch (error) {
      cancellation.throwIfCancelled();
      return (
        detected: false,
        probe: _failedHttpProbe(name, uri, stopwatch.elapsed, error),
      );
    }
  }

  /// Sends a GET request that does not follow redirects and consumes its
  /// response with [readBody], both within [timeout].
  Future<(http.StreamedResponse, T)> _get<T>(
    Uri uri,
    Map<String, String> headers,
    Duration timeout,
    NetworkDoctorRunCancellation cancellation,
    Future<T> Function(Stream<List<int>> body) readBody,
  ) {
    final individualAbort = Completer<void>();
    final request =
        http.AbortableRequest(
            'GET',
            uri,
            abortTrigger: Future.any<void>(<Future<void>>[
              cancellation.whenCancelled,
              individualAbort.future,
            ]),
          )
          ..headers.addAll(headers)
          ..followRedirects = false
          ..maxRedirects = 0;
    return cancellation.guard(
      (() async {
        final response = await _httpClient.send(request);
        return (response, await readBody(response.stream));
      })().timeout(
        timeout,
        onTimeout: () {
          individualAbort.complete();
          throw TimeoutException('HTTP probe timed out.', timeout);
        },
      ),
    );
  }

  static NetworkProbeResult _failedHttpProbe(
    String name,
    Uri uri,
    Duration duration,
    Object error,
  ) => NetworkProbeResult(
    name: name,
    status: ProbeStatus.failure,
    duration: duration,
    message: error.toString(),
    errorCode: error is TimeoutException
        ? NetworkProbeErrorCode.timeout
        : NetworkProbeErrorCode.connection,
    metadata: <String, Object?>{'uri': uri.toString()},
  );

  static bool _reportsAnyTransport(List<ConnectivityResult> results) => results
      .any((ConnectivityResult result) => result != ConnectivityResult.none);

  static List<NetworkTransport> _toTransports(
    List<ConnectivityResult> results,
  ) {
    final transportSet = results.map(_mapTransport).toSet();
    if (transportSet.length > 1) {
      transportSet.remove(NetworkTransport.none);
    }
    return List<NetworkTransport>.unmodifiable(transportSet);
  }

  static bool _suspectsCaptivePortal({
    required bool hasInternet,
    required Iterable<NetworkProbeResult> httpProbes,
    required bool captivePortalDetected,
  }) =>
      captivePortalDetected ||
      (!hasInternet &&
          httpProbes.any((NetworkProbeResult result) {
            final statusCode = result.metadata['statusCode'];
            final location = result.metadata['location'];
            return statusCode is int &&
                statusCode >= 300 &&
                statusCode < 400 &&
                location is String &&
                location.isNotEmpty;
          }));

  static NetworkHealth _evaluateHealth({
    required bool hasTransport,
    required bool hasInternet,
    required bool captivePortalSuspected,
    required List<NetworkProbeResult> probes,
    required NetworkHealthPolicy policy,
  }) {
    if (!hasInternet) {
      return hasTransport ? NetworkHealth.localOnly : NetworkHealth.offline;
    }
    if (captivePortalSuspected) {
      return NetworkHealth.degraded;
    }
    if (policy == NetworkHealthPolicy.internetOnly) {
      return NetworkHealth.healthy;
    }

    final relevant = probes.where((NetworkProbeResult result) {
      if (result.status == ProbeStatus.unsupported ||
          result.status == ProbeStatus.skipped) {
        return false;
      }
      if (policy == NetworkHealthPolicy.strict) {
        return true;
      }
      return result.name == 'dns' ||
          result.name == 'tcp' ||
          result.name == 'tls';
    });
    return relevant.any(
          (NetworkProbeResult result) => result.status == ProbeStatus.failure,
        )
        ? NetworkHealth.degraded
        : NetworkHealth.healthy;
  }

  static int _probeCount(NetworkDoctorConfig config) =>
      config.internetEndpoints.length +
      (config.includeDnsProbe ? 1 : 0) +
      (config.includeTcpProbe ? 1 : 0) +
      (config.includeTlsProbe ? 1 : 0) +
      (config.includeIpVersionProbes ? 2 : 0) +
      (config.includePlatformInfo ? 1 : 0) +
      (config.includeGatewayProbe ? 1 : 0) +
      (config.includeNetworkQualityProbe ? 1 : 0);

  static void _emitProgress(
    NetworkDoctorProgressCallback? callback,
    NetworkDoctorProgress progress,
  ) {
    try {
      callback?.call(progress);
    } on Object {
      // Progress observers must not change diagnostic behavior.
    }
  }

  static NetworkProbeResult? _findProbe(
    List<NetworkProbeResult> probes,
    String name,
  ) {
    for (final probe in probes) {
      if (probe.name == name) {
        return probe;
      }
    }
    return null;
  }

  static NetworkTransport _mapTransport(ConnectivityResult result) =>
      switch (result) {
        ConnectivityResult.wifi => NetworkTransport.wifi,
        ConnectivityResult.mobile => NetworkTransport.mobile,
        ConnectivityResult.ethernet => NetworkTransport.ethernet,
        ConnectivityResult.vpn => NetworkTransport.vpn,
        ConnectivityResult.bluetooth => NetworkTransport.bluetooth,
        ConnectivityResult.satellite => NetworkTransport.satellite,
        ConnectivityResult.other => NetworkTransport.other,
        ConnectivityResult.none => NetworkTransport.none,
      };

  static String? _normalizeSsid(String? value) {
    if (value == null || value.length < 2) {
      return value;
    }
    if (value.startsWith('"') && value.endsWith('"')) {
      return value.substring(1, value.length - 1);
    }
    return value;
  }
}

/// Keeps platform-specific `network_info_plus` exports out of the package's
/// public import graph while preserving its registered plugin implementations.
final class _NetworkInfoReader {
  const _NetworkInfoReader();

  Future<String?> getWifiName() => NetworkInfoPlatform.instance.getWifiName();

  Future<String?> getWifiBSSID() => NetworkInfoPlatform.instance.getWifiBSSID();

  Future<String?> getWifiIP() => NetworkInfoPlatform.instance.getWifiIP();

  Future<String?> getWifiIPv6() => NetworkInfoPlatform.instance.getWifiIPv6();

  Future<String?> getWifiSubmask() =>
      NetworkInfoPlatform.instance.getWifiSubmask();

  Future<String?> getWifiBroadcast() =>
      NetworkInfoPlatform.instance.getWifiBroadcast();

  Future<String?> getWifiGatewayIP() =>
      NetworkInfoPlatform.instance.getWifiGatewayIP();
}
