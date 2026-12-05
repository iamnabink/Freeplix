import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freeplix/app/view/region_blocked_app.dart';
import 'package:freeplix/core/geo/region_gate.dart';

RegionGate _gate(String Function() country) => RegionGate(
  policy: RegionPolicy.parse('ASIA'),
  lookup: CountryLookup(
    fetch: (url) async => url == 'https://api.country.is/'
        ? {'country': country()}
        : throw Exception('down'),
  ),
);

const _app = Directionality(
  textDirection: TextDirection.ltr,
  child: Text('THE APP'),
);

void main() {
  testWidgets('a blocked visitor is told the app is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(const RegionBlockedApp());
    expect(find.text('NOT AVAILABLE HERE'), findsOneWidget);
    expect(
      find.text("Freeplix isn't available in your region yet."),
      findsOneWidget,
    );
  });

  testWidgets('an unconfirmed region explains itself and offers a retry', (
    tester,
  ) async {
    await tester.pumpWidget(
      const RegionBlockedApp(verdict: RegionVerdict.unknown),
    );
    expect(find.text('CHECKING YOUR REGION'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('switching to a blocked country is caught on return', (
    tester,
  ) async {
    var country = 'NP';
    await tester.pumpWidget(
      RegionGateView(
        gate: _gate(() => country),
        initial: RegionVerdict.allowed,
        recheckEvery: Duration.zero,
        child: _app,
      ),
    );
    expect(find.text('THE APP'), findsOneWidget);

    country = 'US';
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('THE APP'), findsNothing);
    expect(find.text('NOT AVAILABLE HERE'), findsOneWidget);
  });

  testWidgets('Try again lets the visitor in once the region checks out', (
    tester,
  ) async {
    var country = 'US';
    await tester.pumpWidget(
      RegionGateView(
        gate: _gate(() => country),
        initial: RegionVerdict.blocked,
        child: _app,
      ),
    );
    expect(find.text('THE APP'), findsNothing);

    country = 'NP';
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('THE APP'), findsOneWidget);
  });
}
