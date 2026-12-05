import 'package:flutter/material.dart';
import 'package:freeplix/core/theme/app_spacing.dart';
import 'package:freeplix/core/theme/app_theme.dart';
import 'package:freeplix/core/widgets/state_views.dart';
import 'package:freeplix/core/widgets/wordmark.dart';

/// What a visitor outside the allowed regions sees instead of the app.
class RegionBlockedApp extends StatelessWidget {
  const RegionBlockedApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Freeplix',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      home: const RegionBlockedPage(),
    );
  }
}

class RegionBlockedPage extends StatelessWidget {
  const RegionBlockedPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(height: Insets.xxl),
            Wordmark(),
            Expanded(
              child: EmptyView(
                icon: Icons.public_off_rounded,
                eyebrow: 'Not available here',
                message: "Freeplix isn't available in your region yet.",
              ),
            ),
          ],
        ),
      ),
    );
  }
}
