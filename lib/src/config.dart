import 'models.dart';

/// Configuration for a network diagnostic run.
final class NetworkDoctorConfig {
  /// Creates a configuration.
  NetworkDoctorConfig({
    List<Uri>? internetEndpoints,
    List<int>? gatewayPorts,
    Map<String, String> httpHeaders = const <String, String>{},
    Uri? captivePortalEndpoint,
    this.timeout = const Duration(seconds: 4),
    this.overallTimeout = const Duration(seconds: 15),
    this.dnsHost = 'example.com',
    this.tcpHost = '1.1.1.1',
    this.tcpPort = 443,
    this.tlsHost = 'cloudflare.com',
    this.tlsPort = 443,
    this.ipv4Host = '1.1.1.1',
    this.ipv6Host = '2606:4700:4700::1111',
    this.minimumInternetSuccesses = 1,
    this.includeWifiInfo = true,
    this.includeDnsProbe = true,
    this.includeTcpProbe = true,
    this.includeTlsProbe = true,
    this.includeIpVersionProbes = true,
    this.includePlatformInfo = true,
    this.includeCaptivePortalProbe = true,
    this.includeGatewayProbe = false,
    this.gatewayProbeTimeout = const Duration(milliseconds: 750),
    this.includeNetworkQualityProbe = false,
    this.networkQualityMethod = NetworkQualityMeasurementMethod.tcpConnect,
    this.networkQualityHost = '1.1.1.1',
    this.networkQualityPort = 443,
    this.networkQualitySampleCount = 5,
    this.networkQualitySampleTimeout = const Duration(seconds: 1),
    this.networkQualitySampleInterval = const Duration(milliseconds: 100),
    this.healthPolicy = NetworkHealthPolicy.balanced,
  }) : internetEndpoints = List<Uri>.unmodifiable(
         internetEndpoints ??
             <Uri>[Uri.https('one.one.one.one'), Uri.https('icanhazip.com')],
       ),
       gatewayPorts = List<int>.unmodifiable(
         gatewayPorts ?? <int>[53, 80, 443],
       ),
       httpHeaders = Map<String, String>.unmodifiable(httpHeaders),
       captivePortalEndpoint =
           captivePortalEndpoint ?? _defaultCaptivePortalEndpoint {
    _validateEndpoints(this.internetEndpoints, 'internetEndpoints');
    _validateEndpoints(<Uri>[
      this.captivePortalEndpoint,
    ], 'captivePortalEndpoint');
    _validateHeaders(this.httpHeaders);
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'Must be greater than zero.',
      );
    }
    if (overallTimeout <= Duration.zero) {
      throw ArgumentError.value(
        overallTimeout,
        'overallTimeout',
        'Must be greater than zero.',
      );
    }
    if (gatewayProbeTimeout <= Duration.zero) {
      throw ArgumentError.value(
        gatewayProbeTimeout,
        'gatewayProbeTimeout',
        'Must be greater than zero.',
      );
    }
    if (this.gatewayPorts.isEmpty) {
      throw ArgumentError.value(
        this.gatewayPorts,
        'gatewayPorts',
        'At least one gateway port is required.',
      );
    }
    for (final port in this.gatewayPorts) {
      _validatePort(port, 'gatewayPorts');
    }
    if (minimumInternetSuccesses < 1 ||
        minimumInternetSuccesses > this.internetEndpoints.length) {
      throw ArgumentError.value(
        minimumInternetSuccesses,
        'minimumInternetSuccesses',
        'Must be between 1 and internetEndpoints.length.',
      );
    }
    _validatePort(tcpPort, 'tcpPort');
    _validatePort(tlsPort, 'tlsPort');
    _validatePort(networkQualityPort, 'networkQualityPort');
    if (networkQualitySampleCount < 2 || networkQualitySampleCount > 20) {
      throw ArgumentError.value(
        networkQualitySampleCount,
        'networkQualitySampleCount',
        'Must be between 2 and 20.',
      );
    }
    if (networkQualitySampleTimeout <= Duration.zero) {
      throw ArgumentError.value(
        networkQualitySampleTimeout,
        'networkQualitySampleTimeout',
        'Must be greater than zero.',
      );
    }
    if (networkQualitySampleInterval < Duration.zero) {
      throw ArgumentError.value(
        networkQualitySampleInterval,
        'networkQualitySampleInterval',
        'Must not be negative.',
      );
    }
    _validateHost(dnsHost, 'dnsHost');
    _validateHost(tcpHost, 'tcpHost');
    _validateHost(tlsHost, 'tlsHost');
    _validateHost(ipv4Host, 'ipv4Host');
    _validateHost(ipv6Host, 'ipv6Host');
    _validateHost(networkQualityHost, 'networkQualityHost');
  }

  /// Endpoints used to verify real internet reachability.
  final List<Uri> internetEndpoints;

  /// Headers sent with the request to every one of the [internetEndpoints].
  ///
  /// Useful for first-party endpoints that expect an API key or a custom
  /// `User-Agent`. The same headers go to every endpoint and the defaults are
  /// third-party hosts, so configure [internetEndpoints] too before adding a
  /// credential. Headers never appear in a report. On the Web a custom header
  /// makes the browser send a CORS preflight request first.
  final Map<String, String> httpHeaders;

  /// Whether to look for a captive portal when internet access could not be
  /// verified.
  ///
  /// The probe requests [captivePortalEndpoint] and recognizes a portal that
  /// answers with a sign-in page of its own, which the redirect heuristic
  /// alone misses. It produces no traffic on a network that works, and does not
  /// run on the Web, where browsers block it.
  final bool includeCaptivePortalProbe;

  /// Endpoint requested by the captive portal probe.
  ///
  /// It must answer with status 204 and no body. Use plain HTTP: a portal
  /// cannot answer an HTTPS request in place of the real host, so such a request
  /// fails without revealing it. [httpHeaders] are not sent to this endpoint.
  final Uri captivePortalEndpoint;

  /// TCP ports attempted when checking local gateway reachability.
  final List<int> gatewayPorts;

  /// Timeout applied to each individual probe.
  final Duration timeout;

  /// Maximum duration of the complete diagnostic run.
  final Duration overallTimeout;

  /// Host used for the DNS resolution probe.
  final String dnsHost;

  /// Host used for the TCP connection probe.
  final String tcpHost;

  /// Port used for the TCP connection probe.
  final int tcpPort;

  /// Host used for the TLS connection probe.
  final String tlsHost;

  /// Port used for the TLS connection probe.
  final int tlsPort;

  /// IPv4 address used to verify IPv4 routing.
  final String ipv4Host;

  /// IPv6 address used to verify IPv6 routing.
  final String ipv6Host;

  /// Number of successful HTTP probes required to consider internet available.
  final int minimumInternetSuccesses;

  /// Whether Wi-Fi/LAN metadata should be collected when supported.
  final bool includeWifiInfo;

  /// Whether to run a DNS lookup probe.
  final bool includeDnsProbe;

  /// Whether to run a TCP connection probe.
  final bool includeTcpProbe;

  /// Whether to run a TLS connection probe.
  final bool includeTlsProbe;

  /// Whether to probe IPv4 and IPv6 routing separately.
  final bool includeIpVersionProbes;

  /// Whether native platform network metadata should be collected.
  final bool includePlatformInfo;

  /// Whether to test the local Wi-Fi gateway with short TCP attempts.
  ///
  /// Disabled by default because it adds local-network traffic and can require
  /// host-application permission on newer operating systems.
  final bool includeGatewayProbe;

  /// Timeout applied to each gateway port attempt.
  final Duration gatewayProbeTimeout;

  /// Whether to collect repeated connection quality samples.
  ///
  /// Disabled by default because it adds network traffic and diagnostic time.
  final bool includeNetworkQualityProbe;

  /// How quality samples are taken.
  ///
  /// [NetworkQualityMeasurementMethod.icmpEcho] measures real packet loss, but
  /// many networks filter ICMP. It is unsupported on the Web and on systems that
  /// do not let applications open ICMP sockets, where the probe reports
  /// [ProbeStatus.unsupported].
  final NetworkQualityMeasurementMethod networkQualityMethod;

  /// Host used for repeated quality samples.
  final String networkQualityHost;

  /// Port used for repeated TCP quality samples. Not used by ICMP.
  final int networkQualityPort;

  /// Number of repeated quality samples, from 2 to 20.
  final int networkQualitySampleCount;

  /// Timeout applied to each quality sample.
  final Duration networkQualitySampleTimeout;

  /// Delay between consecutive quality samples.
  final Duration networkQualitySampleInterval;

  /// Policy used to derive the overall [NetworkHealth] value.
  final NetworkHealthPolicy healthPolicy;
}

