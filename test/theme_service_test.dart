import 'package:colombe/services/theme_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('les trois thèmes ont des palettes distinctes', () {
    final colors = ColombeTheme.values.map((theme) => theme.theme.colorScheme.primary);
    expect(colors.toSet(), hasLength(3));
  });

  test('le choix est mémorisé et restauré', () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeService.setTheme(ColombeTheme.community);
    ThemeService.selected.value = ColombeTheme.midnight;
    await ThemeService.load();
    expect(ThemeService.selected.value, ColombeTheme.community);
  });
}
