import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'fake_connectivity.dart';

final Uri _portalEndpoint = Uri.http('portal.example', '/generate_204');

NetworkDoctorConfig _config({
  bool includeCaptivePortalProbe = true,
  Map<String, String> httpHeaders = const <String, String>{},
}) => NetworkDoctorConfig(
  internetEndpoints: <Uri>[Uri.https('probe.example')],
  captivePortalEndpoint: _portalEndpoint,
  includeCaptivePortalProbe: includeCaptivePortalProbe,
  httpHeaders: httpHeaders,
  includeWifiInfo: false,
  includeDnsProbe: false,
  includeTcpProbe: false,
  includeTlsProbe: false,
  includeIpVersionProbes: false,
  includePlatformInfo: false,
);

/// A network where HTTPS fails and plain HTTP is answered by [portal].
http.Client _client(
  http.Response Function() portal, {
  int internetStatus = 503,
  List<http.Request>? requests,
}) => MockClient((http.Request request) async {
  requests?.add(request);
  return request.url == _portalEndpoint
      ? portal()
      : http.Response('', internetStatus);
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the captive portal probe', () {
    for (final (String description, http.Response response, bool detected)
        in <(String, http.Response, bool)>[
          ('a sign-in page', http.Response('<html>Sign in</html>', 200), true),
          ('a redirect', http.Response('', 302), true),
          ('status 511', http.Response('', 511), true),
          ('the expected answer', http.Response('', 204), false),
          ('an empty page', http.Response('', 200), false),
          ('a server error', http.Response('Unavailable', 503), false),
        ]) {
      test('judges $description', () async {
        installFakeConnectivity(addTearDown);
        final doctor = FlutterNetworkDoctor(
          httpClient: _client(() => response),
        );
        addTearDown(doctor.dispose);

        final report = await doctor.diagnose(config: _config());
        final status = await doctor.check(
          config: NetworkCheckConfig(
            endpoints: <Uri>[Uri.https('probe.example')],
            captivePortalEndpoint: _portalEndpoint,
          ),
        );

        expect(report.captivePortalSuspected, detected);
        expect(report.health, NetworkHealth.localOnly);
        expect(report.probes.last.name, 'captivePortal');
        expect(status.captivePortalSuspected, detected);
        expect(status.probes.last.name, 'captivePortal');
      });
    }

    test('is counted in the reported progress', () async {
      installFakeConnectivity(addTearDown);
      final progress = <NetworkDoctorProgress>[];
      final doctor = FlutterNetworkDoctor(
        httpClient: _client(() => http.Response('', 204)),
      );
      addTearDown(doctor.dispose);

      await doctor.diagnose(config: _config(), onProgress: progress.add);

      expect(progress.last.completedProbes, 2);
      expect(progress.last.totalProbes, 2);
      expect(
        progress.every(
          (NetworkDoctorProgress e) => e.completedProbes <= e.totalProbes,
        ),
        isTrue,
      );
    });

    test('never receives the custom headers', () async {
      installFakeConnectivity(addTearDown);
      final requests = <http.Request>[];
      final doctor = FlutterNetworkDoctor(
        httpClient: _client(() => http.Response('', 204), requests: requests),
      );
      addTearDown(doctor.dispose);

      final report = await doctor.diagnose(
        config: _config(
          httpHeaders: const <String, String>{'authorization': 'secret'},
        ),
      );

      expect(requests, hasLength(2));
      expect(requests.first.headers['authorization'], 'secret');
      expect(requests.last.url, _portalEndpoint);
      expect(requests.last.headers, isNot(contains('authorization')));
      expect(report.toPrettyJson(), isNot(contains('secret')));
    });

    test('does not push a check past its overall deadline', () async {
      installFakeConnectivity(addTearDown);
      final doctor = FlutterNetworkDoctor(
        httpClient: MockClient((http.Request request) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return http.Response('', 204);
        }),
      );
      addTearDown(doctor.dispose);

      final status = await doctor.check(
        config: NetworkCheckConfig(
          timeout: const Duration(milliseconds: 400),
          overallTimeout: const Duration(milliseconds: 700),
        ),
      );

      expect(status.health, NetworkHealth.localOnly);
      expect(
        status.probes.map((NetworkProbeResult e) => e.errorCode),
        everyElement(NetworkProbeErrorCode.timeout),
      );
      expect(status.probes, hasLength(2));
    });
  }, skip: kIsWeb ? 'Browsers block the probe.' : false);

  test('a working or disconnected network causes no portal request', () async {
    final fake = installFakeConnectivity(addTearDown);
    final requests = <http.Request>[];
    final working = FlutterNetworkDoctor(
      httpClient: _client(
        () => http.Response('', 204),
        internetStatus: 204,
        requests: requests,
      ),
    );
    final broken = FlutterNetworkDoctor(
      httpClient: _client(() => http.Response('', 204), requests: requests),
    );
    addTearDown(working.dispose);
    addTearDown(broken.dispose);

    await working.diagnose(config: _config());
    await broken.diagnose(config: _config(includeCaptivePortalProbe: false));
    fake.current = const <ConnectivityResult>[ConnectivityResult.none];
    await broken.diagnose(config: _config());

    expect(requests, hasLength(3));
    expect(
      requests.map((http.Request e) => e.url),
      isNot(contains(_portalEndpoint)),
    );
  });

  test('invalid headers are rejected without exposing their value', () {
    expect(
      () => NetworkDoctorConfig(
        httpHeaders: const <String, String>{'bad name': 'value'},
      ),
      throwsArgumentError,
    );
    for (final create in <void Function(Map<String, String>)>[
      (Map<String, String> e) => NetworkDoctorConfig(httpHeaders: e),
      (Map<String, String> e) => NetworkCheckConfig(httpHeaders: e),
      (Map<String, String> e) => NetworkSpeedTestConfig(httpHeaders: e),
    ]) {
      expect(
        () => create(const <String, String>{'x-key': 'secret\r\nx: y'}),
        throwsA(
          isA<ArgumentError>().having(
            (ArgumentError e) => e.toString(),
            'text',
            isNot(contains('secret')),
          ),
        ),
      );
    }
  });
}
