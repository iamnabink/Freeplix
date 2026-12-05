import 'dart:async';

import 'package:flutter/material.dart';
import 'package:freeplix/core/geo/region_gate.dart';
import 'package:freeplix/core/theme/app_spacing.dart';
import 'package:freeplix/core/theme/app_theme.dart';
import 'package:freeplix/core/widgets/state_views.dart';
import 'package:freeplix/core/widgets/wordmark.dart';

/// Shows [child] only while [gate] allows this visitor.
///
/// The verdict from launch is checked again whenever the app comes back to
/// the foreground — on the web, when the tab regains focus — so switching VPN
/// mid-session doesn't keep the app open.
class RegionGateView extends StatefulWidget {
  const RegionGateView({
    required this.gate,
    required this.initial,
    required this.child,
    this.recheckEvery = const Duration(seconds: 20),
    super.key,
  });

  final RegionGate gate;
  final RegionVerdict initial;
  final Widget child;

  /// The shortest gap between two foreground re-checks, so flicking between
  /// tabs doesn't send a lookup each time.
  final Duration recheckEvery;

  @override
  State<RegionGateView> createState() => _RegionGateViewState();
}

class _RegionGateViewState extends State<RegionGateView>
    with WidgetsBindingObserver {
  late RegionVerdict _verdict = widget.initial;
  DateTime _checkedAt = DateTime.now();
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (DateTime.now().difference(_checkedAt) < widget.recheckEvery) return;
    unawaited(_recheck());
  }

  Future<void> _recheck() async {
    if (_checking || widget.gate.isOpen) return;
    setState(() => _checking = true);
    final verdict = await widget.gate.check();
    if (!mounted) return;
    setState(() {
      _verdict = verdict;
      _checkedAt = DateTime.now();
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_verdict == RegionVerdict.allowed) return widget.child;
    return RegionBlockedApp(
      verdict: _verdict,
      onRetry: _checking ? null : _recheck,
    );
  }
}

/// What a visitor outside the allowed regions sees instead of the app.
class RegionBlockedApp extends StatelessWidget {
  const RegionBlockedApp({
    this.verdict = RegionVerdict.blocked,
    this.onRetry,
    super.key,
  });

  final RegionVerdict verdict;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Freeplix',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.dark,
      home: RegionBlockedPage(verdict: verdict, onRetry: onRetry),
    );
  }
}

class RegionBlockedPage extends StatelessWidget {
  const RegionBlockedPage({
    this.verdict = RegionVerdict.blocked,
    this.onRetry,
    super.key,
  });

  final RegionVerdict verdict;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final unknown = verdict == RegionVerdict.unknown;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: Insets.xxl),
            const Wordmark(),
            Expanded(
              child: EmptyView(
                icon: unknown
                    ? Icons.travel_explore_rounded
                    : Icons.public_off_rounded,
                eyebrow: unknown
                    ? 'Checking your region'
                    : 'Not available here',
                message: unknown
                    ? "We couldn't confirm where you're visiting from. "
                          'If you use an ad blocker, allow this site and try '
                          'again.'
                    : "Freeplix isn't available in your region yet.",
                action: FilledButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
