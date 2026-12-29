import 'dart:async';

import 'package:flutter_network_doctor/flutter_network_doctor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('onCancel emits once and closes', () async {
    final token = NetworkDoctorCancellationToken();
    final events = token.onCancel.length;

    token
      ..cancel()
      ..cancel();

    expect(token.isCancelled, isTrue);
    expect(await events, 1);
  });

  test('onCancel still emits when listened to after cancellation', () async {
    final token = NetworkDoctorCancellationToken()..cancel();

    expect(await token.onCancel.length, 1);
    await expectLater(token.whenCancelled, completes);
  });

  test('a cancelled onCancel subscription receives nothing', () async {
    final token = NetworkDoctorCancellationToken();
    var notified = false;
    final subscription = token.onCancel.listen((_) => notified = true);

    unawaited(subscription.cancel());
    token.cancel();
    await Future<void>.delayed(Duration.zero);

    expect(notified, isFalse);
  });

  test('one token serves every run that shares it', () async {
    final token = NetworkDoctorCancellationToken();
    var notified = 0;
    for (var run = 0; run < 3; run += 1) {
      token.onCancel.listen((_) => notified += 1);
    }

    token.cancel();
    await Future<void>.delayed(Duration.zero);

    expect(notified, 3);
  });
}
