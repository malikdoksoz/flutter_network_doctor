import 'json_reading.dart';
import 'models.dart';

/// Result of a speed test.
final class NetworkSpeedResult {
  /// Creates a speed test result.
  const NetworkSpeedResult({
    required this.measuredAt,
    this.download,
    this.upload,
  });

  /// Restores a result written by [toJson].
  ///
  /// [measuredAt] is in UTC. Throws a [FormatException] when [json] is not a
  /// result, or was written by an incompatible version of this package.
  factory NetworkSpeedResult.fromJson(Map<String, Object?> json) {
    checkSchemaVersion(json);
    return NetworkSpeedResult(
      measuredAt: DateTime.parse(readValue(json, 'measuredAt')),
      download: readObject(json, 'download', NetworkTransferResult.fromJson),
      upload: readObject(json, 'upload', NetworkTransferResult.fromJson),
    );
  }

  /// Time at which the speed test completed.
  final DateTime measuredAt;

  /// Download measurement, or `null` when it was disabled.
  final NetworkTransferResult? download;

  /// Upload measurement, or `null` when it was disabled.
  final NetworkTransferResult? upload;

  /// Converts this result to JSON-compatible data.
  ///
  /// The data never contains a host or an address.
  Map<String, Object?> toJson() => <String, Object?>{
    'schemaVersion': supportedSchemaVersion,
    'measuredAt': measuredAt.toUtc().toIso8601String(),
    'download': download?.toJson(),
    'upload': upload?.toJson(),
  };
}

/// Measured throughput in one direction.
final class NetworkTransferResult {
  /// Creates a transfer result.
  const NetworkTransferResult({
    required this.status,
    required this.bytes,
    required this.duration,
    this.message,
    this.errorCode,
  });

  /// Restores a result written by [toJson].
  ///
  /// Throws a [FormatException] when [json] is not a valid result.
  factory NetworkTransferResult.fromJson(Map<String, Object?> json) =>
      NetworkTransferResult(
        status: readEnum(json, 'status', ProbeStatus.values),
        bytes: readValue(json, 'bytes'),
        duration: readMilliseconds(json, 'durationMs') ?? Duration.zero,
        message: readOptional(json, 'message'),
        errorCode: json['errorCode'] == null
            ? null
            : readEnum(
                json,
                'errorCode',
                NetworkProbeErrorCode.values,
                fallback: NetworkProbeErrorCode.unknown,
              ),
      );

  /// Whether a throughput could be measured.
  final ProbeStatus status;

  /// Number of bytes transferred during [duration].
  final int bytes;

  /// Time spent transferring data, without the time needed to connect.
  final Duration duration;

  /// Human-readable summary.
  final String? message;

  /// Failure category, when the measurement failed.
  final NetworkProbeErrorCode? errorCode;

  /// Whether the measurement completed successfully.
  bool get isSuccess => status == ProbeStatus.success;

  /// Throughput in megabits per second, or `null` when it was not measured.
  double? get megabitsPerSecond => isSuccess && duration > Duration.zero
      ? bytes * 8 / duration.inMicroseconds
      : null;

  /// Converts this result to JSON-compatible data.
  Map<String, Object?> toJson() => <String, Object?>{
    'status': status.name,
    'bytes': bytes,
    'durationMs': duration.inMicroseconds / 1000,
    'megabitsPerSecond': megabitsPerSecond,
    'message': message,
    'errorCode': errorCode?.name,
  };
}
