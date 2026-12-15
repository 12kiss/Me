import 'package:flutter_test/flutter_test.dart';

import 'package:colombe/utils/ui_helpers.dart';

void main() {
  test('initialsFor computes initials cleanly', () {
    expect(initialsFor('Alice Martin'), 'AM');
    expect(initialsFor('Jean'), 'J');
    expect(initialsFor('   '), '?');
  });
}
