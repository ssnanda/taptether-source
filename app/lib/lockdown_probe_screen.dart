import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Spike (Sideloop ROADMAP §1b, item 2): can TapTether reach this iPhone's
/// own lockdown service? Sends the unauthenticated `QueryType` request, the
/// same one the Sideloop relay uses, to loopback and to every address on the
/// phone's own interfaces (Wi-Fi, cellular, NetBird). Read-only: no pairing
/// record, no session, nothing is changed on the phone.

const lockdownPort = 62078;

/// One lockdown packet: 4-byte big-endian length, then an XML plist.
Uint8List lockdownQueryType() {
  const body = '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
      '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
      '<plist version="1.0"><dict>'
      '<key>Label</key><string>taptether</string>'
      '<key>Request</key><string>QueryType</string>'
      '</dict></plist>\n';
  final bytes = utf8.encode(body);
  final out = BytesBuilder()
    ..add((ByteData(4)..setUint32(0, bytes.length)).buffer.asUint8List())
    ..add(bytes);
  return out.toBytes();
}

/// Classifies a reply: `lockdown` when the plist names
/// com.apple.mobile.lockdown, else a short reason.
String classifyLockdownReply(List<int> data) {
  if (data.isEmpty) return 'closed without a reply';
  if (data.length < 4) return 'short reply (${data.length} B)';
  final length = ByteData.sublistView(Uint8List.fromList(data.sublist(0, 4)))
      .getUint32(0);
  if (length == 0 || length > 65536) return 'not a lockdown frame';
  final text = utf8.decode(data.skip(4).take(length).toList(),
      allowMalformed: true);
  if (text.contains('com.apple.mobile.lockdown')) return 'lockdown';
  return 'reply is not lockdown';
}

class ProbeResult {
  ProbeResult(this.host, this.label, this.outcome, this.ms);
  final String host;
  final String label;
  final String outcome;
  final int ms;
  bool get ok => outcome.startsWith('LOCKDOWN');
  @override
  String toString() => '$label $host: $outcome (${ms}ms)';
}

Future<ProbeResult> probeLockdown(String host, String label,
    {int port = lockdownPort,
    Duration timeout = const Duration(seconds: 4)}) async {
  final watch = Stopwatch()..start();
  Socket? socket;
  try {
    socket = await Socket.connect(host, port, timeout: timeout);
    socket.add(lockdownQueryType());
    await socket.flush();
    final data = <int>[];
    final done = Completer<void>();
    final sub = socket.listen((chunk) {
      data.addAll(chunk);
      if (data.length >= 4) {
        final need = ByteData.sublistView(Uint8List.fromList(data.sublist(0, 4)))
                .getUint32(0) +
            4;
        if (data.length >= need && !done.isCompleted) done.complete();
      }
    }, onError: (Object e) {
      if (!done.isCompleted) done.complete();
    }, onDone: () {
      if (!done.isCompleted) done.complete();
    }, cancelOnError: true);
    await done.future.timeout(timeout, onTimeout: () {});
    await sub.cancel();
    final verdict = classifyLockdownReply(data);
    return ProbeResult(host, label,
        verdict == 'lockdown' ? 'LOCKDOWN ANSWERED' : 'connected, $verdict',
        watch.elapsedMilliseconds);
  } on SocketException catch (e) {
    final code = e.osError?.errorCode;
    final why = switch (code) {
      61 => 'refused',
      65 => 'no route',
      49 => 'address not available',
      _ => e.osError?.message ?? e.message,
    };
    return ProbeResult(host, label, 'connect failed: $why${code == null ? '' : ' ($code)'}',
        watch.elapsedMilliseconds);
  } on TimeoutException {
    return ProbeResult(host, label, 'timed out', watch.elapsedMilliseconds);
  } catch (e) {
    return ProbeResult(host, label, 'error: $e', watch.elapsedMilliseconds);
  } finally {
    socket?.destroy();
  }
}

/// Loopback plus every address on this phone's interfaces, labelled by
/// interface (en0 Wi-Fi, pdp_ip cellular, utun VPN such as NetBird).
Future<List<(String, String)>> lockdownProbeTargets() async {
  final targets = <(String, String)>[('127.0.0.1', 'loopback'), ('::1', 'loopback')];
  try {
    final interfaces = await NetworkInterface.list(
        includeLoopback: false, includeLinkLocal: true);
    for (final nic in interfaces) {
      for (final a in nic.addresses) {
        var host = a.address;
        if (a.isLinkLocal && a.type == InternetAddressType.IPv6 && !host.contains('%')) {
          host = '$host%${nic.name}';
        }
        targets.add((host, nic.name));
      }
    }
  } catch (_) {}
  return targets;
}

class LockdownProbeScreen extends StatefulWidget {
  const LockdownProbeScreen({super.key});

  @override
  State<LockdownProbeScreen> createState() => _LockdownProbeScreenState();
}

class _LockdownProbeScreenState extends State<LockdownProbeScreen> {
  final _extra = TextEditingController();
  final _port = TextEditingController(text: '$lockdownPort');
  final List<ProbeResult> _results = [];
  bool _running = false;
  DateTime? _ranAt;

  @override
  void dispose() {
    _extra.dispose();
    _port.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final port = int.tryParse(_port.text.trim()) ?? lockdownPort;
    setState(() {
      _running = true;
      _results.clear();
    });
    final targets = await lockdownProbeTargets();
    for (final host in _extra.text.split(RegExp(r'[\s,]+'))) {
      if (host.isNotEmpty) targets.add((host, 'typed'));
    }
    for (final (host, label) in targets) {
      final result = await probeLockdown(host, label, port: port);
      if (!mounted) return;
      setState(() => _results.add(result));
    }
    if (mounted) {
      setState(() {
        _running = false;
        _ranAt = DateTime.now();
      });
    }
  }

  String _report() => [
        'TapTether lockdown probe ${_ranAt?.toIso8601String() ?? ''} port ${_port.text.trim()}',
        ..._results.map((r) => r.toString()),
      ].join('\n');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Lockdown Probe'), actions: [
        IconButton(
          tooltip: 'Copy results',
          icon: const Icon(Icons.copy),
          onPressed: _results.isEmpty
              ? null
              : () => Clipboard.setData(ClipboardData(text: _report())),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(12), children: [
        Row(children: [
          SizedBox(
            width: 90,
            child: TextField(
              controller: _port,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Port', isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _extra,
              decoration: const InputDecoration(
                  labelText: 'Extra addresses (optional)', isDense: true),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: _running ? null : _run,
            child: Text(_running ? 'Probing…' : 'Probe'),
          ),
        ]),
        const SizedBox(height: 8),
        for (final r in _results)
          ListTile(
            dense: true,
            visualDensity: VisualDensity.compact,
            leading: Icon(r.ok ? Icons.check_circle : Icons.cancel,
                color: r.ok ? Colors.green : scheme.error),
            title: Text('${r.label}  ${r.host}'),
            subtitle: Text('${r.outcome} · ${r.ms} ms'),
          ),
      ]),
    );
  }
}
