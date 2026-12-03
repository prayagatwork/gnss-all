import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'features/access_gate.dart';
import 'features/app_theme.dart';
import 'features/dashboard_screen.dart';
import 'features/gps_session_controller.dart';
import 'features/merge_data_screen.dart';
import 'features/my_location_dialog.dart';
import 'features/settings_screen.dart';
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
      home: AccessGate(
        child: MainShell(
          currentTheme: _theme,
          onThemeChanged: (choice) => setState(() => _theme = choice),
        ),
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
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar: AppBar(
        leading: Padding(
          padding: const EdgeInsets.all(10),
          child: Image.asset(_logoAsset, fit: BoxFit.contain),
        ),
        title: const Text(
          'GNSS TrackMap',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
                value: 'merge',
                child: ListTile(
                  leading: Icon(Icons.merge_type),
                  title: Text('Merge Data'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                ),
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
      body: const DashboardScreen(),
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
          MaterialPageRoute(
            builder: (_) => const WaypointsTrackDataScreen(),
          ),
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
          applicationVersion: 'Version 1.0',
          children: const [
            SizedBox(width: 420),
            Text(
              'GNSS Tracking, Logging & FROG Data Merge Software',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            SizedBox(height: 12),
            Text(
              'Track, visualize, log and merge GNSS location data for mobile '
              'measurement campaigns. The software works independently of the '
              'FROG software and merges accurate position and time directly '
              'into your FROG files.',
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
              'Automatic logging: saves coordinates and geo-tagged camera '
              'snapshots to .txt, .kml and .kmz files.',
            ),
            _AboutFeature(
              'GNSS to FROG merge: matches GPS logs to FROG measurements by '
              'time and writes latitude, longitude and altitude into the '
              'original file, which is never modified.',
            ),
            SizedBox(height: 16),
            Text(
              'Copyright (C) 2026 MAGSEVEN '
              '(MAGSEVEN Engineering Service Pvt. Ltd.) All rights reserved.',
            ),
            SizedBox(height: 8),
            Text(
              'Fidas is a registered trademark of its respective owner. This '
              'software is independent of, and not affiliated with, the FROG '
              'software or its manufacturer.',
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
