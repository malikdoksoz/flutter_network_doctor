@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves [handler] on a loopback port and returns its base URI.
Future<Uri> _serve(Future<void> Function(HttpRequest request) handler) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((HttpRequest request) async {
    try {
      await handler(request);
    } on Object {
      // The client hung up, which several tests provoke.
    }
  });
  addTearDown(() => server.close(force: true));
  return Uri.http('127.0.0.1:${server.port}', '/');
}

FlutterNetworkDoctor _doctor() {
  final doctor = FlutterNetworkDoctor();
  addTearDown(doctor.dispose);
  return doctor;
}

/// Sends [chunks] blocks of 25 kB, one every 20 ms, which is 10 Mbit/s.
Future<void> _sendAtTenMegabits(HttpRequest request, int chunks) async {
  final clock = Stopwatch()..start();
  request.response.bufferOutput = false;
  for (var index = 0; index < chunks; index += 1) {
    final wait = Duration(milliseconds: 20 * index) - clock.elapsed;
    if (wait > Duration.zero) {
      await Future<void>.delayed(wait);
    }
    request.response.add(Uint8List(25000));
    await request.response.flush();
  }
  await request.response.close();
}

void main() {
  test('download speed matches the rate of the server', () async {
    final headers = <String?>[];
    final uri = await _serve((HttpRequest request) async {
      headers.add(request.headers.value('accept-encoding'));
      // Time spent before the first byte must not count.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await _sendAtTenMegabits(request, 40);
    });

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        downloadEndpoint: uri,
        includeUpload: false,
        connections: 1,
      ),
    );

    expect(result.upload, isNull);
    expect(result.download?.status, ProbeStatus.success);
    expect(result.download?.megabitsPerSecond, closeTo(10, 2.5));
    expect(headers, <String>['identity']);
  });

  test('parallel downloads add up', () async {
    var active = 0;
    var maximumActive = 0;
    final uri = await _serve((HttpRequest request) async {
      active += 1;
      maximumActive = active > maximumActive ? active : maximumActive;
      await _sendAtTenMegabits(request, 40);
      active -= 1;
    });

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        downloadEndpoint: uri,
        includeUpload: false,
      ),
    );

    expect(maximumActive, 3);
    expect(result.download?.megabitsPerSecond, closeTo(30, 7.5));
  });

  test('reaching the time limit ends the transfer with a result', () async {
    // A raw socket, because `HttpServer` does not report that a client left.
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final disconnected = Completer<void>();
    server.listen((Socket socket) {
      Timer? sender;
      void end() {
        sender?.cancel();
        if (!disconnected.isCompleted) {
          disconnected.complete();
        }
      }

      unawaited(
        socket.done
            .then<void>((_) {}, onError: (Object _) {})
            .whenComplete(end),
      );
      socket.listen(
        (_) {
          if (sender == null) {
            socket.write('HTTP/1.1 200 OK\r\ncontent-length: 99999999\r\n\r\n');
            sender = Timer.periodic(
              const Duration(milliseconds: 20),
              (_) => socket.add(Uint8List(25000)),
            );
          }
        },
        onDone: end,
        onError: (Object _) => end(),
      );
    });
    final clock = Stopwatch()..start();

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        downloadEndpoint: Uri.http('127.0.0.1:${server.port}'),
        includeUpload: false,
        connections: 1,
        maximumDuration: const Duration(milliseconds: 600),
      ),
    );

    expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
    expect(result.download?.status, ProbeStatus.success);
    expect(result.download?.megabitsPerSecond, closeTo(10, 3));
    // The transfer must not continue in the background.
    await disconnected.future.timeout(const Duration(seconds: 2));
  });

  test('a download stops at its byte limit', () async {
    final uri = await _serve(
      (HttpRequest request) => _sendAtTenMegabits(request, 1000),
    );

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        downloadEndpoint: uri,
        includeUpload: false,
        connections: 1,
        downloadBytes: 250000,
      ),
    );

    expect(result.download?.bytes, lessThanOrEqualTo(300000));
    expect(result.download?.megabitsPerSecond, closeTo(10, 2.5));
  });

  test('uploads count only what the server acknowledged', () async {
    var received = 0;
    final sizes = <int>[];
    final uri = await _serve((HttpRequest request) async {
      var size = 0;
      await for (final chunk in request) {
        size += chunk.length;
      }
      received += size;
      sizes.add(size);
      // 10 Mbit/s, expressed as a delay before the acknowledgement.
      await Future<void>.delayed(Duration(microseconds: size * 8 ~/ 10));
      await request.response.close();
    });

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        uploadEndpoint: uri,
        includeDownload: false,
        connections: 1,
        uploadBytes: 1000000,
      ),
    );

    expect(result.download, isNull);
    expect(result.upload?.bytes, 1000000);
    expect(received, 1000000);
    expect(sizes, <int>[65536, 262144, 672320]);
    expect(result.upload?.megabitsPerSecond, closeTo(10, 2.5));
  });

  test('an upload that is never acknowledged is not a measurement', () async {
    final uri = await _serve((HttpRequest request) async {
      await request.drain<void>();
      await Completer<void>().future;
    });

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        uploadEndpoint: uri,
        includeDownload: false,
        maximumDuration: const Duration(milliseconds: 300),
      ),
    );

    expect(result.upload?.status, ProbeStatus.failure);
    expect(result.upload?.errorCode, NetworkProbeErrorCode.timeout);
    expect(result.upload?.megabitsPerSecond, isNull);
  });

  test('failures are reported per direction', () async {
    final uri = await _serve((HttpRequest request) async {
      await request.drain<void>();
      request.response.statusCode = 429;
      await request.response.close();
    });
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final refused = Uri.http('127.0.0.1:${closed.port}', '/');
    await closed.close();

    final result = await _doctor().measureSpeed(
      config: NetworkSpeedTestConfig(
        downloadEndpoint: refused,
        uploadEndpoint: uri,
      ),
    );

    expect(result.download?.errorCode, NetworkProbeErrorCode.connection);
    expect(result.upload?.errorCode, NetworkProbeErrorCode.httpStatus);
    expect(result.toJson().toString(), isNot(contains('127.0.0.1')));
  });

  test('a speed test can be cancelled', () async {
    final uri = await _serve(
      (HttpRequest request) => _sendAtTenMegabits(request, 1000),
    );
    final token = NetworkDoctorCancellationToken();
    Timer(const Duration(milliseconds: 150), token.cancel);

    await expectLater(
      _doctor().measureSpeed(
        config: NetworkSpeedTestConfig(downloadEndpoint: uri),
        cancellationToken: token,
      ),
      throwsA(isA<NetworkDoctorCancelledException>()),
    );
  });

  test('invalid configurations are rejected', () {
    for (final create in <void Function()>[
      () => NetworkSpeedTestConfig(downloadBytes: 0),
      () => NetworkSpeedTestConfig(uploadBytes: -1),
      () => NetworkSpeedTestConfig(connections: 0),
      () => NetworkSpeedTestConfig(connections: 9),
      () => NetworkSpeedTestConfig(maximumDuration: Duration.zero),
      () =>
          NetworkSpeedTestConfig(uploadEndpoint: Uri.parse('ftp://x.example')),
    ]) {
      expect(create, throwsArgumentError);
    }
    final config = NetworkSpeedTestConfig(downloadBytes: 100, connections: 3);
    expect(config.downloadEndpoint.queryParameters['bytes'], '34');
  });
}
