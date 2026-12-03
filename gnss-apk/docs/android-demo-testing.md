# Android demo and receiver testing

The APK opens directly into the dashboard. It does not request an access key.
Open **menu → Subscriptions → Test subscription tier** to change plans. Tester
choices persist on the device and never charge a payment method.

| Plan | Live location / satellites | Local data saving | Google Maps | Cloud backup |
| --- | --- | --- | --- | --- |
| Free | Yes | No | No | No |
| Tier 1 | Yes | TXT/CSV, KML/KPZ, photos, statistics | No | No |
| Tier 2 | Yes | Everything in Tier 1 | Yes | No |
| Tier 3 | Yes | Everything in Tier 1 | Yes | Yes |

Free recording and waypoint actions are a preview in memory. They create no
GNSS log or export file. Upgrading enables new saves; downgrading stops new
saves and retains previously saved files. Tier checks also apply inside the
recording/export and cloud controllers.

## 7Semi L89 USB receiver

The [specified 7Semi L89](https://7semi.com/7semi-l89-usb-multi-gnss-engines-for-gps-irnss-glonass-beidou-galileo-and-qzss/)
is documented with USB connectivity. Use an Android phone/tablet that supports
USB host/OTG and an appropriate OTG adapter.

1. Attach the receiver and open **Settings → External GNSS device**.
2. Select **USB**, refresh receivers, and select the detected port.
3. Set the receiver's configured baud rate, such as 9600 or 115200. The app
   does not change receiver firmware settings.
4. Choose **Connect external receiver** and allow Android's USB access prompt.
5. Move to an open-sky location. Dashboard location and the second tab update
   as the receiver sends data. **Test NMEA connection** checks for a position
   fix; a cold start can take longer than its eight-second test window.

Android uses a USB host serial driver, rather than requiring a desktop COM
port or root access. It supports standard CDC/ACM, CP210x, FTDI, CH34x and
Prolific serial adapters through
[usb-serial-for-android](https://github.com/mik3y/usb-serial-for-android).

## Bluetooth

Bluetooth support is for receivers or adapters exposing **Bluetooth
Classic/SPP NMEA**. The listed USB board is used over OTG; the app cannot add
a Bluetooth radio to it. BLE-only proprietary receiver protocols require a
separate adapter implementation.

1. Select **Bluetooth**, then **Pair in Android settings**.
2. Pair a compatible receiver, return, refresh, and select its Bluetooth address.
3. Allow **Nearby devices** access when Android requests it.
4. Choose **Connect external receiver**. The same live NMEA parser feeds both
   dashboard fixes and the satellite table/skyplot.

## Live satellite data

Device GPS uses Android `GnssStatus` callbacks. External receivers use GSV/GSA
messages, independently of position messages. No random or estimated satellites
are generated. Unplug/disconnection clears the table, and observations older
than ten seconds expire. Missing elevation/azimuth remain unknown and are
omitted from the skyplot while the satellite remains in the table.

The parser handles fragmented packets, checksums, multiple constellations,
multi-message/signal GSV cycles, timestamp prefixes, and L89 NMEA 4.10 GSA system
IDs. L89 fixtures come from the
[Quectel protocol specification](https://quectel.com/content/uploads/2024/02/Quectel_L89_R2.0_GNSS_Protocol_Specification_V1.0.pdf).

## Maps, cloud and payments without keys

- Tier 2/3 use a clearly labeled Google Maps route preview until a key is
  configured. It draws actual received route coordinates on a grid and does
  not claim to show Google road/satellite imagery. With a key, the official
  Google Maps SDK renders road/satellite maps with the live marker and track.
- Tier 3 demo backup copies actual local logs, exports and photos into
  `GNSS TrackMap/DemoCloudBackup` under the app documents directory. These are
  **copies on the same device**, not remote storage. Review them through
  **Settings → Storage settings → View demo backups**. Local originals are kept.
- Razorpay checkout is pending keys and server verification. The tester tier
  selector is the demo payment workaround; no fictitious purchase or Google
  Play subscription is created.

## Later integration configuration

The default build has `GNSS_DEMO_MODE=true`. Build-time configuration lives in
`IntegrationConfig`; no fabricated API keys or public echo upload service are
used.

```sh
flutter build apk --debug --dart-define=GOOGLE_MAPS_API_KEY=YOUR_ANDROID_MAPS_KEY
```

The same Maps define is passed into the Android manifest. Enable the Maps SDK
for Android and restrict the key to the app's package and signing certificate.

A later cloud backend can target Google Cloud Storage or another provider.
Configure `CLOUD_UPLOAD_ENDPOINT` with its HTTPS upload API and optionally a
scoped `CLOUD_ACCESS_TOKEN`. The API receives multipart `file` and JSON
`metadata` fields and must acknowledge durable storage:

```json
{"stored": true, "objectKey": "tracks/example.txt"}
```

An HTTP 200 echo is not accepted as proof of a backup. Source files remain
local after both successful and failed uploads. Cloud service-account keys and
the Razorpay secret belong on that backend, not in the APK.

`RAZORPAY_KEY_ID` is reserved for the later checkout integration. A production
payment flow still needs server-created orders, verified payments and trusted
entitlements. Set `GNSS_DEMO_MODE=false` to disable tester provisioning and
ignore stored demo access when preparing that integration.

## Verification

```sh
flutter analyze
flutter test
flutter build apk --debug
```

Automated tests cover entitlement boundaries and persistence, small-screen tier
selection, live USB/Bluetooth channel packets, stale satellite expiry, L89
protocol examples, local backup copies, and upload failure/receipt handling.
Physical OTG power, USB bridge compatibility, antenna reception and Bluetooth
pairing must also be checked on the actual Android device and receiver.
