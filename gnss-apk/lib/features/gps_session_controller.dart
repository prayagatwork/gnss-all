import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/gps_error_message.dart';
import '../data/location/elevation_service.dart';
import '../data/location/android_gnss_platform.dart';
import '../data/location/nmea_parser.dart';
import '../data/location/external_gnss_receiver.dart';
import '../data/logging/live_txt_logger.dart';
import '../data/logging/track_file_repository.dart';
import '../domain/models/gps_fix.dart';
import '../domain/models/path_point.dart';
import '../domain/models/satellite_reading.dart';
import 'subscription_controller.dart';

class GpsSessionController extends StateNotifier<GpsSessionState> {
  final bool Function() _canSaveData;
  final DateTime Function() _now;
  Timer? _satelliteExpiryTimer;

  GpsSessionController({bool Function()? canSaveData, DateTime Function()? now})
      : _canSaveData = canSaveData ?? (() => true),
        _now = now ?? (() => DateTime.now().toUtc()),
        super(GpsSessionState.initial()) {
    _preferencesLoaded = _loadPreferences();
    _satelliteExpiryTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final now = _now();
      final live = state.satellites
          .where((satellite) =>
              now.difference(satellite.observedAtUtc) <
              NmeaParser.satelliteMaxAge)
          .toList(growable: false);
      if (live.length != state.satellites.length) {
        state = state.copyWith(satellites: live);
      }
    });
  }

  void savingPermissionChanged() {
    if (!_canSaveData()) {
      state = state.copyWith(
          savedLogPath: '',
          logLocked: false,
          statusMessage:
              'Live preview only. Tier 1 or higher is required to save data.');
    }
  }

  late final Future<void> _preferencesLoaded;
  StreamSubscription<Position>? _positionSubscription;
  StreamSubscription<GpsFix>? _externalSubscription;
  StreamSubscription<List<SatelliteReading>>? _satelliteSubscription;
  ExternalGnssReceiver? _externalReceiver;
  Timer? _durationTimer;
  Timer? _timeWaypointTimer;
  final Stopwatch _recordingStopwatch = Stopwatch();
  Future<void> _writeQueue = Future<void>.value();
  final ElevationService _elevationService = ElevationService();

  DateTime? _lastPointAt;

  // Tracking variables for manual Speed and Bearing calculation
  Position? _previousPosition;
  DateTime? _previousPositionAt;
  double? _lastCalculatedSpeedKmh;
  double? _lastCalculatedBearingDeg;

  DateTime? _lastObservedAt;
  double? _lastObservedLatitude;
  double? _lastObservedLongitude;
  bool _initializing = false;

  // High-accuracy distance calculator
  final Distance _distanceCalculator = const Distance();

  static const _logStorageKey = 'gps_log_storage';
  static const _exportFormatKey = 'gps_export_format';
  static const _measurementUnitsKey = 'gps_measurement_units';
  static const _gnssSourceKey = 'gnss_source';
  static const _externalConnectionKey = 'external_gnss_connection';
  static const _externalAddressKey = 'external_gnss_address';
  static const _externalBaudKey = 'external_gnss_baud';

  Future<void> initializeGps() async {
    if (_initializing) return;
    _initializing = true;
    await _preferencesLoaded;
    await _stopLiveSources();

    state = state.copyWith(
      gpsStatus: GpsStatus.requestingPermission,
      satellites: const [],
      statusMessage: state.gnssSource == GnssSource.external
          ? 'Opening external GNSS receiver...'
          : 'Checking location access...',
    );

    try {
      if (state.gnssSource == GnssSource.external) {
        await _initializeExternalGnss();
        return;
      }
      await _initializeDeviceGps();
    } catch (error) {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage: gpsErrorMessage(error),
      );
    } finally {
      _initializing = false;
    }
  }

  Future<void> _initializeDeviceGps() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      state = state.copyWith(
        gpsStatus: GpsStatus.serviceDisabled,
        statusMessage:
            'Location services are turned off. Enable them in device settings.',
      );
      return;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied) {
      state = state.copyWith(
        gpsStatus: GpsStatus.permissionDenied,
        statusMessage: 'Location permission was denied.',
      );
      return;
    }
    if (permission == LocationPermission.deniedForever) {
      state = state.copyWith(
        gpsStatus: GpsStatus.permissionDeniedForever,
        statusMessage:
            'Location access is blocked. Enable precise location in device settings.',
      );
      return;
    }

    state = state.copyWith(
      gpsStatus: GpsStatus.locating,
      statusMessage: 'Acquiring hardware GNSS signal (Requires clear sky)...',
    );

    // Force high accuracy to demand the hardware GNSS chip
    const settings = LocationSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
    );

    if (AndroidGnssPlatform.isSupported) {
      _satelliteSubscription = AndroidGnssPlatform.satellites.listen(
        (satellites) {
          if (mounted) state = state.copyWith(satellites: satellites);
        },
        onError: (_) {
          if (mounted) state = state.copyWith(satellites: const []);
        },
      );
    }

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: settings,
    ).listen(
      (position) => unawaited(_consumePosition(position)),
      onError: (Object error) {
        state = state.copyWith(
          gpsStatus: GpsStatus.error,
          statusMessage: gpsErrorMessage(error),
        );
      },
    );
  }

  Future<void> _initializeExternalGnss() async {
    final ports = state.externalConnection == ExternalGnssConnection.bluetooth
        ? await ExternalGnssReceiver.pairedBluetoothReceivers()
        : await ExternalGnssReceiver.usbReceivers();
    final configuredPort = state.externalAddress.trim();
    final portName = configuredPort.isNotEmpty &&
            (ports.isEmpty || ports.any((port) => port.name == configuredPort))
        ? configuredPort
        : ports.isEmpty
            ? null
            : ports.first.name;

    if (portName == null || portName.isEmpty) {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage:
            'No external GNSS serial port found. Connect the receiver and retry.',
      );
      return;
    }

    final baudRate = int.tryParse(state.externalBaud.trim()) ?? 9600;
    final receiver = await ExternalGnssReceiver.connect(
      portName: portName,
      baudRate: baudRate,
      bluetooth: state.externalConnection == ExternalGnssConnection.bluetooth,
    );
    _externalReceiver = receiver;
    state = state.copyWith(
      externalAddress: portName,
      externalBaud: baudRate.toString(),
      gpsStatus: GpsStatus.locating,
      statusMessage:
          'Listening for NMEA data on $portName at $baudRate baud...',
    );

    _externalSubscription = receiver.fixes.listen(
      _consumeExternalFix,
      onError: (Object error) {
        state = state.copyWith(
          gpsStatus: GpsStatus.error,
          satellites: const [],
          statusMessage: 'External GNSS failed: $error',
        );
      },
      onDone: () {
        if (state.gnssSource != GnssSource.external) return;
        state = state.copyWith(
          gpsStatus: GpsStatus.error,
          satellites: const [],
          statusMessage: 'External GNSS receiver disconnected.',
        );
      },
    );
    _satelliteSubscription = receiver.satellites.listen(
      (satellites) {
        state = state.copyWith(satellites: satellites);
      },
      onError: (_) {
        state = state.copyWith(satellites: const []);
      },
    );
  }

  Future<void> openLocationSettings() async {
    try {
      if (state.gpsStatus == GpsStatus.permissionDeniedForever) {
        await Geolocator.openAppSettings();
      } else {
        await Geolocator.openLocationSettings();
      }
    } catch (error) {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage: gpsErrorMessage(error),
      );
    }
  }

  Future<void> _consumePosition(Position position) async {
    if (!mounted || state.gnssSource != GnssSource.device) return;
    final receivedAtUtc = _validPositionTimestamp(position.timestamp);

    // 1. Check Altitude
    final hardwareAltitudeM = validAltitudeOrNull(position.altitude);
    final fallbackAltitudeM = hardwareAltitudeM == null
        ? await _elevationService.lookupMslMeters(
            latitude: position.latitude,
            longitude: position.longitude,
          )
        : null;

    // A source switch can finish while an elevation lookup is still pending.
    if (!mounted || state.gnssSource != GnssSource.device) return;
    final altitudeM = hardwareAltitudeM ?? fallbackAltitudeM;

    // 2. Failsafe for Speed and Bearing (Heading)
    double? finalSpeedKmh;
    double? finalBearingDeg;
    String? bearingError;

    final previousPosition = _previousPosition;
    final previousPositionAt = _previousPositionAt;
    if (previousPosition != null && previousPositionAt != null) {
      final prevLatLng =
          LatLng(previousPosition.latitude, previousPosition.longitude);
      final currLatLng = LatLng(position.latitude, position.longitude);

      final distanceMeters =
          _distanceCalculator.as(LengthUnit.Meter, prevLatLng, currLatLng);
      final timeDiffSeconds =
          receivedAtUtc.difference(previousPositionAt).inMilliseconds / 1000;

      // Mathematical Speed (if moved)
      if (timeDiffSeconds > 0) {
        final speedMps = distanceMeters / timeDiffSeconds;
        _lastCalculatedSpeedKmh = speedMps * 3.6; // Convert m/s to km/h
      }

      // Mathematical Bearing (only calculate if we actually moved more than 0.5 meters to prevent jitter)
      if (distanceMeters > 0.5) {
        try {
          final course = _distanceCalculator.bearing(prevLatLng, currLatLng);
          final calculatedBearing = compassBearingOrNull(course);
          if (calculatedBearing == null) {
            bearingError =
                'Bearing unavailable: fallback calculation returned an invalid value.';
          } else {
            _lastCalculatedBearingDeg = calculatedBearing;
          }
        } catch (_) {
          bearingError =
              'Bearing unavailable: fallback calculation failed in the map library.';
        }
      }
    }

    // Windows location providers often report heading=0 with no heading
    // accuracy, even when they have no compass. Prefer our GPS course in that
    // case, and only trust hardware heading when its accuracy is available.
    finalSpeedKmh = (position.speed.isFinite && position.speed > 0)
        ? (position.speed * 3.6)
        : (_lastCalculatedSpeedKmh ?? 0.0);

    final hardwareHeading = validHardwareHeadingOrNull(
      position.heading,
      position.headingAccuracy,
    );
    finalBearingDeg = hardwareHeading ?? _lastCalculatedBearingDeg;
    if (finalBearingDeg == null) {
      bearingError ??=
          'Bearing unavailable: hardware heading is missing and fallback needs movement.';
    }

    // Save current position for the next calculation
    _previousPosition = position;
    _previousPositionAt = receivedAtUtc;

    final fix = GpsFix(
      receivedAtUtc: receivedAtUtc,
      latitudeDeg: position.latitude,
      longitudeDeg: position.longitude,
      altitudeM: altitudeM,
      speedKmh: finalSpeedKmh,
      headingDeg: finalBearingDeg,
      bearingError: finalBearingDeg == null ? bearingError : null,
      accuracyM: position.accuracy,
      altitudeAccuracyM:
          (position.altitudeAccuracy > 0) ? position.altitudeAccuracy : null,
      speedAccuracyKmh:
          (position.speedAccuracy > 0) ? (position.speedAccuracy * 3.6) : null,
      headingAccuracyDeg:
          (position.headingAccuracy > 0) ? position.headingAccuracy : null,
      sourceMode: fallbackAltitudeM == null ? 'device' : 'device+internet',
    );

    state = state.copyWith(
      currentFix: fix,
      satellites: state.satellites,
      gpsStatus: GpsStatus.receiving,
      statusMessage: [
        'Hardware GNSS Active',
        if (fallbackAltitudeM != null) 'Internet MSL elevation fallback',
        if (fix.bearingError != null) fix.bearingError!,
      ].join(' • '),
    );

    _appendPointIfNeeded(fix);
  }

  void _consumeExternalFix(GpsFix fix) {
    if (!mounted || state.gnssSource != GnssSource.external) return;
    state = state.copyWith(
      currentFix: fix,
      satellites: state.satellites,
      gpsStatus: GpsStatus.receiving,
      statusMessage: [
        'External GNSS Active',
        if (fix.altitudeM == null) 'No altitude in latest NMEA fix',
        if (fix.headingDeg == null) 'No course in latest NMEA fix',
      ].join(' • '),
    );

    _appendPointIfNeeded(fix);
  }

  Future<void> startRecording(
    RecordMode mode,
    double value,
    bool filterByAccuracy,
    double requiredAccuracyM,
  ) async {
    _lastPointAt = null;
    _clearLastObservation();
    final oldPath = state.savedLogPath;
    if (oldPath != null && oldPath.isNotEmpty && !state.logLocked) {
      await _writeQueue;
    }

    String? logPath;
    try {
      if (_canSaveData()) {
        logPath = await LiveTxtLogger.start(
          format: state.exportFormat,
          storage: state.logStorage,
        );
      }
    } catch (error) {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage: 'Could not create the TXT file: $error',
      );
      return;
    }
    _durationTimer?.cancel();
    _recordingStopwatch
      ..reset()
      ..start();
    _durationTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _publishRecordingDuration(),
    );
    _startTimeWaypointTimer(mode, value);

    state = state.copyWith(
      isRecording: true,
      isPaused: false,
      recordMode: mode,
      recordEvery: value,
      filterByAccuracy: filterByAccuracy,
      requiredAccuracyM: requiredAccuracyM,
      pathPoints: [],
      totalDistance: 0.0,
      totalDuration: Duration.zero,
      movementDuration: Duration.zero,
      savedLogPath: logPath ?? '',
      logLocked: false,
    );

    final fix = state.currentFix;
    if (fix != null) _appendPointIfNeeded(fix, force: true);
  }

  void togglePause() {
    _clearLastObservation();
    final willPause = !state.isPaused;
    if (willPause) {
      _recordingStopwatch.stop();
      _timeWaypointTimer?.cancel();
    } else {
      _recordingStopwatch.start();
      _startTimeWaypointTimer(state.recordMode, state.recordEvery);
    }
    state = state.copyWith(
      isPaused: willPause,
      totalDuration: _recordingStopwatch.elapsed,
    );
  }

  Future<void> stopRecording() async {
    _recordingStopwatch.stop();
    _durationTimer?.cancel();
    _timeWaypointTimer?.cancel();
    state = state.copyWith(
      isRecording: false,
      isPaused: false,
      totalDuration: _recordingStopwatch.elapsed,
    );
    _clearLastObservation();
    await _writeQueue;
  }

  Future<bool> addWaypoint() async {
    final fix = state.currentFix;
    if (fix == null || state.logLocked) return false;
    final recordedFix = _fixForRecordedPoint(fix);

    var logPath = state.savedLogPath;
    if (_canSaveData() && (logPath == null || logPath.isEmpty)) {
      logPath = await LiveTxtLogger.start(
        format: state.exportFormat,
        storage: state.logStorage,
      );
      state = state.copyWith(savedLogPath: logPath ?? '');
    }

    final previous = state.pathPoints.isEmpty ? null : state.pathPoints.last;
    final distance = previous == null
        ? 0.0
        : _distanceCalculator.as(
            LengthUnit.Meter,
            LatLng(previous.latitude, previous.longitude),
            LatLng(recordedFix.latitudeDeg, recordedFix.longitudeDeg),
          );

    final point = _pointFromFix(recordedFix);
    state = state.copyWith(
      pathPoints: [...state.pathPoints, point],
      totalDistance: state.totalDistance + distance,
    );

    _lastPointAt = point.timestamp;
    if (logPath != null) {
      _queuePointWrite(point, [...state.pathPoints]);
      await _writeQueue;
    }
    return true;
  }

  Future<String?> saveLog() async {
    await _writeQueue;
    if (!_canSaveData()) return null;
    final path = state.savedLogPath;
    if (path == null || path.isEmpty || state.pathPoints.isEmpty) return null;
    _recordingStopwatch.stop();
    _durationTimer?.cancel();
    state = state.copyWith(
      logLocked: true,
      isRecording: false,
      isPaused: false,
      totalDuration: _recordingStopwatch.elapsed,
    );
    return path;
  }

  Future<void> prepareForCloudSync() async {
    if (state.isRecording) {
      await stopRecording();
    }
    if (state.pathPoints.isNotEmpty) {
      await saveLog();
    } else {
      await _writeQueue;
    }
  }

  void clearSyncedLocalState() {
    _lastPointAt = null;
    _clearLastObservation();
    _durationTimer?.cancel();
    _timeWaypointTimer?.cancel();
    _recordingStopwatch
      ..stop()
      ..reset();
    state = state.copyWith(
      pathPoints: [],
      totalDistance: 0.0,
      totalDuration: Duration.zero,
      movementDuration: Duration.zero,
      savedLogPath: '',
      logLocked: false,
      isRecording: false,
      isPaused: false,
    );
  }

  Future<String?> trackExportPathForSharing({String extension = 'kml'}) async {
    await _writeQueue;
    if (!_canSaveData()) return null;
    final path = state.savedLogPath;
    if (path == null || path.isEmpty || state.pathPoints.isEmpty) return null;
    if (extension == 'txt') return path;
    await TrackFileRepository.writeTrackExports(
      logPath: path,
      points: state.pathPoints,
    );
    final exportPath = path.replaceFirst(
      RegExp(r'\.[^.\\/]+$'),
      '.$extension',
    );
    return exportPath;
  }

  Future<void> clearLog() async {
    await _writeQueue;
    final path = state.savedLogPath;
    if (path != null && path.isNotEmpty && !state.logLocked) {
      await LiveTxtLogger.delete(path);
      await TrackFileRepository.deleteCompanionExports(path);
    }
    _lastPointAt = null;
    _clearLastObservation();
    _durationTimer?.cancel();
    _timeWaypointTimer?.cancel();
    _recordingStopwatch
      ..stop()
      ..reset();
    state = state.copyWith(
      pathPoints: [],
      totalDistance: 0.0,
      totalDuration: Duration.zero,
      movementDuration: Duration.zero,
      savedLogPath: '',
      logLocked: false,
      isRecording: false,
      isPaused: false,
    );
  }

  void _appendPointIfNeeded(GpsFix fix, {bool force = false}) {
    if (!state.isRecording || state.isPaused || state.logLocked) return;

    // IMPORTANT: If user required 10m accuracy, but fix accuracy is 50m, it drops the point!
    // On the proprietary tablet outside, accuracy will be ~3-5m, so this will pass perfectly.
    if (state.filterByAccuracy && fix.accuracyM > state.requiredAccuracyM) {
      return;
    }

    final recordedFix = _fixForRecordedPoint(fix);
    final now = recordedFix.receivedAtUtc;
    _recordObservation(now,
        latitude: recordedFix.latitudeDeg, longitude: recordedFix.longitudeDeg);

    final previous = state.pathPoints.isEmpty ? null : state.pathPoints.last;
    final distanceToLast = previous == null
        ? 0.0
        : _distanceCalculator.as(
            LengthUnit.Meter,
            LatLng(previous.latitude, previous.longitude),
            LatLng(recordedFix.latitudeDeg, recordedFix.longitudeDeg),
          );

    var shouldAdd = force || previous == null;

    if (!shouldAdd && state.recordMode == RecordMode.time) {
      final last = _lastPointAt ?? previous.timestamp;
      final requiredMs = (state.recordEvery * 1000).round();
      final elapsedMs = now.difference(last).inMilliseconds.abs();
      shouldAdd = elapsedMs + _timeRecordToleranceMs(requiredMs) >= requiredMs;
    }

    if (!shouldAdd && state.recordMode == RecordMode.distance) {
      shouldAdd = distanceToLast >= state.recordEvery;
    }

    if (!shouldAdd) return;

    final point = _pointFromFix(recordedFix);
    state = state.copyWith(
      pathPoints: [...state.pathPoints, point],
      totalDistance: state.totalDistance +
          distanceToLast, // Accurately updates total path distance!
    );
    _lastPointAt = now;
    _queuePointWrite(point, [...state.pathPoints]);
  }

  GpsFix _fixForRecordedPoint(GpsFix fix) {
    return fix.copyWith(receivedAtUtc: DateTime.now().toUtc());
  }

  int _timeRecordToleranceMs(int requiredMs) {
    if (requiredMs <= 0) return 0;
    return (requiredMs * 0.1).round().clamp(20, 100);
  }

  PathPoint _pointFromFix(GpsFix fix) => PathPoint(
        timestamp: fix.receivedAtUtc,
        latitude: fix.latitudeDeg,
        longitude: fix.longitudeDeg,
        altitude: fix.altitudeM,
        speed: fix.speedKmh,
        bearing: fix.headingDeg,
        sourceMode: fix.sourceMode,
      );

  void _queuePointWrite(PathPoint point, List<PathPoint> points) {
    final path = state.savedLogPath;
    if (path == null || path.isEmpty) return;
    _writeQueue = _writeQueue.then((_) async {
      if (!_canSaveData()) return;
      try {
        await LiveTxtLogger.append(path, point, format: state.exportFormat);
        await TrackFileRepository.writeTrackExports(
          logPath: path,
          points: points,
        );
      } catch (error) {
        state = state.copyWith(statusMessage: 'TXT write failed: $error');
      }
    });
  }

  void _startTimeWaypointTimer(RecordMode mode, double everySeconds) {
    _timeWaypointTimer?.cancel();
    if (mode != RecordMode.time || everySeconds <= 0) return;
    final intervalMs = (everySeconds * 1000).round().clamp(250, 86400000);
    _timeWaypointTimer = Timer.periodic(
      Duration(milliseconds: intervalMs),
      (_) {
        final fix = state.currentFix;
        if (fix == null || !state.isRecording || state.isPaused) return;
        _appendPointIfNeeded(fix);
      },
    );
  }

  void debugSetCurrentFixForTesting(GpsFix fix) {
    state = state.copyWith(
      currentFix: fix,
      satellites: state.satellites,
    );
  }

  Future<void> setLogStorage(GpsLogStorage storage) async {
    state = state.copyWith(logStorage: storage);
    await _savePreference(_logStorageKey, storage.name);
  }

  Future<void> setExportFormat(LiveLogFormat format) async {
    state = state.copyWith(exportFormat: format);
    await _savePreference(_exportFormatKey, format.name);
  }

  Future<void> setMeasurementUnits(MeasurementUnits units) async {
    state = state.copyWith(measurementUnits: units);
    await _savePreference(_measurementUnitsKey, units.name);
  }

  Future<void> setGnssSource(
    GnssSource source, {
    bool connectNow = true,
  }) async {
    if (state.gnssSource == source) return;
    state = state.copyWith(
      gnssSource: source,
      satellites: const [],
      statusMessage: source == GnssSource.external
          ? 'External GNSS selected. Use Test or Start external GNSS when ready.'
          : 'Device GPS selected.',
    );
    await _savePreference(_gnssSourceKey, source.name);
    if (connectNow) await initializeGps();
  }

  Future<void> setExternalConnection(ExternalGnssConnection connection) async {
    state = state.copyWith(externalConnection: connection);
    await _savePreference(_externalConnectionKey, connection.name);
  }

  Future<void> setExternalAddress(String address) async {
    state = state.copyWith(externalAddress: address);
    await _savePreference(_externalAddressKey, address.trim());
  }

  Future<void> setExternalBaud(String baud) async {
    state = state.copyWith(externalBaud: baud);
    await _savePreference(_externalBaudKey, baud.trim());
  }

  List<ExternalSerialPortInfo> externalPorts() =>
      ExternalGnssReceiver.availablePorts();

  Future<List<ExternalSerialPortInfo>> refreshExternalPorts() =>
      state.externalConnection == ExternalGnssConnection.bluetooth
          ? ExternalGnssReceiver.pairedBluetoothReceivers()
          : ExternalGnssReceiver.usbReceivers();

  Future<void> testExternalGnssConnection() async {
    await _preferencesLoaded;
    if (_externalReceiver != null) {
      state = state.copyWith(
          statusMessage:
              'Receiver is already connected. See Dashboard and Satellites for live data.');
      return;
    }
    final portName = state.externalAddress.trim();
    if (portName.isEmpty) {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage: 'Select or enter an external GNSS port first.',
      );
      return;
    }

    final baudRate = int.tryParse(state.externalBaud.trim()) ?? 9600;
    ExternalGnssReceiver? receiver;
    StreamSubscription<GpsFix>? subscription;
    final completer = Completer<void>();
    final previousStatus = state.gpsStatus;
    final previousMessage = state.statusMessage;

    state = state.copyWith(
      statusMessage: 'Testing $portName at $baudRate baud...',
    );

    try {
      receiver = await ExternalGnssReceiver.connect(
        portName: portName,
        baudRate: baudRate,
        bluetooth: state.externalConnection == ExternalGnssConnection.bluetooth,
      );
      subscription = receiver.fixes.listen(
        (fix) {
          if (!completer.isCompleted) {
            state = state.copyWith(
              statusMessage:
                  'External GNSS test OK: ${fix.latitudeDeg.toStringAsFixed(6)}, ${fix.longitudeDeg.toStringAsFixed(6)}',
            );
            completer.complete();
          }
        },
        onError: (Object error) {
          if (!completer.isCompleted) {
            state = state.copyWith(
              gpsStatus: GpsStatus.error,
              statusMessage: 'External GNSS test failed: $error',
            );
            completer.complete();
          }
        },
      );
      await completer.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage:
            'Connected to $portName, but no valid NMEA fix arrived within 8 seconds.',
      );
    } catch (error) {
      state = state.copyWith(
        gpsStatus: GpsStatus.error,
        statusMessage: 'External GNSS test failed: $error',
      );
    } finally {
      await subscription?.cancel();
      await receiver?.close();
      if (state.gpsStatus != GpsStatus.error &&
          state.statusMessage.startsWith('Testing ')) {
        state = state.copyWith(
          gpsStatus: previousStatus,
          statusMessage: previousMessage,
        );
      }
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final logStorage = _enumByName(
        GpsLogStorage.values,
        preferences.getString(_logStorageKey),
      );
      final exportFormat = _enumByName(
        LiveLogFormat.values,
        preferences.getString(_exportFormatKey),
      );
      final measurementUnits = _enumByName(
        MeasurementUnits.values,
        preferences.getString(_measurementUnitsKey),
      );
      final gnssSource = _enumByName(
        GnssSource.values,
        preferences.getString(_gnssSourceKey),
      );
      final externalConnection = _enumByName(
        ExternalGnssConnection.values,
        preferences.getString(_externalConnectionKey),
      );

      state = state.copyWith(
        logStorage: logStorage,
        exportFormat: exportFormat,
        measurementUnits: measurementUnits,
        gnssSource: gnssSource,
        externalConnection: externalConnection,
        externalAddress:
            preferences.getString(_externalAddressKey) ?? state.externalAddress,
        externalBaud:
            preferences.getString(_externalBaudKey) ?? state.externalBaud,
      );
    } catch (_) {
      // Preferences are non-critical; defaults remain valid.
    }
  }

  Future<void> _savePreference(String key, String value) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(key, value);
    } catch (_) {
      state = state.copyWith(
        statusMessage: 'Setting changed, but could not be saved.',
      );
    }
  }

  T? _enumByName<T extends Enum>(List<T> values, String? name) {
    if (name == null) return null;
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  void _recordObservation(
    DateTime timestamp, {
    required double latitude,
    required double longitude,
  }) {
    final previousTimestamp = _lastObservedAt;
    final previousLatitude = _lastObservedLatitude;
    final previousLongitude = _lastObservedLongitude;
    if (previousTimestamp != null &&
        previousLatitude != null &&
        previousLongitude != null) {
      final interval = timestamp.difference(previousTimestamp).abs();
      final moved =
          latitude != previousLatitude || longitude != previousLongitude;
      final remainingMovementTime =
          _recordingStopwatch.elapsed - state.movementDuration;
      final countedInterval = remainingMovementTime.isNegative
          ? Duration.zero
          : interval > remainingMovementTime
              ? remainingMovementTime
              : interval;
      state = state.copyWith(
        movementDuration:
            state.movementDuration + (moved ? countedInterval : Duration.zero),
      );
    }
    _lastObservedAt = timestamp;
    _lastObservedLatitude = latitude;
    _lastObservedLongitude = longitude;
  }

  void _clearLastObservation() {
    _lastObservedAt = null;
    _lastObservedLatitude = null;
    _lastObservedLongitude = null;
  }

  DateTime _validPositionTimestamp(DateTime timestamp) {
    final utc = timestamp.toUtc();
    if (utc.year < 2000) return DateTime.now().toUtc();
    final now = DateTime.now().toUtc();
    if (utc.isAfter(now.add(const Duration(minutes: 5)))) return now;
    return utc;
  }

  void _publishRecordingDuration() {
    if (!state.isRecording) return;
    state = state.copyWith(totalDuration: _recordingStopwatch.elapsed);
  }

  @override
  void dispose() {
    _durationTimer?.cancel();
    _timeWaypointTimer?.cancel();
    _satelliteExpiryTimer?.cancel();
    unawaited(_stopLiveSources());
    _elevationService.close();
    super.dispose();
  }

  Future<void> _stopLiveSources() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;
    await _externalSubscription?.cancel();
    _externalSubscription = null;
    await _satelliteSubscription?.cancel();
    _satelliteSubscription = null;
    await _externalReceiver?.close();
    _externalReceiver = null;
  }
}

