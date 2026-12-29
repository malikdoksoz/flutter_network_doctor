import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../models.dart';
import 'proxy_summary.dart';

// The structures below are declared here rather than imported from
// `package:win32`, which supports Windows only: importing it would mark this
// package as a Windows-only package.

/// Reads the characteristics of the adapter that holds the default route.
///
/// The calls block, so run this outside the main isolate.
PlatformNetworkInfo readWindowsNetworkInfo() => using((Arena arena) {
  final library = DynamicLibrary.open('iphlpapi.dll');
  // Public addresses that select a route. Nothing is sent to them.
  final ipv4Index = _routeInterface(library, arena, '1.1.1.1');
  final ipv6Index = _routeInterface(library, arena, '2606:4700:4700::1111');
  final adapter = _findAdapter(_adapters(library, arena), ipv4Index, ipv6Index);
  final name = adapter?.friendlyName.toDartString();
  final dnsServers = adapter == null
      ? const <String>[]
      : <String>[
          for (final address in _addresses(adapter.firstDnsServer))
            // Placeholders Windows lists when no IPv6 server is configured.
            if (!address.address.startsWith('fec0:0:0:ffff::')) address.address,
        ];
  // Unlimited, which only the loopback adapter reports.
  const unlimitedMtu = 0xFFFFFFFF;

  return PlatformNetworkInfo(
    dnsServers: List<String>.unmodifiable(dnsServers),
    routes: adapter == null
        ? const <String>[]
        : List<String>.unmodifiable(<String>[
            for (final gateway in _addresses(adapter.firstGateway))
              gateway.type == InternetAddressType.IPv4
                  ? '0.0.0.0/0 -> ${gateway.address} $name'
                  : '::/0 -> ${gateway.address} $name',
          ]),
    interfaceName: name,
    mtu: adapter == null || adapter.mtu == unlimitedMtu ? null : adapter.mtu,
    proxy: _proxy(arena),
    supportsIpv4: ipv4Index != null,
    supportsIpv6: ipv6Index != null,
    supportsDns: dnsServers.isNotEmpty,
  );
});

int? _routeInterface(DynamicLibrary library, Arena arena, String destination) {
  final getBestInterface = library
      .lookupFunction<
        Uint32 Function(Pointer<Uint8>, Pointer<Uint32>),
        int Function(Pointer<Uint8>, Pointer<Uint32>)
      >('GetBestInterfaceEx');
  final address = InternetAddress(destination);
  final isIpv6 = address.type == InternetAddressType.IPv6;
  final sockaddr = arena<Uint8>(_ipv6SockaddrLength);
  sockaddr.cast<Uint16>().value = isIpv6 ? _ipv6Family : _ipv4Family;
  (sockaddr + (isIpv6 ? _ipv6Offset : _ipv4Offset))
      .asTypedList(address.rawAddress.length)
      .setAll(0, address.rawAddress);
  final index = arena<Uint32>();
  return getBestInterface(sockaddr, index) == 0 ? index.value : null;
}

Pointer<_Adapter> _adapters(DynamicLibrary library, Arena arena) {
  final getAdapters = library
      .lookupFunction<
        Uint32 Function(
          Uint32,
          Uint32,
          Pointer<Void>,
          Pointer<Uint8>,
          Pointer<Uint32>,
        ),
        int Function(int, int, Pointer<Void>, Pointer<Uint8>, Pointer<Uint32>)
      >('GetAdaptersAddresses');
  const bufferOverflow = 111;
  const skipAnycastAndMulticast = 0x2 | 0x4;
  const includeGateways = 0x80;
  final size = arena<Uint32>()..value = 16 * 1024;

  // The required size can grow between two calls when an adapter appears.
  for (var attempt = 0; attempt < 4; attempt += 1) {
    final buffer = arena<Uint8>(size.value);
    final result = getAdapters(
      0,
      skipAnycastAndMulticast | includeGateways,
      nullptr,
      buffer,
      size,
    );
    if (result == 0) {
      return buffer.cast();
    }
    if (result != bufferOverflow) {
      break;
    }
  }
  return nullptr;
}

