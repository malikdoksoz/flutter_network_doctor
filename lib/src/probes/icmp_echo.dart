// ignore_for_file: public_member_api_docs

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Thrown when the operating system does not let this application send ICMP
/// echo requests.
final class IcmpUnsupportedException implements Exception {
  const IcmpUnsupportedException();

  @override
  String toString() =>
      'The operating system does not allow this application to send ICMP echo '
      'requests.';
}

/// Sends one ICMP echo request to [address] and returns the round-trip time, or
/// `null` when no reply arrived within [timeout].
///
/// The native calls block, so each request runs in an isolate of its own. That
/// isolate also closes the socket, which therefore never outlives [timeout] even
/// when the caller has stopped waiting.
///
/// Throws [IcmpUnsupportedException] when no ICMP socket can be opened.
Future<Duration?> icmpEcho(InternetAddress address, Duration timeout) =>
    _echoInIsolate(address.rawAddress, timeout);

// Separate from [icmpEcho] so the closure captures nothing but its arguments.
Future<Duration?> _echoInIsolate(Uint8List target, Duration timeout) =>
    Isolate.run(
      () => Platform.isWindows
          ? _windowsEcho(target, timeout)
          : _posixEcho(target, timeout),
    );

const int _ipv6Length = 16;

/// Uses an unprivileged datagram socket, which Android, Apple platforms, and
/// Linux distributions with a permissive `ping_group_range` allow.
Duration? _posixEcho(Uint8List target, Duration timeout) => using((
  Arena arena,
) {
  final isApple = Platform.isIOS || Platform.isMacOS;
  final isIpv6 = target.length == _ipv6Length;
  final family = !isIpv6
      ? 2
      : isApple
      ? 30
      : 10;
  final library = DynamicLibrary.process();
  final openSocket = library
      .lookupFunction<Int Function(Int, Int, Int), int Function(int, int, int)>(
        'socket',
      );
  final connect = library
      .lookupFunction<
        Int Function(Int, Pointer<Uint8>, Uint32),
        int Function(int, Pointer<Uint8>, int)
      >('connect');
  final send = library
      .lookupFunction<
        IntPtr Function(Int, Pointer<Uint8>, Size, Int),
        int Function(int, Pointer<Uint8>, int, int)
      >('send');
  final receive = library
      .lookupFunction<
        IntPtr Function(Int, Pointer<Uint8>, Size, Int),
        int Function(int, Pointer<Uint8>, int, int)
      >('recv');
  final poll = library
      .lookupFunction<
        Int Function(Pointer<_PollDescriptor>, UnsignedLong, Int),
        int Function(Pointer<_PollDescriptor>, int, int)
      >('poll');
  final close = library.lookupFunction<Int Function(Int), int Function(int)>(
    'close',
  );

  const datagramSocket = 2;
  final socket = openSocket(family, datagramSocket, isIpv6 ? 58 : 1);
  if (socket < 0) {
    throw const IcmpUnsupportedException();
  }
  try {
    final (sockaddr, sockaddrLength) = _sockaddr(
      arena,
      family,
      target,
      hasLengthField: isApple,
    );
    if (connect(socket, sockaddr, sockaddrLength) != 0) {
      return null;
    }

    final request = _echoRequest(isIpv6: isIpv6);
    final requestBuffer = arena<Uint8>(request.length);
    requestBuffer.asTypedList(request.length).setAll(0, request);
    const replyCapacity = 512;
    final replyBuffer = arena<Uint8>(replyCapacity);
    const readable = 1;
    final descriptor = arena<_PollDescriptor>();
    descriptor.ref
      ..socket = socket
      ..events = readable;

    final stopwatch = Stopwatch()..start();
    if (send(socket, requestBuffer, request.length, 0) != request.length) {
      return null;
    }
    while (true) {
      final remaining = timeout - stopwatch.elapsed;
      if (remaining <= Duration.zero) {
        return null;
      }
      // An interrupted wait returns early, and the loop waits again.
      if (poll(descriptor, 1, (remaining.inMicroseconds / 1000).ceil()) <= 0) {
        continue;
      }
      final length = receive(socket, replyBuffer, replyCapacity, 0);
      final elapsed = stopwatch.elapsed;
      if (length < 0) {
        // The error a router reported for the request, such as "no route".
        return null;
      }
      if (_answers(replyBuffer.asTypedList(length), request, isIpv6: isIpv6)) {
        return elapsed;
      }
    }
  } finally {
    close(socket);
  }
});