/// Configuration for a lightweight network status check.
///
/// A quick check answers "can this application reach the internet right now?"
/// in well under a second. It deliberately omits the socket-level probes that
/// a full diagnostic run performs; use `NetworkDoctorConfig` for those.
final class NetworkCheckConfig {
  /// Creates a quick-check configuration.
  NetworkCheckConfig({
    List<Uri>? endpoints,
    Map<String, String> httpHeaders = const <String, String>{},
    Uri? captivePortalEndpoint,
    this.timeout = const Duration(milliseconds: 1500),
    this.overallTimeout = const Duration(seconds: 3),
    this.minimumInternetSuccesses = 1,
    this.includeDnsProbe = false,
    this.includeCaptivePortalProbe = true,
    this.dnsHost = 'example.com',
    this.skipProbesWhenOffline = true,
    this.healthPolicy = NetworkHealthPolicy.balanced,
  }) : endpoints = List<Uri>.unmodifiable(
         endpoints ?? <Uri>[Uri.https('one.one.one.one')],
       ),
       httpHeaders = Map<String, String>.unmodifiable(httpHeaders),
       captivePortalEndpoint =
           captivePortalEndpoint ?? _defaultCaptivePortalEndpoint {
    _validateEndpoints(this.endpoints, 'endpoints');
    _validateEndpoints(<Uri>[
      this.captivePortalEndpoint,
    ], 'captivePortalEndpoint');
    _validateHeaders(this.httpHeaders);
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'Must be greater than zero.',
      );
    }
    if (overallTimeout <= Duration.zero) {
      throw ArgumentError.value(
        overallTimeout,
        'overallTimeout',
        'Must be greater than zero.',
      );
    }
    if (minimumInternetSuccesses < 1 ||
        minimumInternetSuccesses > this.endpoints.length) {
      throw ArgumentError.value(
        minimumInternetSuccesses,
        'minimumInternetSuccesses',
        'Must be between 1 and endpoints.length.',
      );
    }
    _validateHost(dnsHost, 'dnsHost');
  }

  /// Endpoints used to verify real internet reachability.
  ///
  /// Defaults to a single endpoint so a check stays cheap enough to run on
  /// every network change.
  final List<Uri> endpoints;

  /// Headers sent with the request to every one of the [endpoints].
  ///
  /// Useful for first-party endpoints that expect an API key or a custom
  /// `User-Agent`. The same headers go to every endpoint and the defaults are
  /// third-party hosts, so configure [endpoints] too before adding a
  /// credential. Headers never appear in a report. On the Web a custom header
  /// makes the browser send a CORS preflight request first.
  final Map<String, String> httpHeaders;

  /// Whether to look for a captive portal when internet access could not be
  /// verified.
  ///
  /// The probe requests [captivePortalEndpoint] and recognizes a portal that
  /// answers with a sign-in page of its own, which the redirect heuristic
  /// alone misses. It produces no traffic on a network that works, and does not
  /// run on the Web, where browsers block it. A monitor compares the result
  /// with its deep diagnosis, so give both configurations the same value.
  final bool includeCaptivePortalProbe;

  /// Endpoint requested by the captive portal probe.
  ///
  /// It must answer with status 204 and no body. Use plain HTTP: a portal
  /// cannot answer an HTTPS request in place of the real host, so such a request
  /// fails without revealing it. [httpHeaders] are not sent to this endpoint.
  final Uri captivePortalEndpoint;

  /// Timeout applied to each individual probe.
  final Duration timeout;

  /// Maximum duration of the complete check.
  final Duration overallTimeout;

  /// Number of successful HTTP probes required to consider internet available.
  final int minimumInternetSuccesses;

  /// Whether to also run a DNS lookup probe.
  ///
  /// Disabled by default because it adds latency to every check. The probe
  /// reports [ProbeStatus.unsupported] on platforms without socket support,
  /// which never degrades health.
  final bool includeDnsProbe;

  /// Host used for the optional DNS lookup probe.
  final String dnsHost;

  /// Whether to skip all probes when the operating system reports no transport.
  ///
  /// This makes a check on a disconnected device produce zero network traffic,
  /// which matters when checks run continuously. The shortcut is only applied
  /// when the connectivity read itself succeeded, so a failed read is never
  /// mistaken for an offline device.
  final bool skipProbesWhenOffline;

  /// Policy used to derive the overall [NetworkHealth] value.
  final NetworkHealthPolicy healthPolicy;
}

