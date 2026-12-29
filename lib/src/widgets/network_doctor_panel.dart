import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../cancellation.dart';
import '../config.dart';
import '../flutter_network_doctor_base.dart';
import '../models.dart';

/// Text shown by a [NetworkDoctorPanel].
///
/// Supply a translated instance to localise the panel. The `describe` callbacks
/// translate values that are not fixed text, such as [NetworkHealth.healthy]:
///
/// ```dart
/// NetworkDoctorPanelLabels(
///   health: 'Durum',
///   yes: 'evet',
///   no: 'hayır',
///   describeValue: (Enum value) => switch (value) {
///     NetworkHealth.healthy => 'sağlıklı',
///     NetworkHealth.offline => 'çevrimdışı',
///     _ => value.name,
///   },
/// )
/// ```
final class NetworkDoctorPanelLabels {
  /// Creates panel labels.
  const NetworkDoctorPanelLabels({
    this.title = 'Network diagnostics',
    this.run = 'Run diagnostics',
    this.running = 'Running…',
    this.cancel = 'Cancel',
    this.copy = 'Copy report',
    this.copied = 'Copied',
    this.share = 'Share report',
    this.empty = 'No report yet.',
    this.cancelled = 'Diagnostics cancelled.',
    this.summary = 'Summary',
    this.wifi = 'Wi-Fi and LAN',
    this.platform = 'Platform',
    this.gateway = 'Gateway',
    this.quality = 'Connection quality',
    this.probes = 'Probes',
    this.health = 'Health',
    this.internet = 'Internet',
    this.transports = 'Transports',
    this.ipv4Route = 'IPv4 route',
    this.ipv6Route = 'IPv6 route',
    this.captivePortal = 'Captive portal',
    this.duration = 'Duration',
    this.generated = 'Generated',
    this.ssid = 'SSID',
    this.bssid = 'BSSID',
    this.ipv4 = 'IPv4',
    this.ipv6 = 'IPv6',
    this.subnetMask = 'Subnet mask',
    this.broadcast = 'Broadcast',
    this.interfaceName = 'Interface',
    this.dnsServers = 'DNS servers',
    this.routes = 'Routes',
    this.mtu = 'MTU',
    this.proxy = 'Proxy',
    this.privateDns = 'Private DNS',
    this.metered = 'Metered',
    this.expensive = 'Expensive',
    this.constrained = 'Constrained',
    this.validated = 'Validated',
    this.pathStatus = 'Path status',
    this.localNetwork = 'Local network',
    this.address = 'Address',
    this.reachability = 'Reachability',
    this.testedPorts = 'Tested ports',
    this.method = 'Method',
    this.target = 'Target',
    this.successfulSamples = 'Successful samples',
    this.minimum = 'Minimum',
    this.average = 'Average',
    this.p95 = 'p95',
    this.maximum = 'Maximum',
    this.jitter = 'Jitter',
    this.failedSamples = 'Failed samples',
    this.yes = 'yes',
    this.no = 'no',
    this.captivePortalSuspected = 'suspected',
    this.describeValue = _enumName,
    this.describeTime = _localTime,
    this.describeProbeName = _probeName,
    this.describeProbeMessage = _probeMessage,
    this.describeError = _errorText,
  });

  static String _enumName(Enum value) => value.name;

  static String _localTime(DateTime value) => value.toLocal().toString();

  static String _probeName(NetworkProbeResult probe) => probe.name;

  static String? _probeMessage(NetworkProbeResult probe) => probe.message;

  static String _errorText(Object error) => error.toString();

  /// Panel heading.
  final String title;

  /// Label of the action that starts a diagnostic run.
  final String run;

  /// Label of the run action while a run is in progress.
  final String running;

  /// Label of the action that cancels a running diagnosis.
  final String cancel;

  /// Label of the action that copies the report JSON.
  final String copy;