double compassBearing(double value) {
  final bearing = compassBearingOrNull(value);
  if (bearing == null) {
    throw ArgumentError.value(value, 'value', 'Bearing must be finite.');
  }
  return bearing;
}

double? compassBearingOrNull(double value) {
  if (!value.isFinite) return null;
  final bearing = value % 360;
  return bearing < 0 ? bearing + 360 : bearing;
}

double? validHardwareHeadingOrNull(double heading, double headingAccuracy) {
  if (!heading.isFinite || heading < 0 || heading >= 360) return null;
  if (headingAccuracy.isFinite && headingAccuracy > 0) {
    return compassBearing(heading);
  }

  // Some Windows drivers report headingAccuracy as 0/-1 when unsupported.
  // In that case heading=0 is commonly just "missing", while a non-zero
  // heading is still useful if the provider supplies one.
  if (heading > 0) return compassBearing(heading);
  return null;
}

class GpsSessionState {
  final GpsStatus gpsStatus;
  final GpsFix? currentFix;
  final List<PathPoint> pathPoints;
  final bool isRecording;
  final bool isPaused;
  final RecordMode recordMode;
  final double recordEvery;
  final bool filterByAccuracy;
  final double requiredAccuracyM;
  final double totalDistance;
  final Duration totalDuration;
  final Duration movementDuration;
  final String? savedLogPath;
  final bool logLocked;
  final String statusMessage;
  final GpsLogStorage logStorage;
  final LiveLogFormat exportFormat;
  final MeasurementUnits measurementUnits;
  final GnssSource gnssSource;
  final ExternalGnssConnection externalConnection;
  final String externalAddress;
  final String externalBaud;
  final List<SatelliteReading> satellites;

