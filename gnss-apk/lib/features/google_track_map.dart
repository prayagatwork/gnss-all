import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as google;

import '../core/integration_config.dart';
import '../domain/models/gps_fix.dart';
import '../domain/models/path_point.dart';

class GoogleTrackMap extends StatefulWidget {
  final GpsFix? fix;
  final List<PathPoint> points;
  const GoogleTrackMap({super.key, this.fix, required this.points});
  @override
  State<GoogleTrackMap> createState() => _GoogleTrackMapState();
}

class _GoogleTrackMapState extends State<GoogleTrackMap> {
  google.GoogleMapController? _controller;
  bool _satellite = false;
  bool _focused = false;

  google.LatLng get _center {
    final fix = widget.fix;
    if (fix != null) return google.LatLng(fix.latitudeDeg, fix.longitudeDeg);
    if (widget.points.isNotEmpty) {
      return google.LatLng(
          widget.points.last.latitude, widget.points.last.longitude);
    }
    return const google.LatLng(28.6139, 77.2090);
  }

  @override
  void didUpdateWidget(covariant GoogleTrackMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focused && widget.fix != null && _controller != null) _recenter();
  }

  void _recenter() {
    _focused = widget.fix != null;
    _controller?.animateCamera(google.CameraUpdate.newLatLngZoom(_center, 16));
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final configured = IntegrationConfig.hasGoogleMaps &&
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final route = [
      for (final point in widget.points)
        google.LatLng(point.latitude, point.longitude)
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(fit: StackFit.expand, children: [
        if (configured)
          google.GoogleMap(
            initialCameraPosition:
                google.CameraPosition(target: _center, zoom: 15),
            mapType: _satellite ? google.MapType.hybrid : google.MapType.normal,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: false,
            onMapCreated: (controller) {
              _controller = controller;
              if (widget.fix != null) _recenter();
            },
            markers: {
              if (widget.fix != null || route.isNotEmpty)
                google.Marker(
                    markerId: const google.MarkerId('current'),
                    position: _center),
              if (route.isNotEmpty)
                google.Marker(
                    markerId: const google.MarkerId('start'),
                    position: route.first,
                    infoWindow: const google.InfoWindow(title: 'Start')),
            },
            polylines: {
              if (route.length > 1)
                google.Polyline(
                    polylineId: const google.PolylineId('track'),
                    points: route,
                    color: colors.primary,
                    width: 4)
            },
          )
        else
          ColoredBox(
            color: colors.surfaceContainerHighest,
            child: CustomPaint(
                painter: _RoutePreview(
                    points: widget.points,
                    fix: widget.fix,
                    color: colors.primary,
                    gridColor: colors.outlineVariant)),
          ),
        Positioned(
            left: 12,
            right: 12,
            top: 12,
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!configured)
                const Card(
                    margin: EdgeInsets.zero,
                    child: Padding(
                        padding: EdgeInsets.all(8),
                        child: Text(
                          IntegrationConfig.demoMode
                              ? 'Google Maps demo · route preview only'
                              : 'Google Maps is not configured',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700),
                        ))),
              const SizedBox(height: 6),
              SegmentedButton<bool>(
                style: ButtonStyle(
                    backgroundColor: WidgetStatePropertyAll(
                        colors.surface.withValues(alpha: 0.94))),
                segments: const [
                  ButtonSegment(
                      value: false,
                      label: Text('Road'),
                      icon: Icon(Icons.map_outlined)),
                  ButtonSegment(
                      value: true,
                      label: Text('Satellite'),
                      icon: Icon(Icons.satellite_alt_outlined))
                ],
                selected: {_satellite},
                onSelectionChanged: (selected) =>
                    setState(() => _satellite = selected.first),
              ),
            ])),
        if (!configured)
          Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Card(
                  margin: EdgeInsets.zero,
                  child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        widget.fix == null && widget.points.isEmpty
                            ? 'Waiting for live GNSS. ${_satellite ? 'Satellite' : 'Road'} imagery requires a Google Maps key.'
                            : '${_center.latitude.toStringAsFixed(6)}, ${_center.longitude.toStringAsFixed(6)} · ${_satellite ? 'Satellite' : 'Road'} imagery requires a Google Maps key.',
                        style: const TextStyle(fontSize: 11),
                      )))),
        if (configured)
          Positioned(
              bottom: 16,
              right: 16,
              child: FloatingActionButton.small(
                  heroTag: null,
                  tooltip: 'Focus current location',
                  onPressed: _recenter,
                  child: const Icon(Icons.my_location))),
      ]),
    );
  }
}

class _RoutePreview extends CustomPainter {
  final List<PathPoint> points;
  final GpsFix? fix;
  final Color color;
  final Color gridColor;
  _RoutePreview(
      {required this.points,
      required this.fix,
      required this.color,
      required this.gridColor});

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 32) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = 0.0; y < size.height; y += 32) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final coordinates = [
      for (final point in points) Offset(point.longitude, point.latitude),
      if (fix != null) Offset(fix!.longitudeDeg, fix!.latitudeDeg)
    ];
    if (coordinates.isEmpty) return;
    final minX = coordinates.map((p) => p.dx).reduce(math.min);
    final maxX = coordinates.map((p) => p.dx).reduce(math.max);
    final minY = coordinates.map((p) => p.dy).reduce(math.min);
    final maxY = coordinates.map((p) => p.dy).reduce(math.max);
    final scale = math.min(
        math.max(1.0, size.width - 64) / math.max(0.001, maxX - minX),
        math.max(1.0, size.height - 140) / math.max(0.001, maxY - minY));
    Offset project(Offset p) => Offset(
        size.width / 2 + (p.dx - (minX + maxX) / 2) * scale,
        size.height / 2 - (p.dy - (minY + maxY) / 2) * scale);
    final path = Path()
      ..moveTo(project(coordinates.first).dx, project(coordinates.first).dy);
    for (final coordinate in coordinates.skip(1)) {
      final p = project(coordinate);
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 3
          ..style = PaintingStyle.stroke);
    canvas.drawCircle(project(coordinates.last), 7, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RoutePreview oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.fix != fix ||
      oldDelegate.color != color ||
      oldDelegate.gridColor != gridColor;
}