/// Configuration for a speed test.
///
/// A speed test transfers up to [downloadBytes] and [uploadBytes], 30 MB with
/// the defaults, so run it only when the user asks for it. The default
/// endpoints belong to Cloudflare; use first-party endpoints for anything that
/// runs regularly.
final class NetworkSpeedTestConfig {
  /// Creates a speed test configuration.
  NetworkSpeedTestConfig({
    Uri? downloadEndpoint,
    Uri? uploadEndpoint,
    Map<String, String> httpHeaders = const <String, String>{},
    this.includeDownload = true,
    this.includeUpload = true,
    this.downloadBytes = 20000000,
    this.uploadBytes = 10000000,
    this.connections = 3,
    this.maximumDuration = const Duration(seconds: 8),
  }) : httpHeaders = Map<String, String>.unmodifiable(httpHeaders),
       uploadEndpoint =
           uploadEndpoint ?? Uri.https('speed.cloudflare.com', '/__up') {
    for (final (int value, String name) in <(int, String)>[
      (downloadBytes, 'downloadBytes'),
      (uploadBytes, 'uploadBytes'),
    ]) {
      if (value <= 0) {
        throw ArgumentError.value(value, name, 'Must be greater than zero.');
      }
    }
    if (connections < 1 || connections > 8) {
      throw ArgumentError.value(
        connections,
        'connections',
        'Must be between 1 and 8.',
      );
    }
    if (maximumDuration <= Duration.zero) {
      throw ArgumentError.value(
        maximumDuration,
        'maximumDuration',
        'Must be greater than zero.',
      );
    }
    this.downloadEndpoint =
        downloadEndpoint ??
        Uri.https('speed.cloudflare.com', '/__down', <String, String>{
          'bytes': '$downloadBytesPerConnection',
        });
    _validateEndpoints(<Uri>[this.downloadEndpoint], 'downloadEndpoint');
    _validateEndpoints(<Uri>[this.uploadEndpoint], 'uploadEndpoint');
    _validateHeaders(this.httpHeaders);
  }

