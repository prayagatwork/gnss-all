import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'subscription_controller.dart';

import '../data/snapshot/geotagged_photo_saver.dart';
import '../domain/models/gps_fix.dart';

class GeotagCameraScreen extends ConsumerStatefulWidget {
  final GpsFix fix;

  const GeotagCameraScreen({super.key, required this.fix});

  @override
  ConsumerState<GeotagCameraScreen> createState() => _GeotagCameraScreenState();
}

class _GeotagCameraScreenState extends ConsumerState<GeotagCameraScreen> {
  CameraController? _controller;
  Future<void>? _initializeFuture;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _initializeFuture = _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        setState(() => _error = 'No camera was found on this device.');
        return;
      }

      final camera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        camera,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() => _controller = controller);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = 'Could not open the camera: $error');
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (!ref.read(subscriptionProvider).hasSnapshots) return;
    if (controller == null || !controller.value.isInitialized || _saving) {
      return;
    }

    setState(() => _saving = true);
    try {
      final image = await controller.takePicture();
      if (!mounted || !ref.read(subscriptionProvider).hasSnapshots) return;
      final path = await GeotaggedPhotoSaver.save(
        sourcePath: image.path,
        fix: widget.fix,
      );
      if (!mounted) return;
      Navigator.of(context).pop(path);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'Could not save the geotagged photo: $error';
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(subscriptionProvider).hasSnapshots) {
      return Scaffold(
          appBar: AppBar(title: const Text('Geotag Photo')),
          body: const Center(
              child:
                  Text('Saving geotagged photos requires Tier 1 or higher.')));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Geotag Photo')),
      body: FutureBuilder<void>(
        future: _initializeFuture,
        builder: (context, snapshot) {
          final controller = _controller;
          if (_error != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            );
          }
          if (controller == null || !controller.value.isInitialized) {
            return const Center(child: CircularProgressIndicator());
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              Center(child: CameraPreview(controller)),
              Positioned(
                left: 16,
                right: 16,
                bottom: 18,
                child: SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _FixBanner(fix: widget.fix),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _saving ? null : _capture,
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.camera_alt),
                        label: Text(_saving ? 'Saving...' : 'Capture'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FixBanner extends StatelessWidget {
  final GpsFix fix;

  const _FixBanner({required this.fix});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.68),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: DefaultTextStyle(
          style: textTheme.bodySmall!.copyWith(color: Colors.white),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('Lat ${fix.latitudeDeg.toStringAsFixed(6)}'),
              Text('Lon ${fix.longitudeDeg.toStringAsFixed(6)}'),
              Text('Alt MSL ${fix.altitudeM?.toStringAsFixed(2) ?? '--'} m'),
              Text('Acc ${fix.accuracyM.toStringAsFixed(1)} m'),
              Text('Bearing ${fix.headingDeg?.toStringAsFixed(1) ?? '--'} deg'),
              Text('Time ${_formatTime(fix.receivedAtUtc)}'),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTime(DateTime utc) {
    final local = utc.toLocal();
    String pad(int value) => value.toString().padLeft(2, '0');
    return '${pad(local.hour)}:${pad(local.minute)}:${pad(local.second)}';
  }
}
