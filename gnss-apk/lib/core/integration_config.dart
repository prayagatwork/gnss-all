class IntegrationConfig {
  /// Tester provisioning is explicit and can be disabled for production builds.
  static const demoMode =
      bool.fromEnvironment('GNSS_DEMO_MODE', defaultValue: true);
  static const googleMapsApiKey = String.fromEnvironment('GOOGLE_MAPS_API_KEY');
  static const cloudUploadEndpoint =
      String.fromEnvironment('CLOUD_UPLOAD_ENDPOINT');
  static const cloudAccessToken = String.fromEnvironment('CLOUD_ACCESS_TOKEN');
  static const razorpayKeyId = String.fromEnvironment('RAZORPAY_KEY_ID');
  static bool get hasGoogleMaps => googleMapsApiKey.trim().isNotEmpty;
  static bool get hasCloudBackend => cloudUploadEndpoint.trim().isNotEmpty;
}
