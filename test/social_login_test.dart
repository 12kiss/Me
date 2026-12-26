import 'package:colombe/services/social_login.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Google ne s’allume que si Supabase l’accepte', () {
    expect(
      SocialLogin.readGoogle('{"external":{"email":true,"google":true}}'),
      isTrue,
    );
    expect(SocialLogin.readGoogle('{"external":{"google":false}}'), isFalse);
    expect(SocialLogin.readGoogle('{}'), isFalse);
    expect(SocialLogin.readGoogle('panne'), isFalse);
  });
}
