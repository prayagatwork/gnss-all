# Google Maps and Google Cloud Setup for GNSS TrackMap

This document is for the client or Google Cloud project owner. Please complete these steps in Google Cloud Console and share the requested values with the developer.

GNSS TrackMap has two production integrations:

1. Google Maps, so users can view GNSS tracks on Google road and satellite maps.
2. Google Cloud, so each user's GNSS logs, exported tracks, and geotagged photos can be stored securely and accessed again by that same user.

Do not send credentials over WhatsApp, plain email, or chat. Use a password manager, secure vault, or encrypted transfer method for secrets.

## App details needed for Google Maps

Use these values when restricting the Android Maps API key:

| Field | Value |
| --- | --- |
| App name | GNSS TrackMap |
| Android package name | `com.skytrack.gps` |
| Google Maps API needed | Maps SDK for Android |
| Key type | Android-restricted API key |

The API key also needs a signing certificate SHA-1 fingerprint. Ask the developer for the correct SHA-1 before creating the final restricted key.

For testing builds, the developer may give you a debug SHA-1.

For production builds, use the release signing SHA-1. If the app will be uploaded to Google Play with Play App Signing enabled, also add the SHA-1 from Google Play Console under **Setup -> App integrity -> App signing key certificate**.

## Part 1: Create or select the Google Cloud project