  const GpsSessionState({
    required this.gpsStatus,
    required this.currentFix,
    required this.pathPoints,
    required this.isRecording,
    required this.isPaused,
    required this.recordMode,
    required this.recordEvery,
    required this.filterByAccuracy,
    required this.requiredAccuracyM,
    required this.totalDistance,
    required this.totalDuration,
    required this.movementDuration,
    required this.savedLogPath,
    required this.logLocked,
    required this.statusMessage,
    required this.logStorage,
    required this.exportFormat,
    required this.measurementUnits,
    required this.gnssSource,
    required this.externalConnection,
    required this.externalAddress,
    required this.externalBaud,
    required this.satellites,
  });

  factory GpsSessionState.initial() => const GpsSessionState(
        gpsStatus: GpsStatus.idle,
        currentFix: null,
        pathPoints: [],
        isRecording: false,
        isPaused: false,
        recordMode: RecordMode.time,
        recordEvery: 1,
        filterByAccuracy:
            false, // Turned OFF by default so it never blocks points silently
        requiredAccuracyM: 10,
        totalDistance: 0,
        totalDuration: Duration.zero,
        movementDuration: Duration.zero,
        savedLogPath: null,
        logLocked: false,
        statusMessage: 'GPS has not started.',
        logStorage: GpsLogStorage.appDocuments,
        exportFormat: LiveLogFormat.txt,
        measurementUnits: MeasurementUnits.metric,
        gnssSource: GnssSource.device,
        externalConnection: ExternalGnssConnection.usb,
        externalAddress: 'COM3',
        externalBaud: '9600',
        satellites: [],
      );