  /// Label shown briefly after the report JSON was copied.
  final String copied;

  /// Label of the action that shares the report JSON.
  final String share;

  /// Shown before the first report is available.
  final String empty;

  /// Shown after a run was cancelled.
  final String cancelled;

  /// Heading of the summary section.
  final String summary;

  /// Heading of the Wi-Fi and LAN section.
  final String wifi;

  /// Heading of the native platform section.
  final String platform;

  /// Heading of the gateway section, and label of the Wi-Fi gateway address.
  final String gateway;

  /// Heading of the connection quality section.
  final String quality;

  /// Heading of the probe list.
  final String probes;

  /// Label of the overall health classification.
  final String health;

  /// Label of the verified internet reachability.
  final String internet;

  /// Label of the active network transports.
  final String transports;

  /// Label of the IPv4 route check.
  final String ipv4Route;

  /// Label of the IPv6 route check.
  final String ipv6Route;

  /// Label of the captive portal state.
  final String captivePortal;

  /// Label of the duration of a run or a gateway check.
  final String duration;

  /// Label of the time at which the report was produced.
  final String generated;

  /// Label of the Wi-Fi name.
  final String ssid;

  /// Label of the access point address.
  final String bssid;

  /// Label of the local IPv4 address.
  final String ipv4;

  /// Label of the local IPv6 address.
  final String ipv6;

  /// Label of the IPv4 subnet mask.
  final String subnetMask;

  /// Label of the IPv4 broadcast address.
  final String broadcast;

  /// Label of the active interface name.
  final String interfaceName;

  /// Label of the configured DNS servers.
  final String dnsServers;

  /// Label of the routes of the active link.
  final String routes;

  /// Label of the link MTU.
  final String mtu;

  /// Label of the system proxy.
  final String proxy;

  /// Label of the Android private DNS server.
  final String privateDns;

  /// Label of the metered state.
  final String metered;

  /// Label of the expensive state.
  final String expensive;

  /// Label of the constrained state.
  final String constrained;

  /// Label of the state validated by the operating system.
  final String validated;

  /// Label of the Apple network path status.
  final String pathStatus;

  /// Label of the Android local-network permission.
  final String localNetwork;

  /// Label of the tested gateway address.
  final String address;

  /// Label of the gateway reachability.
  final String reachability;

  /// Label of the tested gateway ports.
  final String testedPorts;

  /// Label of the quality measurement method.
  final String method;

  /// Label of the quality measurement target.
  final String target;

  /// Label of the number of answered quality samples.
  final String successfulSamples;

  /// Label of the lowest latency.
  final String minimum;

  /// Label of the average latency.
  final String average;

  /// Label of the 95th percentile latency.
  final String p95;

  /// Label of the highest latency.
  final String maximum;

  /// Label of the latency variation.
  final String jitter;

  /// Label of the share of failed quality samples.
  final String failedSamples;

  /// Value shown for a condition that holds.
  final String yes;

  /// Value shown for a condition that does not hold.
  final String no;

  /// Value shown when a captive portal is suspected.
  final String captivePortalSuspected;

  /// Describes an enum value.
  ///
  /// Receives values of [NetworkHealth], [NetworkTransport],
  /// [NetworkPathStatus], [LocalNetworkPermissionStatus],
  /// [GatewayReachability], [NetworkQualityMeasurementMethod], and
  /// [NetworkDoctorProgressStage].
  final String Function(Enum value) describeValue;

  /// Describes the time at which a report was produced.
  final String Function(DateTime value) describeTime;

  /// Describes the name of a probe, such as `dns` or `http:example.com`.
  final String Function(NetworkProbeResult probe) describeProbeName;

  /// Describes the outcome of a probe, or returns `null` to hide it.
  ///
  /// [NetworkProbeResult.message] is English or comes from the operating system;
  /// translate [NetworkProbeResult.status] and [NetworkProbeResult.errorCode]
  /// instead.
  final String? Function(NetworkProbeResult probe) describeProbeMessage;

