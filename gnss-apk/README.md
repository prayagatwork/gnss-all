# GNSS TrackMap

Flutter application for Android phones and tablets, sharing its GNSS tracking
and logging functionality with `gnss-exe`. It uses the device's location service
by default and supports an external NMEA receiver as an alternative source.

## Current behavior

- Requests location permission when the app starts.
- Shows clear retry/settings actions when permission is denied or location
  services are disabled.
- Displays live latitude, longitude, altitude, bearing, speed, accuracy, last
  update time, and the path on OpenStreetMap or the Tier 2/3 Google Maps view.
- Focuses the map on the first valid GPS fix and provides a re-center control.
- Shows a My Location detail sheet with UTM coordinates, on-demand address,
  map opening, and location copy/share action.
- Records paths by time or distance with an optional accuracy filter.
- With Tier 1 or higher, writes each recorded GPS point immediately to a TXT/CSV file under
  `Documents/GNSS TrackMap/Logs` (or the platform application-documents folder).
- Shows Points, Track, Duration, and Average Speed directly above the path
  action buttons.
- Supports waypoint capture, pause/resume, finish, location copy, geotagged
  camera snapshots, TXT save/lock, and clear/discard.
- Keeps Dashboard, Satellites (including Skyplot), and Statistics tabs, with
  tester-selectable subscription tiers and cloud backup.
- Uses two metric columns on phones and four on wider screens. Small screens
  can scroll to the map, session totals, and recording controls.

## Shared EXE updates

Shared functionality and branding are synchronized with `gnss-exe` at
`ff8707f`:

- Timestamp-prefixed NMEA captures work with position and satellite telemetry,
  while retaining checksum validation.
- Dashboard cards and map controls follow the selected theme, and the
  appearance selector updates immediately.
- Offline map downloads include zoom level 19.
- Closing a saved path summary resets the active session while retaining its
  TXT/CSV log and track exports.
- Navigation and About screens use the GNSS TrackMap logo. The APK access-key gate is removed.

APK satellites now use live Android GNSS status or external receiver NMEA.
USB OTG supports the specified 7Semi L89; paired Bluetooth Classic/SPP receivers
use the same parser. Subscription access is cumulative: Tier 1 enables local
saves, Tier 2 adds Google Maps, and Tier 3 adds cloud backup. Free mode previews
data in memory without writing logs or exports. EXE-only merge/FROG changes,
Windows window and installer behavior, and the custom-folder picker are excluded.

See [Android demo and receiver testing](docs/android-demo-testing.md) for the
tier matrix, hardware setup, key configuration, and demo limitations. Maps use
a labeled route preview until a Google Maps key is supplied. Cloud demo backups
are copies on the same device; Razorpay checkout awaits server integration.

## Location availability

The app reports locations from the selected device GPS or external receiver. A laptop
without GPS hardware may use Wi-Fi/network-based Windows location or may not
produce a fix. On Windows, Location Services and "Let desktop apps access your
location" must be enabled.

Linux development builds use the system GeoClue location service. On
Debian/Ubuntu, install it before running the app:

```sh
sudo apt update
sudo apt install geoclue-2.0
```

Restart the app after installation. Other distributions may call the package
`geoclue` or `geoclue2`.

On Arch/EndeavourOS:

```sh
sudo pacman -Syu geoclue
```

Altitude, speed, and bearing are displayed only when the operating-system
location provider supplies those measurements. Network/Wi-Fi fixes commonly
provide latitude and longitude without altitude or heading.

## Build

```sh
flutter pub get
flutter run
```

Windows release builds must be produced on Windows with Visual Studio's
Desktop development with C++ workload:

```sh
flutter build windows --release
```

Android release:

```sh
flutter build apk --release
```

GitHub Actions builds a demo APK for pushes to `main`, pull requests targeting
`main`, and manual runs. The pipeline uses Flutter 3.44.2 and Java 17, runs
analysis and tests, then uploads the APK and its SHA-256 checksum. Open
[Android APK actions](https://github.com/CodeCraftsmanRaj/gnss-apk/actions/workflows/android-apk.yml),
select a successful run, and download `GNSS TrackMap` from **Artifacts**. Unzip
it and install `GNSS TrackMap.apk`. Artifacts are kept for 14 days.
These builds enable demo mode and the subscription tier selector for testing.
