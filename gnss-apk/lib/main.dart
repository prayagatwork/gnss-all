import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/app_theme.dart';
import 'features/dashboard_screen.dart';
import 'features/gps_session_controller.dart';
import 'features/merge_data_screen.dart';
import 'features/my_location_dialog.dart';
import 'features/satellite_screen.dart';
import 'features/settings_screen.dart';
import 'features/subscription_controller.dart';
import 'features/subscription_screen.dart';
import 'features/waypoints_track_data_screen.dart';

void main() => runApp(const ProviderScope(child: GnssTrackMapApp()));

class GnssTrackMapApp extends StatefulWidget {
  const GnssTrackMapApp({super.key});

  @override
  State<GnssTrackMapApp> createState() => _GnssTrackMapAppState();
}

class _GnssTrackMapAppState extends State<GnssTrackMapApp> {
  AppThemeChoice _theme = AppThemeChoice.redWhite;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'GNSS TrackMap',
      theme: AppTheme.build(_theme),
      home: MainShell(
        currentTheme: _theme,
        onThemeChanged: (choice) => setState(() => _theme = choice),
      ),
    );
  }
}

class MainShell extends ConsumerStatefulWidget {
  final AppThemeChoice currentTheme;
  final ValueChanged<AppThemeChoice> onThemeChanged;

  const MainShell({
    super.key,
    required this.currentTheme,
    required this.onThemeChanged,
  });

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  static const String _logoAsset = 'assets/brand/gnss_trackmap_logo.png';

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(
      () => ref.read(gpsSessionProvider.notifier).initializeGps(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final subscription = ref.watch(subscriptionProvider);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        appBar: AppBar(
          backgroundColor: Theme.of(context).colorScheme.surface,
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          leading: Padding(
            padding: const EdgeInsets.all(10),
            child: Image.asset(_logoAsset, fit: BoxFit.contain),
          ),
          title: const Text(
            'GNSS TrackMap',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          bottom: TabBar(
            labelColor: Theme.of(context).colorScheme.primary,
            unselectedLabelColor: Theme.of(context).colorScheme.onSurface,
            indicatorColor: Theme.of(context).colorScheme.primary,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            labelStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
            unselectedLabelStyle: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
            tabs: const [
              Tab(icon: Icon(Icons.speed), text: 'DASHBOARD'),
              Tab(icon: Icon(Icons.satellite_alt_outlined), text: 'SATELLITES'),
              Tab(icon: Icon(Icons.query_stats), text: 'STATISTICS'),
            ],
          ),
          actions: [
            PopupMenuButton<String>(
              onSelected: (value) => _handleMenu(value),
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'loc',
                  child: ListTile(
                    leading: Icon(Icons.my_location),
                    title: Text('My Location'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                PopupMenuItem(
                  value: 'track',
                  child: ListTile(
                    leading: Icon(Icons.route_outlined),
                    title: Text('Waypoints & Track Data'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                PopupMenuItem(
                  value: 'set',
                  child: ListTile(
                    leading: Icon(Icons.settings_outlined),
                    title: Text('Settings'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                PopupMenuItem(
                  value: 'subscription',
                  child: ListTile(
                      leading: Icon(Icons.workspace_premium_outlined),
                      title: Text('Subscriptions'),
                      contentPadding: EdgeInsets.zero,
                      dense: true),
                ),
                PopupMenuItem(
                  value: 'about',
                  child: ListTile(
                    leading: Icon(Icons.info_outline),
                    title: Text('About'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
              ],
            ),
          ],
        ),
        body: TabBarView(
          children: [
            const DashboardScreen(),
            const SatelliteScreen(),
            subscription.hasStatistics
                ? const StatisticsScreen()
                : const _LockedFeaturePanel(
                    icon: Icons.query_stats,
                    title: 'Statistics locked',
                    message:
                        'Select Tier 1 or higher in Subscriptions to unlock speed and elevation plots.',
                  ),
          ],
        ),
      ),
    );
  }

  Future<void> _handleMenu(String value) async {
    final session = ref.read(gpsSessionProvider);
    final messenger = ScaffoldMessenger.of(context);

    switch (value) {
      case 'loc':
        final fix = session.currentFix;
        if (fix == null) {
          messenger.showSnackBar(
            const SnackBar(content: Text('No valid GPS location yet.')),
          );
          return;
        }
        await showMyLocationDialog(context, fix);
        return;
      case 'track':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const WaypointsTrackDataScreen()),
        );
        return;
      case 'set':
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => SettingsScreen(
              currentTheme: widget.currentTheme,
              onThemeChanged: widget.onThemeChanged,
            ),
          ),
        );
        return;
      case 'merge':
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Merge Data')),
              body: const MergeDataScreen(),
            ),
          ),
        );
        return;
      case 'subscription':
        Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SubscriptionScreen()));
        return;
      case 'about':
        showAboutDialog(
          context: context,
          applicationIcon: Image.asset(
            _logoAsset,
            width: 56,
            height: 56,
            fit: BoxFit.contain,
          ),
          applicationName: 'GNSS TrackMap',
          applicationVersion: '0.2.0',
          children: const [
            Text(
              'GNSS Tracking & Logging Software',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 12),
            Text(
              'Track, visualize and log GNSS location data for mobile '
              'measurement campaigns.',
            ),
            SizedBox(height: 16),
            Text(
              'Key Features',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 8),
            _AboutFeature(
              'Flexible GNSS source: use the device built-in GNSS or connect '
              'an external GNSS receiver.',
            ),
            _AboutFeature(
              'Live route map: the built-in map shows your position and route '
              'track in real time.',
            ),
            _AboutFeature(
              'Automatic logging: saves coordinates to TXT or CSV, exports '
              'tracks to KML and KPZ, and captures geo-tagged camera snapshots.',
            ),
            SizedBox(height: 16),
            Text(
              'Copyright (C) 2026 MAGSEVEN '
              '(MAGSEVEN Engineering Service Pvt. Ltd.) All rights reserved.',
            ),
          ],
        );
        return;
    }
  }
}

class _AboutFeature extends StatelessWidget {
  final String text;

  const _AboutFeature(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('- '),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

class _LockedFeaturePanel extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _LockedFeaturePanel({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