  /// Describes an error that ended a run, such as a
  /// [NetworkDoctorTimeoutException].
  final String Function(Object error) describeError;
}

/// Material support panel that runs diagnostics and presents the result.
///
/// The panel renders a full [NetworkDoctorReport] as readable sections, copies
/// the report as JSON to the clipboard, and hands the same JSON to [onShare]
/// when a share action is wanted.
///
/// ```dart
/// NetworkDoctorPanel(
///   config: NetworkDoctorConfig(includeGatewayProbe: true),
///   onShare: (String json) => Share.share(json),
/// )
/// ```
///
/// Without a [doctor] the panel creates one and disposes it with the widget.
/// A supplied [doctor] stays owned by the caller.
///
/// [redactWifiIdentifiers] and [redactNetworkAddresses] apply to the copied and
/// shared JSON only. Values are rendered unredacted on screen, because the
/// panel runs on the device whose network it describes; keep that in mind
/// before asking users for screenshots.
class NetworkDoctorPanel extends StatefulWidget {
  /// Creates a diagnostics panel.
  const NetworkDoctorPanel({
    super.key,
    this.doctor,
    this.config,
    this.initialReport,
    this.runOnStart = true,
    this.redactWifiIdentifiers = true,
    this.redactNetworkAddresses = true,
    this.labels = const NetworkDoctorPanelLabels(),
    this.onShare,
    this.padding = const EdgeInsets.all(16),
    this.scrollable = true,
  });

  /// Shows a panel in a modal bottom sheet.
  ///
  /// Returns when the sheet is dismissed.
  static Future<void> showAsBottomSheet(
    BuildContext context, {
    FlutterNetworkDoctor? doctor,
    NetworkDoctorConfig? config,
    NetworkDoctorReport? initialReport,
    bool runOnStart = true,
    bool redactWifiIdentifiers = true,
    bool redactNetworkAddresses = true,
    NetworkDoctorPanelLabels labels = const NetworkDoctorPanelLabels(),
    void Function(String reportJson)? onShare,
    double heightFactor = 0.9,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (BuildContext context) => FractionallySizedBox(
      heightFactor: heightFactor,
      child: NetworkDoctorPanel(
        doctor: doctor,
        config: config,
        initialReport: initialReport,
        runOnStart: runOnStart,
        redactWifiIdentifiers: redactWifiIdentifiers,
        redactNetworkAddresses: redactNetworkAddresses,
        labels: labels,
        onShare: onShare,
      ),
    ),
  );

  /// Doctor used for diagnostic runs, or `null` to create and own one.
  final FlutterNetworkDoctor? doctor;

  /// Configuration applied to every run started by this panel.
  final NetworkDoctorConfig? config;

  /// Report shown before the first run completes.
  ///
  /// Pass `monitor.latestReport` to reuse the deep diagnosis a monitor already
  /// produced.
  final NetworkDoctorReport? initialReport;

  /// Whether a diagnostic run starts as soon as the panel is inserted.
  final bool runOnStart;

  /// Whether SSID and BSSID are redacted in the copied and shared JSON.
  final bool redactWifiIdentifiers;

  /// Whether network addresses are redacted in the copied and shared JSON.
  final bool redactNetworkAddresses;

  /// Text shown by the panel.
  final NetworkDoctorPanelLabels labels;

  /// Receives the report JSON when the share action is used.
  ///
  /// The share action is hidden while this is `null`.
  final void Function(String reportJson)? onShare;

  /// Padding around the panel content.
  final EdgeInsetsGeometry padding;

  /// Whether the panel scrolls its own content.
  ///
  /// Set to `false` when the panel is already inside a scroll view.
  final bool scrollable;

  @override
  State<NetworkDoctorPanel> createState() => _NetworkDoctorPanelState();
}

class _NetworkDoctorPanelState extends State<NetworkDoctorPanel> {
  late FlutterNetworkDoctor _doctor;
  late bool _ownsDoctor;
  NetworkDoctorReport? _report;
  NetworkDoctorProgress? _progress;
  NetworkDoctorCancellationToken? _cancellationToken;
  Timer? _copyResetTimer;
  String? _error;
  bool _running = false;
  bool _copied = false;

