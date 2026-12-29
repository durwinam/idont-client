import 'package:flutter_test/flutter_test.dart';
import 'package:idont_client/data.dart';
import 'package:idont_client/map.dart';
import 'package:idont_client/notify.dart';

void main() {
  test('Persian and Arabic digits', () => expect(latinDigits('۱۲۳٤٥٦'), '123456'));
  test('sizes', () {
    expect(bytes(0), '0 B');
    expect(bytes(1536), '1.5 KB');
  });
  test('server place', () {
    expect(placeOf('DE 1'), isNotNull);
    expect(placeOf('node'), isNull);
  });
  test('alerts', () {
    expect(accountAlerts(Subscription([], 100, 100, 0)).single.key, 'full');
    expect(accountAlerts(Subscription([], 0, 0, 1)).single.key, 'expired');
  });
}
