// ignore_for_file: public_member_api_docs

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';
import 'run_cancellation.dart';
import 'speed_test.dart';

/// Measures throughput over several parallel HTTP connections.
final class SpeedTestRunner {
  const SpeedTestRunner(this._client, this._config, this._cancellation);

  final http.Client _client;
  final NetworkSpeedTestConfig _config;
  final NetworkDoctorRunCancellation _cancellation;

  static const int _firstUploadBytes = 64 * 1024;
  static const int _uploadGrowth = 4;

  Future<NetworkSpeedResult> run() async {
    // One direction at a time, because they compete for the same link.
    final download = _config.includeDownload
        ? await _measure(_download, _config.downloadBytesPerConnection)
        : null;
    final upload = _config.includeUpload
        ? await _measure(_upload, _config.uploadBytesPerConnection)
        : null;
    return NetworkSpeedResult(
      measuredAt: DateTime.now(),
      download: download,
      upload: upload,
    );
  }

  Future<NetworkTransferResult> _measure(
    Future<void> Function(_Transfer transfer, int bytes) worker,
    int bytesPerConnection,
  ) async {
    _cancellation.throwIfCancelled();
    final transfer = _Transfer();
    final deadline = Timer(_config.maximumDuration, transfer.expire);
    Future<void> runWorker() async {
      try {
        await worker(transfer, bytesPerConnection);
      } on Object {
        transfer.fail(NetworkProbeErrorCode.connection);
      }
    }

    try {
      await _cancellation.guard(
        Future.any<void>(<Future<void>>[
          Future.wait(<Future<void>>[
            for (var index = 0; index < _config.connections; index += 1)
              runWorker(),
          ]),
          transfer.whenStopped,
        ]),
      );
      return transfer.result();
    } finally {
      deadline.cancel();
      // Aborts requests that are still running after an early exit.
      transfer.stop();
    }
  }

  Future<void> _download(_Transfer transfer, int bytes) async {
    final request = http.AbortableRequest(
      'GET',
      _config.downloadEndpoint,
      abortTrigger: transfer.whenStopped,
    )..headers.addAll(_config.httpHeaders);
    if (!kIsWeb) {
      // A compressed response would count bytes that never crossed the network.
      // Browsers do not let a page choose this header.
      request.headers['accept-encoding'] = 'identity';
    }
    final response = await _client.send(request);
    if (!_isSuccess(response.statusCode)) {
      transfer.fail(NetworkProbeErrorCode.httpStatus);
      await response.stream.listen(null).cancel();
      return;
    }
    var received = 0;
    await for (final chunk in response.stream) {
      if (transfer.isStopped) {
        break;
      }
      // The first bytes start the clock rather than count, so the time spent
      // connecting does not lower the result.
      if (!transfer.startClock()) {
        transfer.add(chunk.length);
      }
      received += chunk.length;
      if (received >= bytes) {
        break;
      }
    }
  }

  /// Uploads in growing requests and counts each one once it is answered.
  ///
  /// Bytes handed to a socket may still wait in a local buffer, so only an
  /// answer proves that they arrived. The first request is small enough to be
  /// answered in time on a slow link.
  Future<void> _upload(_Transfer transfer, int bytes) async {
    var remaining = bytes;
    var size = _firstUploadBytes;
    while (remaining > 0 && !transfer.isStopped) {
      final length = min(size, remaining);
      final response = await _client.send(
        _UploadRequest(
          _config.uploadEndpoint,
          length: length,
          onBodyRead: transfer.startClock,
          abortTrigger: transfer.whenStopped,
        )..headers.addAll(_config.httpHeaders),
      );
      await response.stream.drain<void>();
      if (transfer.isStopped) {
        return;
      }
      if (!_isSuccess(response.statusCode)) {
        transfer.fail(NetworkProbeErrorCode.httpStatus);
        return;
      }
      transfer.add(length);
      remaining -= length;
      size *= _uploadGrowth;
    }
  }

  static bool _isSuccess(int statusCode) =>
      statusCode >= 200 && statusCode < 300;
}

/// Bytes and time shared by the connections of one direction.
final class _Transfer {
  final Stopwatch _clock = Stopwatch();
  final Completer<void> _stopped = Completer<void>();
  int _bytes = 0;
  Duration _elapsed = Duration.zero;
  NetworkProbeErrorCode? _errorCode;

  Future<void> get whenStopped => _stopped.future;

  bool get isStopped => _stopped.isCompleted;

  /// Starts the clock and returns whether it was not running yet.
  bool startClock() {
    if (_clock.isRunning) {
      return false;
    }
    _clock.start();
    return true;
  }

  void add(int bytes) {
    _bytes += bytes;
    _elapsed = _clock.elapsed;
  }

  /// Keeps the first failure, which later ones usually follow from.
  void fail(NetworkProbeErrorCode errorCode) => _errorCode ??= errorCode;

  void expire() {
    fail(NetworkProbeErrorCode.timeout);
    stop();
  }

  void stop() {
    if (!isStopped) {
      _stopped.complete();
    }
  }

  /// A failure matters only when nothing could be measured: reaching the time
  /// limit is the normal end of a test on a slow connection.
  NetworkTransferResult result() {
    final measured = _bytes > 0 && _elapsed > Duration.zero;
    final errorCode = _errorCode ?? NetworkProbeErrorCode.unavailable;
    return NetworkTransferResult(
      status: measured ? ProbeStatus.success : ProbeStatus.failure,
      bytes: _bytes,
      duration: _elapsed,
      message: measured
          ? 'Throughput measured.'
          : switch (errorCode) {
              NetworkProbeErrorCode.timeout =>
                'The time limit was reached before data was transferred.',
              NetworkProbeErrorCode.httpStatus =>
                'The endpoint returned an unexpected HTTP status.',
              NetworkProbeErrorCode.connection => 'The connection failed.',
              _ => 'The endpoint transferred too little data.',
            },
      errorCode: measured ? null : errorCode,
    );
  }
}

/// A request that reports when its body starts being sent, which `dart:io`
/// does only after the connection has been established.
final class _UploadRequest extends http.BaseRequest with http.Abortable {
  _UploadRequest(
    Uri url, {
    required int length,
    required this.onBodyRead,
    required this.abortTrigger,
  }) : super('POST', url) {
    contentLength = length;
  }

  final void Function() onBodyRead;

  @override
  final Future<void>? abortTrigger;

  /// Random, so a compressing proxy or VPN cannot inflate the result.
  static final Uint8List _block = () {
    final random = Random();
    return Uint8List.fromList(
      List<int>.generate(16 * 1024, (_) => random.nextInt(256)),
    );
  }();

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(_body(contentLength!));
  }

  Stream<List<int>> _body(int length) async* {
    onBodyRead();
    for (var sent = 0; sent < length; sent += _block.length) {
      yield Uint8List.sublistView(_block, 0, min(_block.length, length - sent));
    }
  }
}
