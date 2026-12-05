import 'package:freeplix/app/app.dart';
import 'package:freeplix/app/view/region_blocked_app.dart';
import 'package:freeplix/bootstrap.dart';
import 'package:freeplix/core/config/app_config.dart';
import 'package:freeplix/core/geo/region_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  await bootstrap(() async {
    final prefs = await SharedPreferences.getInstance();
    final gate = RegionGate(
      policy: RegionPolicy.parse(AppConfig.allowedRegions),
      lookup: CountryLookup(),
    );
    return RegionGateView(
      gate: gate,
      // Decided before the first frame, so a blocked visitor never sees the
      // app flash up.
      initial: await gate.check(),
      child: App(preferences: prefs),
    );
  });
}