  /// Endpoint that answers a GET request with the data to download.
  ///
  /// Every connection requests it once and reads up to its share of
  /// [downloadBytes], so it should return at least
  /// [downloadBytesPerConnection].
  late final Uri downloadEndpoint;

  /// Endpoint that accepts POST requests with arbitrary data.
  final Uri uploadEndpoint;

  /// Headers sent with every request to both endpoints.
  final Map<String, String> httpHeaders;

  /// Whether to measure the download speed.
  final bool includeDownload;

  /// Whether to measure the upload speed.
  final bool includeUpload;

  /// Maximum number of bytes to download.
  ///
  /// A small limit lowers the result, because a connection needs time to reach
  /// its full speed.
  final int downloadBytes;

  /// Maximum number of bytes to upload.
  ///
  /// A small limit lowers the result, because a connection needs time to reach
  /// its full speed.
  final int uploadBytes;

  /// Number of parallel connections, from 1 to 8.
  ///
  /// A single connection often cannot fill a fast link.
  final int connections;

  /// Time limit for each direction.
  ///
  /// Reaching it is not a failure: the result then covers the data transferred
  /// so far.
  final Duration maximumDuration;

  /// Share of [downloadBytes] read by each connection.
  int get downloadBytesPerConnection => (downloadBytes / connections).ceil();

  /// Share of [uploadBytes] sent by each connection.
  int get uploadBytesPerConnection => (uploadBytes / connections).ceil();
}

/// Controls which failed probes degrade an otherwise reachable network.
enum NetworkHealthPolicy {
  /// DNS, TCP, and TLS failures degrade health; IP-version and redundant HTTP
  /// endpoint failures remain informational.
  balanced,

  /// Every supported and enabled probe must succeed.
  strict,

  /// Only the configured HTTP reachability quorum affects overall health.
  internetOnly,
}

/// Answers 204 over plain HTTP, which lets a captive portal reveal itself.
final Uri _defaultCaptivePortalEndpoint = Uri.http(
  'cp.cloudflare.com',
  '/generate_204',
);

final RegExp _headerName = RegExp(r"^[!#$%&'*+\-.^_`|~0-9A-Za-z]+$");
final RegExp _headerValue = RegExp(r'^[\t\x20-\x7E]*$');

/// Rejects headers a client would refuse later, when the resulting error could
/// carry the header value into a report.
void _validateHeaders(Map<String, String> headers) {
  for (final MapEntry<String, String>(:key, :value) in headers.entries) {
    if (!_headerName.hasMatch(key)) {
      throw ArgumentError.value(key, 'httpHeaders', 'Invalid header name.');
    }
    if (!_headerValue.hasMatch(value)) {
      throw ArgumentError('Invalid value for header "$key".', 'httpHeaders');
    }
  }
}

void _validateEndpoints(List<Uri> endpoints, String name) {
  if (endpoints.isEmpty) {
    throw ArgumentError.value(
      endpoints,
      name,
      'At least one endpoint is required.',
    );
  }
  for (final endpoint in endpoints) {
    if (!endpoint.hasScheme ||
        !endpoint.hasAuthority ||
        (endpoint.scheme != 'http' && endpoint.scheme != 'https')) {
      throw ArgumentError.value(
        endpoint,
        name,
        'Every endpoint must be an absolute HTTP or HTTPS URI.',
      );
    }
  }
}

void _validateHost(String value, String name) {
  if (value.trim().isEmpty) {
    throw ArgumentError.value(value, name, 'Must not be empty.');
  }
}

void _validatePort(int value, String name) {
  if (value < 1 || value > 65535) {
    throw ArgumentError.value(value, name, 'Invalid TCP port.');
  }
}