_Adapter? _findAdapter(
  Pointer<_Adapter> first,
  int? ipv4Index,
  int? ipv6Index,
) {
  for (var current = first; current != nullptr; current = current.ref.next) {
    final adapter = current.ref;
    if (ipv4Index != null
        ? adapter.ipv4Index == ipv4Index
        : ipv6Index != null && adapter.ipv6Index == ipv6Index) {
      return adapter;
    }
  }
  return null;
}

Iterable<InternetAddress> _addresses(Pointer<_AddressNode> first) sync* {
  for (var node = first; node != nullptr; node = node.ref.next) {
    final sockaddr = node.ref.sockaddr;
    final (offset, length) = switch (sockaddr.cast<Uint16>().value) {
      _ipv4Family => (_ipv4Offset, 4),
      _ipv6Family => (_ipv6Offset, 16),
      _ => (0, 0),
    };
    if (length > 0) {
      yield InternetAddress.fromRawAddress(
        Uint8List.fromList((sockaddr + offset).asTypedList(length)),
      );
    }
  }
}

/// Reads the proxy, or the address of the proxy script, of the current user.
String? _proxy(Arena arena) {
  final getConfiguration = DynamicLibrary.open('winhttp.dll')
      .lookupFunction<
        Int32 Function(Pointer<_ProxyConfiguration>),
        int Function(Pointer<_ProxyConfiguration>)
      >('WinHttpGetIEProxyConfigForCurrentUser');
  final free = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('GlobalFree');
  final configuration = arena<_ProxyConfiguration>();
  if (getConfiguration(configuration) == 0) {
    return null;
  }
  final strings = <Pointer<Utf16>>[
    configuration.ref.proxy,
    configuration.ref.scriptUrl,
    configuration.ref.bypass,
  ];
  String? read(Pointer<Utf16> value) =>
      value == nullptr ? null : proxySummary(value.toDartString());
  try {
    return read(strings[0]) ?? read(strings[1]);
  } finally {
    for (final value in strings) {
      if (value != nullptr) {
        free(value.cast());
      }
    }
  }
}

const int _ipv4Family = 2;
const int _ipv6Family = 23;
const int _ipv4Offset = 4;
const int _ipv6Offset = 8;
const int _ipv6SockaddrLength = 28;

/// Leading fields of `IP_ADAPTER_ADDRESSES_LH`.
final class _Adapter extends Struct {
  @Uint32()
  external int length;

  @Uint32()
  external int ipv4Index;

  external Pointer<_Adapter> next;
  external Pointer<Utf8> adapterName;
  external Pointer<_AddressNode> firstUnicast;
  external Pointer<_AddressNode> firstAnycast;
  external Pointer<_AddressNode> firstMulticast;
  external Pointer<_AddressNode> firstDnsServer;
  external Pointer<Utf16> dnsSuffix;
  external Pointer<Utf16> description;
  external Pointer<Utf16> friendlyName;

  @Array(8)
  external Array<Uint8> physicalAddress;

  @Uint32()
  external int physicalAddressLength;

  @Uint32()
  external int flags;

  @Uint32()
  external int mtu;

  @Uint32()
  external int interfaceType;

  @Int32()
  external int operationalStatus;

  @Uint32()
  external int ipv6Index;

  @Array(16)
  external Array<Uint32> zoneIndices;

  external Pointer<Void> firstPrefix;

  @Uint64()
  external int transmitLinkSpeed;

  @Uint64()
  external int receiveLinkSpeed;

  external Pointer<_AddressNode> firstWinsServer;
  external Pointer<_AddressNode> firstGateway;
}

/// Leading fields shared by the address lists of an adapter.
final class _AddressNode extends Struct {
  @Uint64()
  external int header;

  external Pointer<_AddressNode> next;
  external Pointer<Uint8> sockaddr;

  @Int32()
  external int sockaddrLength;
}

/// `WINHTTP_CURRENT_USER_IE_PROXY_CONFIG`.
final class _ProxyConfiguration extends Struct {
  @Int32()
  external int autoDetect;

  external Pointer<Utf16> scriptUrl;
  external Pointer<Utf16> proxy;
  external Pointer<Utf16> bypass;
}
