import 'dart:io';
import 'dart:isolate';

import '../models.dart';
import 'linux_network_info.dart';
import 'windows_network_info.dart';

/// Reads network characteristics on Windows and Linux.
///
/// Returns `null` on every other platform.
Future<PlatformNetworkInfo?> readDesktopNetworkInfo() async {
  if (Platform.isLinux) {
    return readLinuxNetworkInfo(
      readFile: _readFile,
      environment: Platform.environment,
    );
  }
  if (Platform.isWindows) {
    // The adapter list can take a while on a machine with many of them.
    return Isolate.run(readWindowsNetworkInfo);
  }
  return null;
}

Future<String?> _readFile(String path) async {
  try {
    return await File(path).readAsString();
  } on FileSystemException {
    return null;
  }
}