  GpsSessionState copyWith({
    GpsStatus? gpsStatus,
    GpsFix? currentFix,
    List<PathPoint>? pathPoints,
    bool? isRecording,
    bool? isPaused,
    RecordMode? recordMode,
    double? recordEvery,
    bool? filterByAccuracy,
    double? requiredAccuracyM,
    double? totalDistance,
    Duration? totalDuration,
    Duration? movementDuration,
    String? savedLogPath,
    bool? logLocked,
    String? statusMessage,
    GpsLogStorage? logStorage,
    LiveLogFormat? exportFormat,
    MeasurementUnits? measurementUnits,
    GnssSource? gnssSource,
    ExternalGnssConnection? externalConnection,
    String? externalAddress,
    String? externalBaud,
    List<SatelliteReading>? satellites,
  }) {
    return GpsSessionState(
      gpsStatus: gpsStatus ?? this.gpsStatus,
      currentFix: currentFix ?? this.currentFix,
      pathPoints: pathPoints ?? this.pathPoints,
      isRecording: isRecording ?? this.isRecording,
      isPaused: isPaused ?? this.isPaused,
      recordMode: recordMode ?? this.recordMode,
      recordEvery: recordEvery ?? this.recordEvery,
      filterByAccuracy: filterByAccuracy ?? this.filterByAccuracy,
      requiredAccuracyM: requiredAccuracyM ?? this.requiredAccuracyM,
      totalDistance: totalDistance ?? this.totalDistance,
      totalDuration: totalDuration ?? this.totalDuration,
      movementDuration: movementDuration ?? this.movementDuration,
      savedLogPath: savedLogPath ?? this.savedLogPath,
      logLocked: logLocked ?? this.logLocked,
      statusMessage: statusMessage ?? this.statusMessage,
      logStorage: logStorage ?? this.logStorage,
      exportFormat: exportFormat ?? this.exportFormat,
      measurementUnits: measurementUnits ?? this.measurementUnits,
      gnssSource: gnssSource ?? this.gnssSource,
      externalConnection: externalConnection ?? this.externalConnection,
      externalAddress: externalAddress ?? this.externalAddress,
      externalBaud: externalBaud ?? this.externalBaud,
      satellites: satellites ?? this.satellites,
    );
  }
}

enum GpsStatus {
  idle,
  requestingPermission,
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,
  locating,
  receiving,
  error,
}

enum RecordMode { time, distance }

enum MeasurementUnits { metric, imperial }

enum GnssSource { device, external }

enum ExternalGnssConnection { usb, serial, bluetooth }

final gpsSessionProvider =
    StateNotifierProvider<GpsSessionController, GpsSessionState>((ref) {
  final controller = GpsSessionController(
      canSaveData: () => ref.read(subscriptionProvider).canSaveData);
  ref.listen(subscriptionProvider, (previous, next) {
    if (previous?.canSaveData != next.canSaveData) {
      controller.savingPermissionChanged();
    }
  });
  return controller;
});
