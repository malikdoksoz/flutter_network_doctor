import 'dart:io';
import 'dart:typed_data';

import '../models.dart';
import 'proxy_summary.dart';

/// Reads the characteristics of the interface that holds the default route.
///
/// [readFile] returns `null` for a file that is missing or not readable, for
/// example inside a sandbox.
Future<PlatformNetworkInfo> readLinuxNetworkInfo({
  required Future<String?> Function(String path) readFile,
  required Map<String, String> environment,
}) async {
  final ipv4Routes = _ipv4Routes(await readFile('/proc/net/route') ?? '');
  final ipv6Routes = _ipv6Routes(await readFile('/proc/net/ipv6_route') ?? '');
  final ipv4Default = _defaultRoute(ipv4Routes);
  final ipv6Default = _defaultRoute(ipv6Routes);
  final interfaceName = (ipv4Default ?? ipv6Default)?.interfaceName;
  final mtu = interfaceName == null
      ? null
      : await readFile('/sys/class/net/$interfaceName/mtu');
  final dnsServers = await _dnsServers(readFile);

  return PlatformNetworkInfo(
    dnsServers: dnsServers,
    routes: List<String>.unmodifiable(<String>[
      for (final route in <_Route>[...ipv4Routes, ...ipv6Routes])
        if (route.interfaceName == interfaceName) route.toString(),
    ]),
    interfaceName: interfaceName,
    mtu: int.tryParse(mtu?.trim() ?? ''),
    proxy: _proxy(environment),
    supportsIpv4: ipv4Default != null,
    supportsIpv6: ipv6Default != null,
    supportsDns: dnsServers.isNotEmpty,
  );
}

final class _Route {
  const _Route({
    required this.destination,
    required this.prefixLength,
    required this.gateway,
    required this.metric,
    required this.interfaceName,
  });

  final InternetAddress destination;
  final int prefixLength;
  final InternetAddress gateway;
  final int metric;
  final String interfaceName;

  /// Matches the format Android reports routes in.
  @override
  String toString() =>
      '${destination.address}/$prefixLength -> ${gateway.address} '
      '$interfaceName';
}

const int _routeUp = 0x1;
const int _routeReject = 0x200;
const int _routeAnycast = 0x00100000;
const int _routeLocal = 0x80000000;

/// Columns: interface, destination, gateway, flags, references, use, metric,
/// mask. The first line is a header.
List<_Route> _ipv4Routes(String table) => <_Route>[
  for (final line in table.split('\n').skip(1))
    if (_columns(line) case [
      final interfaceName,
      final destination,
      final gateway,
      final flags,
      _,
      _,
      final metric,
      final mask,
      ...,
    ] when _isUsable(flags))
      _Route(
        destination: _littleEndianAddress(destination),
        prefixLength: _hex(mask).toRadixString(2).replaceAll('0', '').length,
        gateway: _littleEndianAddress(gateway),
        metric: int.parse(metric),
        interfaceName: interfaceName,
      ),
];

/// Columns: destination, prefix length, source, source prefix length, gateway,
/// metric, references, use, flags, interface.
List<_Route> _ipv6Routes(String table) => <_Route>[
  for (final line in table.split('\n'))
    if (_columns(line) case [
      final destination,
      final prefixLength,
      _,
      _,
      final gateway,
      final metric,
      _,
      _,
      final flags,
      final interfaceName,
    ] when _isUsable(flags) && !destination.startsWith('ff'))
      _Route(
        destination: _bigEndianAddress(destination),
        prefixLength: _hex(prefixLength),
        gateway: _bigEndianAddress(gateway),
        metric: _hex(metric),
        interfaceName: interfaceName,
      ),
];

List<String> _columns(String line) => line.trim().split(RegExp(r'\s+'));

/// Skips routes that lead nowhere and the machine's own addresses.
bool _isUsable(String flags) {
  final value = _hex(flags);
  return value & _routeUp != 0 &&
      value & (_routeReject | _routeAnycast | _routeLocal) == 0;
}

_Route? _defaultRoute(List<_Route> routes) {
  _Route? result;
  for (final route in routes) {
    if (route.prefixLength == 0 &&
        (result == null || route.metric < result.metric)) {
      result = route;
    }
  }
  return result;
}

int _hex(String value) => int.parse(value, radix: 16);

InternetAddress _bigEndianAddress(String hex) =>
    InternetAddress.fromRawAddress(_bytes(hex));

InternetAddress _littleEndianAddress(String hex) =>
    InternetAddress.fromRawAddress(
      Uint8List.fromList(_bytes(hex).reversed.toList()),
    );

Uint8List _bytes(String hex) => Uint8List.fromList(<int>[
  for (var index = 0; index + 1 < hex.length; index += 2)
    _hex(hex.substring(index, index + 2)),
]);

Future<List<String>> _dnsServers(
  Future<String?> Function(String path) readFile,
) async {
  final configured = _nameservers(await readFile('/etc/resolv.conf') ?? '');
  if (configured.isNotEmpty && configured.every(_resolvedStubs.contains)) {
    // systemd-resolved lists only its own local stub in the regular file.
    final upstream = _nameservers(
      await readFile('/run/systemd/resolve/resolv.conf') ?? '',
    );
    if (upstream.isNotEmpty) {
      return upstream;
    }
  }
  return configured;
}

const Set<String> _resolvedStubs = <String>{'127.0.0.53', '127.0.0.54'};

List<String> _nameservers(String configuration) =>
    List<String>.unmodifiable(<String>[
      for (final line in configuration.split('\n'))
        if (_columns(line) case ['nameserver', final address, ...]) address,
    ]);

String? _proxy(Map<String, String> environment) {
  for (final name in const <String>[
    'https_proxy',
    'HTTPS_PROXY',
    'http_proxy',
    'HTTP_PROXY',
    'all_proxy',
    'ALL_PROXY',
  ]) {
    final proxy = proxySummary(environment[name]);
    if (proxy != null) {
      return proxy;
    }
  }
  return null;
}
