@TestOn('vm')
library;

import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_network_doctor/src/probes/linux_network_info.dart';
import 'package:flutter_network_doctor/src/probes/proxy_summary.dart';
import 'package:flutter_test/flutter_test.dart';

const String _ipv4Routes = '''
Iface\tDestination\tGateway \tFlags\tRefCnt\tUse\tMetric\tMask\t\tMTU\tWindow\tIRTT                                                       
wlp3s0\t00000000\t0101A8C0\t0003\t0\t0\t600\t00000000\t0\t0\t0                                                                               
enp2s0\t00000000\t0100000A\t0003\t0\t0\t100\t00000000\t0\t0\t0                                                                               
enp2s0\t0000000A\t00000000\t0001\t0\t0\t100\t00FFFFFF\t0\t0\t0                                                                               
docker0\t000011AC\t00000000\t0001\t0\t0\t0\t0000FFFF\t0\t0\t0                                                                               
''';

const String _ipv6Routes = '''
20010db8000000010000000000000000 40 00000000000000000000000000000000 00 00000000000000000000000000000000 00000064 00000001 00000000 00000001   enp2s0
00000000000000000000000000000000 00 00000000000000000000000000000000 00 fe800000000000000000000000000001 00000064 00000002 00000000 00000003   enp2s0
00000000000000000000000000000000 00 00000000000000000000000000000000 00 00000000000000000000000000000000 ffffffff 00000001 00000000 00200200       lo
20010db8000000010000000000000005 80 00000000000000000000000000000000 00 00000000000000000000000000000000 00000000 00000002 00000000 80200001   enp2s0
ff000000000000000000000000000000 08 00000000000000000000000000000000 00 00000000000000000000000000000000 00000100 00000004 00000000 00000001   enp2s0
''';

Future<PlatformNetworkInfo> _read(
  Map<String, String> files, {
  Map<String, String> environment = const <String, String>{},
}) => readLinuxNetworkInfo(
  readFile: (String path) async => files[path],
  environment: environment,
);

void main() {
  test('reads the interface with the preferred default route', () async {
    final info = await _read(
      <String, String>{
        '/proc/net/route': _ipv4Routes,
        '/proc/net/ipv6_route': _ipv6Routes,
        '/sys/class/net/enp2s0/mtu': '1500\n',
        '/etc/resolv.conf':
            '# Generated\nsearch lan\nnameserver 10.0.0.1\n'
            'nameserver 2001:db8::53 # secondary\noptions edns0\n',
      },
      environment: const <String, String>{
        'https_proxy': 'http://user:pass@proxy.example:3128/',
      },
    );

    expect(info.interfaceName, 'enp2s0');
    expect(info.mtu, 1500);
    expect(info.routes, <String>[
      '0.0.0.0/0 -> 10.0.0.1 enp2s0',
      '10.0.0.0/24 -> 0.0.0.0 enp2s0',
      '2001:db8:0:1::/64 -> :: enp2s0',
      '::/0 -> fe80::1 enp2s0',
    ]);
    expect(info.dnsServers, <String>['10.0.0.1', '2001:db8::53']);
    expect(info.proxy, 'http://proxy.example:3128/');
    expect(info.supportsIpv4, isTrue);
    expect(info.supportsIpv6, isTrue);
    expect(info.supportsDns, isTrue);
    expect(info.isMetered, isNull);
  });

  test('looks behind the local stub of systemd-resolved', () async {
    const files = <String, String>{
      '/etc/resolv.conf': 'nameserver 127.0.0.53\n',
      '/run/systemd/resolve/resolv.conf': 'nameserver 192.168.1.1\n',
    };

    expect((await _read(files)).dnsServers, <String>['192.168.1.1']);
    expect(
      (await _read(<String, String>{
        '/etc/resolv.conf': files['/etc/resolv.conf']!,
      })).dnsServers,
      <String>['127.0.0.53'],
      reason: 'the stub is all there is to report',
    );
  });

  test(
    'a disconnected or sandboxed machine yields empty information',
    () async {
      final info = await _read(const <String, String>{});

      expect(info.interfaceName, isNull);
      expect(info.mtu, isNull);
      expect(info.routes, isEmpty);
      expect(info.dnsServers, isEmpty);
      expect(info.proxy, isNull);
      expect(info.supportsIpv4, isFalse);
      expect(info.supportsIpv6, isFalse);
    },
  );

  test('an IPv6-only machine is recognized', () async {
    final info = await _read(const <String, String>{
      '/proc/net/ipv6_route': _ipv6Routes,
    });

    expect(info.interfaceName, 'enp2s0');
    expect(info.supportsIpv4, isFalse);
    expect(info.supportsIpv6, isTrue);
  });

  test('proxy credentials never reach a report', () {
    expect(proxySummary(null), isNull);
    expect(proxySummary('  '), isNull);
    expect(proxySummary('proxy.example:8080'), 'proxy.example:8080');
    expect(proxySummary('user:pw@proxy.example:1'), 'proxy.example:1');
    expect(proxySummary('socks5://u:p@h:1080'), 'socks5://h:1080');
    expect(proxySummary('http://u:p@ss/w@rd@h:1'), 'http://h:1');
    expect(
      proxySummary('http=a.example:80;https=b.example:80'),
      'http=a.example:80;https=b.example:80',
    );
  });
}
