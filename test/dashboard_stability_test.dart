import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:youssef_tuto14/dashboard_order.dart';
import 'package:youssef_tuto14/screens.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{
      kDashboardOrderKey: <String>[
        'storage',
        'performance',
        'update',
        'network',
        'session',
      ],
    });
  });

  testWidgets('les positions des cartes sont stables entre frame 1 et +1 s',
      (WidgetTester tester) async {
    await DashboardOrderSettings.load();
    expect(
      DashboardOrderSettings.order.value,
      <String>['storage', 'performance', 'update', 'network', 'session'],
    );

    await tester.pumpWidget(const MaterialApp(home: DashboardScreen()));
    await tester.pump();

    final finder = find.text('Performance en direct');
    expect(finder, findsOneWidget);
    final first = tester.getCenter(finder);

    // Le minuteur de la carte dashboard déclenche une vraie mise à jour après
    // une seconde : aucune carte ne doit se décaler.
    await tester.pump(const Duration(seconds: 1));
    final later = tester.getCenter(finder);
    expect(later, first);
  });

  test('un ordre corrompu ne perd aucune carte', () {
    final normalized = DashboardOrderSettings.normalize(<Object?>[
      'storage',
      'inconnu',
      'storage',
    ]);
    expect(normalized.length, kDashboardCardIds.length);
    for (final id in kDashboardCardIds) {
      expect(normalized.contains(id), isTrue);
    }
  });
}
