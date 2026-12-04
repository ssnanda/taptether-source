import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:taptether/lockdown_probe_screen.dart';

List<int> frame(String body) {
  final bytes = utf8.encode(body);
  return [
    ...(ByteData(4)..setUint32(0, bytes.length)).buffer.asUint8List(),
    ...bytes,
  ];
}

void main() {
  test('QueryType request is one length-prefixed plist', () {
    final packet = lockdownQueryType();
    final length = ByteData.sublistView(packet, 0, 4).getUint32(0);
    expect(length, packet.length - 4);
    final body = utf8.decode(packet.sublist(4));
    expect(body, contains('<key>Request</key><string>QueryType</string>'));
  });

  test('reply classification', () {
    expect(classifyLockdownReply([]), 'closed without a reply');
    expect(classifyLockdownReply([0, 0]), 'short reply (2 B)');
    expect(classifyLockdownReply(frame('<plist><dict><key>Type</key>'
            '<string>com.apple.mobile.lockdown</string></dict></plist>')),
        'lockdown');
    expect(classifyLockdownReply(frame('<plist/>')), 'reply is not lockdown');
  });

  test('probe reports a silent close and a lockdown answer', () async {
    final silent = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    silent.listen((s) => s.listen((_) => s.destroy()));
    final answer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    answer.listen((s) => s.listen((_) {
          s.add(frame('<plist><dict><key>Type</key>'
              '<string>com.apple.mobile.lockdown</string></dict></plist>'));
        }));
    final closed = await probeLockdown('127.0.0.1', 'test', port: silent.port);
    final ok = await probeLockdown('127.0.0.1', 'test', port: answer.port);
    expect(closed.outcome, 'connected, closed without a reply');
    expect(ok.ok, isTrue);
    await silent.close();
    await answer.close();
  });
}