  @override
  void initState() {
    super.initState();
    _ownsDoctor = widget.doctor == null;
    _doctor = widget.doctor ?? FlutterNetworkDoctor();
    _report = widget.initialReport;
    if (widget.runOnStart) {
      unawaited(_run());
    }
  }

  @override
  void didUpdateWidget(NetworkDoctorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.doctor != oldWidget.doctor) {
      if (_ownsDoctor) {
        _doctor.dispose();
      }
      _ownsDoctor = widget.doctor == null;
      _doctor = widget.doctor ?? FlutterNetworkDoctor();
    }
  }

  @override
  void dispose() {
    _copyResetTimer?.cancel();
    _cancellationToken?.cancel();
    if (_ownsDoctor) {
      _doctor.dispose();
    }
    super.dispose();
  }

  Future<void> _run() async {
    if (_running) {
      return;
    }
    final token = NetworkDoctorCancellationToken();
    setState(() {
      _running = true;
      _error = null;
      _progress = null;
      _cancellationToken = token;
    });
    try {
      final report = await _doctor.diagnose(
        config: widget.config,
        cancellationToken: token,
        onProgress: (NetworkDoctorProgress progress) {
          if (mounted) {
            setState(() => _progress = progress);
          }
        },
      );
      if (mounted) {
        setState(() => _report = report);
      }
    } on NetworkDoctorCancelledException {
      if (mounted) {
        setState(() => _error = widget.labels.cancelled);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _error = widget.labels.describeError(error));
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _progress = null;
          _cancellationToken = null;
        });
      }
    }
  }

  String? _reportJson() => _report?.toPrettyJson(
    redactWifiIdentifiers: widget.redactWifiIdentifiers,
    redactNetworkAddresses: widget.redactNetworkAddresses,
  );

  Future<void> _copy() async {
    final json = _reportJson();
    if (json == null) {
      return;
    }
    try {
      await Clipboard.setData(ClipboardData(text: json));
    } on Object {
      // A platform without clipboard support must not break the panel.
      return;
    }
    if (!mounted) {
      return;
    }
    setState(() => _copied = true);
    _copyResetTimer?.cancel();
    _copyResetTimer = Timer(const Duration(seconds: 2), () {
      _copyResetTimer = null;
      if (mounted) {
        setState(() => _copied = false);
      }
    });
  }

  void _share() {
    final json = _reportJson();
    if (json != null) {
      widget.onShare?.call(json);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labels = widget.labels;
    final report = _report;
    final progress = _progress;
    final error = _error;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(labels.title, style: theme.textTheme.titleLarge),
            ),
            if (report != null)
              _HealthChip(
                health: report.health,
                label: labels.describeValue(report.health),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            FilledButton.icon(
              onPressed: _running ? null : () => unawaited(_run()),
              icon: const Icon(Icons.network_check),
              label: Text(_running ? labels.running : labels.run),
            ),
            if (_running)
              OutlinedButton.icon(
                onPressed: _cancellationToken?.cancel,
                icon: const Icon(Icons.cancel_outlined),
                label: Text(labels.cancel),
              ),
            TextButton.icon(
              onPressed: report == null ? null : () => unawaited(_copy()),
              icon: Icon(_copied ? Icons.check : Icons.copy_all_outlined),
              label: Text(_copied ? labels.copied : labels.copy),
            ),
            if (widget.onShare != null)
              TextButton.icon(
                onPressed: report == null ? null : _share,
                icon: const Icon(Icons.ios_share),
                label: Text(labels.share),
              ),
          ],
        ),
        if (progress != null) ...<Widget>[
          const SizedBox(height: 12),
          LinearProgressIndicator(
            value: progress.totalProbes == 0
                ? null
                : progress.completedProbes / progress.totalProbes,
          ),
          const SizedBox(height: 4),
          Text(
            '${labels.describeValue(progress.stage)} · '
            '${progress.completedProbes}/${progress.totalProbes}',
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (error != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            error,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (report == null)
          Text(labels.empty, style: theme.textTheme.bodyMedium)
        else
          ..._buildReportSections(context, report),
      ],
    );

    final padded = Padding(padding: widget.padding, child: content);
    return widget.scrollable ? SingleChildScrollView(child: padded) : padded;
  }

  List<Widget> _buildReportSections(
    BuildContext context,
    NetworkDoctorReport report,
  ) {
    final labels = widget.labels;
    final wifi = report.wifi;
    final platform = report.platform;
    final gateway = report.gatewayReachability;
    final quality = report.networkQuality;

    return <Widget>[
      _Section(
        title: labels.summary,
        rows: <_Row>[
          _Row(labels.health, labels.describeValue(report.health)),
          _Row(labels.internet, _yesNo(report.hasInternet)),
          _Row(labels.transports, _describeTransports(report.transports)),
          _Row(labels.ipv4Route, _yesNo(report.ipv4Available)),
          _Row(labels.ipv6Route, _yesNo(report.ipv6Available)),
          if (report.captivePortalSuspected)
            _Row(labels.captivePortal, labels.captivePortalSuspected),
          _Row(labels.duration, _describeDuration(report.totalDuration)),
          _Row(labels.generated, labels.describeTime(report.generatedAt)),
        ],
      ),
      if (wifi != null)
        _Section(
          title: labels.wifi,
          rows: <_Row>[
            _Row(labels.ssid, wifi.ssid),
            _Row(labels.bssid, wifi.bssid),
            _Row(labels.ipv4, wifi.ipv4),
            _Row(labels.ipv6, wifi.ipv6),
            _Row(labels.subnetMask, wifi.subnetMask),
            _Row(labels.broadcast, wifi.broadcast),
            _Row(labels.gateway, wifi.gateway),
          ],
        ),
      if (platform != null)
        _Section(
          title: labels.platform,
          rows: <_Row>[
            _Row(labels.interfaceName, platform.interfaceName),
            _Row(
              labels.dnsServers,
              platform.dnsServers.isEmpty
                  ? null
                  : platform.dnsServers.join(', '),
            ),
            _Row(
              labels.routes,
              platform.routes.isEmpty ? null : platform.routes.join(', '),
            ),
            _Row(labels.mtu, platform.mtu?.toString()),
            _Row(labels.proxy, platform.proxy),
            _Row(labels.privateDns, platform.privateDnsServerName),
            _Row(labels.metered, _optionalYesNo(platform.isMetered)),
            _Row(labels.expensive, _optionalYesNo(platform.isExpensive)),
            _Row(labels.constrained, _optionalYesNo(platform.isConstrained)),
            _Row(labels.validated, _optionalYesNo(platform.isValidated)),
            _Row(
              labels.captivePortal,
              _optionalYesNo(platform.captivePortalDetected),
            ),
            _Row(labels.pathStatus, labels.describeValue(platform.pathStatus)),
            _Row(
              labels.localNetwork,
              labels.describeValue(platform.localNetworkPermission),
            ),
          ],
        ),
      if (gateway != null)
        _Section(
          title: labels.gateway,
          rows: <_Row>[
            _Row(labels.address, gateway.address),
            _Row(
              labels.reachability,
              labels.describeValue(gateway.reachability),
            ),
            _Row(labels.testedPorts, gateway.testedPorts.join(', ')),
            _Row(labels.duration, _describeDuration(gateway.duration)),
          ],
        ),
      if (quality != null)
        _Section(
          title: labels.quality,
          rows: <_Row>[
            _Row(labels.method, labels.describeValue(quality.method)),
            _Row(
              labels.target,
              quality.method == NetworkQualityMeasurementMethod.icmpEcho
                  ? quality.targetHost
                  : '${quality.targetHost}:${quality.targetPort}',
            ),
            _Row(
              labels.successfulSamples,
              '${quality.successfulSamples}/${quality.sampleCount}',
            ),
            _Row(labels.minimum, _describeMs(quality.minimumLatencyMs)),
            _Row(labels.average, _describeMs(quality.averageLatencyMs)),
            _Row(labels.p95, _describeMs(quality.p95LatencyMs)),
            _Row(labels.maximum, _describeMs(quality.maximumLatencyMs)),
            _Row(labels.jitter, _describeMs(quality.jitterMs)),
            _Row(labels.failedSamples, '${quality.packetLossPercent.round()}%'),
          ],
        ),
      _ProbeSection(labels: labels, probes: report.probes),
    ];
  }

  String _yesNo(bool value) => value ? widget.labels.yes : widget.labels.no;

  String? _optionalYesNo(bool? value) => value == null ? null : _yesNo(value);

  String _describeTransports(List<NetworkTransport> transports) =>
      (transports.isEmpty
              ? const <NetworkTransport>[NetworkTransport.none]
              : transports)
          .map(widget.labels.describeValue)
          .join(', ');

  static String? _describeDuration(Duration? value) =>
      value == null ? null : '${value.inMilliseconds} ms';

  static String? _describeMs(double? value) =>
      value == null ? null : '${value.toStringAsFixed(1)} ms';
}

