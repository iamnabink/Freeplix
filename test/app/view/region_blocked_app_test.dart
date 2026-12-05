import 'package:flutter_test/flutter_test.dart';
import 'package:freeplix/app/view/region_blocked_app.dart';

void main() {
  testWidgets('RegionBlockedApp tells the visitor the app is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(const RegionBlockedApp());
    expect(find.text('NOT AVAILABLE HERE'), findsOneWidget);
    expect(
      find.text("Freeplix isn't available in your region yet."),
      findsOneWidget,
    );
  });
}
