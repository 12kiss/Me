import 'package:colombe/services/app_update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('une ancienne version publique n’est jamais proposée', () {
    expect(AppUpdateService.isNewer(null, '15'), isFalse);
    expect(AppUpdateService.isNewer(8, '15'), isFalse);
    expect(AppUpdateService.isNewer(15, '15'), isFalse);
    expect(AppUpdateService.isNewer('16', '15'), isTrue);
    expect(AppUpdateService.isNewer('abc', '15'), isFalse);
  });
}
