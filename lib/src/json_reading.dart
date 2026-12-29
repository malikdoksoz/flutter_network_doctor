// ignore_for_file: public_member_api_docs

/// Version written to, and accepted from, every serialized object.
const int supportedSchemaVersion = 1;

/// Throws a [FormatException] when [json] was written by an incompatible
/// version of this package.
void checkSchemaVersion(Map<String, Object?> json) {
  final version = json['schemaVersion'];
  if (version != supportedSchemaVersion) {
    throw FormatException('Unsupported schemaVersion.', version);
  }
}

/// Reads a mandatory value and reports the key when it is missing or invalid.
T readValue<T extends Object>(Map<String, Object?> json, String key) =>
    readOptional<T>(json, key) ??
    (throw FormatException('Missing value for "$key".'));

/// Reads a value that may be absent or `null`.
T? readOptional<T extends Object>(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) {
    return null;
  }
  if (value is! T) {
    throw FormatException('Unexpected value for "$key".', value);
  }
  return value;
}

double? readDouble(Map<String, Object?> json, String key) =>
    readOptional<num>(json, key)?.toDouble();

/// Reads a duration that was serialized as whole or fractional milliseconds.
Duration? readMilliseconds(Map<String, Object?> json, String key) {
  final value = readOptional<num>(json, key);
  return value == null ? null : Duration(microseconds: (value * 1000).round());
}

/// Reads an enum by name, using [fallback] for a name this version does not
/// know. Without a [fallback] an unknown name is a [FormatException].
E readEnum<E extends Enum>(
  Map<String, Object?> json,
  String key,
  List<E> values, {
  E? fallback,
}) => enumByName(readValue<String>(json, key), key, values, fallback: fallback);

E enumByName<E extends Enum>(
  Object? name,
  String key,
  List<E> values, {
  E? fallback,
}) {
  for (final value in values) {
    if (value.name == name) {
      return value;
    }
  }
  return fallback ?? (throw FormatException('Unknown value for "$key".', name));
}

List<T> readList<T>(Map<String, Object?> json, String key) {
  final value = readValue<List<Object?>>(json, key);
  if (value.any((Object? item) => item is! T)) {
    throw FormatException('Unexpected value for "$key".', value);
  }
  return List<T>.unmodifiable(value);
}

/// Reads a nested object, or `null` when it is absent.
T? readObject<T>(
  Map<String, Object?> json,
  String key,
  T Function(Map<String, Object?> json) decode,
) {
  final value = readOptional<Map<String, Object?>>(json, key);
  return value == null ? null : decode(value);
}