Duration? _windowsEcho(Uint8List target, Duration timeout) => using((
  Arena arena,
) {
  final isIpv6 = target.length == _ipv6Length;
  final library = DynamicLibrary.open('iphlpapi.dll');
  final open = library.lookupFunction<IntPtr Function(), int Function()>(
    isIpv6 ? 'Icmp6CreateFile' : 'IcmpCreateFile',
  );
  final close = library
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'IcmpCloseHandle',
      );

  final handle = open();
  if (handle == 0 || handle == -1) {
    throw const IcmpUnsupportedException();
  }
  try {
    final payload = _randomBytes(_payloadLength);
    final data = arena<Uint8>(payload.length);
    data.asTypedList(payload.length).setAll(0, payload);
    const replyCapacity = 512;
    final reply = arena<Uint8>(replyCapacity);
    final milliseconds = max(1, timeout.inMilliseconds);
    final int replies;
    final int statusOffset;
    final Stopwatch stopwatch;

    if (isIpv6) {
      final send = library
          .lookupFunction<
            Uint32 Function(
              IntPtr,
              IntPtr,
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Uint8>,
              Pointer<Uint8>,
              Pointer<Uint8>,
              Uint16,
              Pointer<Void>,
              Pointer<Uint8>,
              Uint32,
              Uint32,
            ),
            int Function(
              int,
              int,
              Pointer<Void>,
              Pointer<Void>,
              Pointer<Uint8>,
              Pointer<Uint8>,
              Pointer<Uint8>,
              int,
              Pointer<Void>,
              Pointer<Uint8>,
              int,
              int,
            )
          >('Icmp6SendEcho2');
      const family = 23;
      final (source, _) = _sockaddr(arena, family, Uint8List(_ipv6Length));
      final (destination, _) = _sockaddr(arena, family, target);
      stopwatch = Stopwatch()..start();
      replies = send(
        handle,
        0,
        nullptr,
        nullptr,
        source,
        destination,
        data,
        payload.length,
        nullptr,
        reply,
        replyCapacity,
        milliseconds,
      );
      statusOffset = 28;
    } else {
      final send = library
          .lookupFunction<
            Uint32 Function(
              IntPtr,
              Uint32,
              Pointer<Uint8>,
              Uint16,
              Pointer<Void>,
              Pointer<Uint8>,
              Uint32,
              Uint32,
            ),
            int Function(
              int,
              int,
              Pointer<Uint8>,
              int,
              Pointer<Void>,
              Pointer<Uint8>,
              int,
              int,
            )
          >('IcmpSendEcho');
      final address = ByteData.sublistView(target).getUint32(0, Endian.host);
      stopwatch = Stopwatch()..start();
      replies = send(
        handle,
        address,
        data,
        payload.length,
        nullptr,
        reply,
        replyCapacity,
        milliseconds,
      );
      statusOffset = 4;
    }

    final elapsed = stopwatch.elapsed;
    // A router that rejects the request also counts as a reply, with a status
    // other than zero.
    final succeeded =
        replies > 0 && (reply + statusOffset).cast<Uint32>().value == 0;
    return succeeded ? elapsed : null;
  } finally {
    close(handle);
  }
});

final class _PollDescriptor extends Struct {
  @Int()
  external int socket;

  @Short()
  external int events;

  @Short()
  external int returnedEvents;
}

/// Builds a `sockaddr_in` or `sockaddr_in6` without a port.
///
/// Apple platforms split the leading 16-bit family into a length and an 8-bit
/// family.
(Pointer<Uint8>, int) _sockaddr(
  Arena arena,
  int family,
  Uint8List address, {
  bool hasLengthField = false,
}) {
  final isIpv6 = address.length == _ipv6Length;
  final length = isIpv6 ? 28 : 16;
  final result = arena<Uint8>(length);
  if (hasLengthField) {
    result[0] = length;
    result[1] = family;
  } else {
    result.cast<Uint16>().value = family;
  }
  (result + (isIpv6 ? 8 : 4)).asTypedList(address.length).setAll(0, address);
  return (result, length);
}

const int _headerLength = 8;
const int _payloadLength = 16;

/// Builds an echo request whose random payload identifies its reply.
///
/// The identifier in the header cannot do that, because Linux replaces it.
Uint8List _echoRequest({required bool isIpv6}) {
  final packet = Uint8List(_headerLength + _payloadLength);
  packet[0] = isIpv6 ? 128 : 8;
  packet.setAll(_headerLength, _randomBytes(_payloadLength));
  if (!isIpv6) {
    // The kernel always fills in the ICMPv6 checksum itself.
    var sum = 0;
    for (var index = 0; index < packet.length; index += 2) {
      sum += (packet[index] << 8) | packet[index + 1];
    }
    while (sum > 0xFFFF) {
      sum = (sum & 0xFFFF) + (sum >> 16);
    }
    ByteData.sublistView(packet).setUint16(2, ~sum & 0xFFFF);
  }
  return packet;
}

bool _answers(Uint8List packet, Uint8List request, {required bool isIpv6}) {
  // Apple platforms include the IPv4 header in front of the ICMP message.
  final offset = !isIpv6 && packet.isNotEmpty && packet[0] >> 4 == 4
      ? (packet[0] & 0x0F) * 4
      : 0;
  if (packet.length < offset + request.length ||
      packet[offset] != (isIpv6 ? 129 : 0)) {
    return false;
  }
  for (var index = _headerLength; index < request.length; index += 1) {
    if (packet[offset + index] != request[index]) {
      return false;
    }
  }
  return true;
}

Uint8List _randomBytes(int length) {
  final random = Random();
  return Uint8List.fromList(
    List<int>.generate(length, (_) => random.nextInt(256)),
  );
}
