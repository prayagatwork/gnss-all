# GNSS TrackMap

Single-dashboard Flutter application for Windows laptops/tablets and Android
devices. It uses the device's own operating-system GPS/location service and
does not require additional receiver hardware or a simulation source.

## Current behavior

- Requests location permission when the app starts.
- Shows clear retry/settings actions when permission is denied or location
  services are disabled.
- Displays live latitude, longitude, altitude, bearing, speed, accuracy, last
  update time, and the path on OpenStreetMap.
- Focuses the map on the first valid GPS fix and provides a re-center control.
- Shows a My Location detail sheet with UTM coordinates, on-demand address,
  map opening, and location copy/share action.
- Records paths by time or distance with an optional accuracy filter.
- Writes each recorded GPS point immediately to a TXT file under
  `Documents/GNSS TrackMap/Logs` (or the platform application-documents folder).
- Shows Points, Track, Duration, and Average Speed directly above the path
  action buttons.
- Supports waypoint capture, pause/resume, finish, location copy, geotagged
  camera snapshots, TXT save/lock, and clear/discard.
- Uses one responsive Dashboard only; Satellite and Skyplot tabs are removed.

## Location availability

The app can only report locations supplied by the operating system. A laptop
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
