/// Removes the credentials a proxy setting can carry.
///
/// Everything up to the last `@` is dropped, because a password that was not
/// percent-encoded can itself contain any delimiter.
String? proxySummary(String? value) {
  final trimmed = value?.trim() ?? '';
  if (trimmed.isEmpty) {
    return null;
  }
  final scheme = RegExp('^[A-Za-z][A-Za-z0-9+.-]*://').stringMatch(trimmed);
  final credentialsEnd = trimmed.lastIndexOf('@');
  return credentialsEnd < 0
      ? trimmed
      : '${scheme ?? ''}${trimmed.substring(credentialsEnd + 1)}';
}