class _HealthChip extends StatelessWidget {
  const _HealthChip({required this.health, required this.label});

  final NetworkHealth health;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (Color background, Color foreground) = switch (health) {
      NetworkHealth.healthy => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
      ),
      NetworkHealth.degraded => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      NetworkHealth.localOnly ||
      NetworkHealth.offline => (colors.errorContainer, colors.onErrorContainer),
      NetworkHealth.unknown => (
        colors.surfaceContainerHighest,
        colors.onSurfaceVariant,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(color: foreground),
      ),
    );
  }
}

class _Row {
  const _Row(this.label, this.value);

  final String label;
  final String? value;
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.rows});

  final String title;
  final List<_Row> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = rows
        .where((_Row row) => row.value != null && row.value!.isNotEmpty)
        .toList(growable: false);
    if (visible.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          for (final row in visible)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SizedBox(
                    width: 132,
                    child: Text(
                      row.label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  Expanded(
                    child: SelectableText(
                      row.value!,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ProbeSection extends StatelessWidget {
  const _ProbeSection({required this.labels, required this.probes});

  final NetworkDoctorPanelLabels labels;
  final List<NetworkProbeResult> probes;

  @override
  Widget build(BuildContext context) {
    if (probes.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(labels.probes, style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        for (final probe in probes)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  switch (probe.status) {
                    ProbeStatus.success => Icons.check_circle_outline,
                    ProbeStatus.failure => Icons.error_outline,
                    ProbeStatus.unsupported => Icons.block_outlined,
                    ProbeStatus.skipped => Icons.remove_circle_outline,
                  },
                  size: 18,
                  color: switch (probe.status) {
                    ProbeStatus.success => colors.primary,
                    ProbeStatus.failure => colors.error,
                    ProbeStatus.unsupported ||
                    ProbeStatus.skipped => colors.onSurfaceVariant,
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        probe.duration == null
                            ? labels.describeProbeName(probe)
                            : '${labels.describeProbeName(probe)} · '
                                  '${probe.duration!.inMilliseconds} ms',
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (labels.describeProbeMessage(probe)
                          case final message?)
                        Text(
                          message,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