1. Open [Google Cloud Console](https://console.cloud.google.com/).
2. Sign in with the account that should own billing and production access.
3. At the top project selector, choose an existing project or click **New Project**.
4. Use a clear project name, for example:

   ```text
   GNSS TrackMap Production
   ```

5. Confirm the project is selected before continuing.

## Part 2: Enable billing

Google Maps Platform and Google Cloud storage/backend services require billing to be enabled for the project.

1. In Google Cloud Console, open **Billing**.
2. Link the project to an active billing account.
3. Optional but recommended: set a budget alert.
   - Go to **Billing -> Budgets & alerts**.
   - Create a monthly budget.
   - Add email alerts at suitable thresholds such as 50%, 90%, and 100%.

## Part 3: Enable Maps SDK for Android

1. Open **APIs & Services -> Library**.
2. Search for:

   ```text
   Maps SDK for Android
   ```

3. Open **Maps SDK for Android**.
4. Click **Enable**.

Only enable extra APIs if the developer specifically asks for them. This app currently needs **Maps SDK for Android** for Google road and satellite maps.

## Part 4: Create the Android Google Maps API key

1. Open **APIs & Services -> Credentials**.
2. Click **Create credentials -> API key**.
3. Copy the generated key temporarily.
4. Click **Edit API key**.
5. Rename the key to:

   ```text
   GNSS TrackMap Android Maps Key
   ```

6. Under **Application restrictions**, select **Android apps**.
7. Click **Add an item**.
8. Enter the Android package name:

   ```text
   com.skytrack.gps
   ```

9. Enter the SHA-1 certificate fingerprint provided by the developer.
10. If there are multiple build/signing certificates, add each package/SHA-1 pair separately:

    ```text
    com.skytrack.gps + debug SHA-1
    com.skytrack.gps + release SHA-1
    com.skytrack.gps + Google Play app-signing SHA-1, if used
    ```

11. Under **API restrictions**, select **Restrict key**.
12. In the API list, select only:

    ```text
    Maps SDK for Android
    ```

13. Click **Save**.

## Part 5: Test key checklist

Before sharing the key, confirm:

- The key is restricted to **Android apps**.
- The package name is exactly `com.skytrack.gps`.
- The SHA-1 fingerprint matches the app build that will be tested or released.
- API restrictions include only **Maps SDK for Android**.
- Billing is enabled on the same Google Cloud project.
- **Maps SDK for Android** is enabled on the same Google Cloud project.

## Part 6: What to share with the developer for Maps

Please share:

```text
Google Cloud project ID:
Google Maps Android API key:
Android package name used on the key: com.skytrack.gps
SHA-1 fingerprint(s) added to the key:
Enabled APIs: Maps SDK for Android
Billing enabled: Yes/No
```

The developer will integrate the key into the Flutter build using:

```sh
flutter build apk --dart-define=GOOGLE_MAPS_API_KEY=YOUR_ANDROID_MAPS_KEY
```

## Part 7: Google Cloud setup for user data storage and access

GNSS TrackMap must store user data on Google Cloud and allow users to access their saved data later.

The APK should not contain Google Cloud service-account credentials. A backend/API is required between the APK and Google Cloud Storage. The app will call that backend, and the backend will authenticate the user, store files in Google Cloud Storage, and return only that user's own files when they request their data.

The backend should provide these capabilities:

- User authentication or token validation.
- Upload GNSS logs, exported tracks, and geotagged photos to Google Cloud Storage.
- Store metadata for each uploaded file, including user ID, file name, file type, upload time, size, and object key.
- List the signed-in user's stored files.
- Download or open the signed-in user's stored files.
- Prevent one user from seeing another user's data.
- Keep the Google Cloud Storage bucket private.

The current app upload integration expects the backend upload API to accept:

- HTTPS `POST`
- Multipart field named `file`
- Text field named `metadata`, containing JSON
- Optional bearer token in the `Authorization` header

The backend must return JSON like this after the file is durably stored:

```json
{
  "stored": true,
  "objectKey": "tracks/example.txt"
}
```

### Create a storage bucket

1. In Google Cloud Console, open **Cloud Storage -> Buckets**.
2. Click **Create**.
3. Choose a globally unique bucket name, for example:

   ```text
   gnss-trackmap-production-backups
   ```

4. Choose the region where the client wants data stored.
5. Keep **Public access prevention** enabled.
6. Use **Uniform bucket-level access** unless the developer requests otherwise.
7. Create the bucket.

Recommended folder prefixes:

```text
users/{userId}/logs/
users/{userId}/exports/
users/{userId}/photos/
```

The exact object path can be finalized by the developer, but every stored object must be associated with the authenticated user who owns it.

### Decide where user metadata will be stored

Google Cloud Storage is good for storing the actual files. The app also needs searchable metadata so users can access their saved data.

Please confirm which database/backend option should be used:

```text
Preferred database for user/file metadata:
Authentication provider, if already chosen:
Should users sign in with email/password, phone OTP, Google login, or another method?
```

If there is no existing backend decision, the developer can recommend one after receiving the project requirements.

Minimum metadata needed per uploaded file:

```text
userId
originalFileName
objectKey
fileType
sizeBytes
uploadedAt
downloadAccessMethod
```

### Create a service account for the backend

1. Open **IAM & Admin -> Service Accounts**.
2. Click **Create service account**.
3. Use a name such as:

   ```text
   gnss-trackmap-backup-writer
   ```

4. Grant only the permissions needed to write and read user backup files through the backend.
5. Recommended role for a dedicated backup bucket:

   ```text
   Storage Object User
   ```

6. If the backend needs stricter access, ask the developer whether a custom role should be used.

### Service account key

Prefer deploying the backend on Google Cloud using attached service account credentials, so no JSON key file has to be shared.

Only create and share a JSON service account key if the developer confirms it is required for the backend environment.

If a JSON key is required:

1. Open **IAM & Admin -> Service Accounts**.
2. Select the service account.
3. Open **Keys**.
4. Click **Add key -> Create new key**.
5. Choose **JSON**.
6. Download the file.
7. Transfer it to the developer through a secure vault or encrypted method.
8. Do not commit this JSON file to GitHub or include it in the APK.

## Part 8: What to share with the developer for Google Cloud user data

Please share:

```text
Google Cloud project ID:
Storage bucket name:
Storage bucket region:
Required user data flow: upload only / upload + list / upload + list + download
Authentication provider, if already chosen:
Database/metadata storage option, if already chosen:
Backend upload endpoint, if already created:
Backend list/download endpoint, if already created:
Expected authentication method:
Bearer token, if the endpoint uses one:
Service account email:
Service account JSON key, only if explicitly required:
```

The developer will integrate the app with:

```sh
flutter build apk \
  --dart-define=CLOUD_UPLOAD_ENDPOINT=YOUR_HTTPS_UPLOAD_ENDPOINT \
  --dart-define=CLOUD_ACCESS_TOKEN=YOUR_OPTIONAL_ACCESS_TOKEN
```

## Final delivery checklist

Please send the developer:

- Google Cloud project ID
- Android Google Maps API key
- Package name used for restrictions: `com.skytrack.gps`
- SHA-1 fingerprint(s) added to the key
- Confirmation that billing is enabled
- Confirmation that **Maps SDK for Android** is enabled
- Cloud Storage bucket name and region
- Authentication method users should use to access their data
- Metadata database/backend choice, if already decided
- Backend upload endpoint and token, if the backend already exists
- Backend list/download endpoint, if the backend already exists
- Service account email for the backend
- Service account JSON key only if explicitly required

Do not share unrestricted API keys. If a key was created without restrictions for testing, restrict it before production release.
