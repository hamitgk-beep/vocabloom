/// Where this build is installed from, set at build time with
/// `--dart-define=DISTRIBUTION=...`:
///   direct    the zip / APK from GitHub (default): the app updates itself
///   msstore   Microsoft Store (MSIX): the Store updates the app
///   play      Google Play: Play updates the app
///   appstore  Apple App Store: the App Store updates the app
library;

const distribution = String.fromEnvironment('DISTRIBUTION', defaultValue: 'direct');

/// Store builds never download or install updates themselves (store policy):
/// no update check, no "new version" banner, no update button.
const bool selfUpdates = distribution == 'direct';

/// Store ids for "Rate the app", given at build time once the stores assign
/// them. Empty: the row is hidden.
const msStoreProductId = String.fromEnvironment('MS_STORE_PRODUCT_ID', defaultValue: '9MTGBFCS66H3');
const appStoreId = String.fromEnvironment('APP_STORE_ID');
const playPackage = 'com.hamit.kelime_okur';

/// The store page where the learner can rate the app, or null.
Uri? rateAppUri() => switch (distribution) {
      'play' => Uri.parse('https://play.google.com/store/apps/details?id=$playPackage'),
      'msstore' when msStoreProductId.isNotEmpty => Uri.parse('ms-windows-store://review/?ProductId=$msStoreProductId'),
      'appstore' when appStoreId.isNotEmpty => Uri.parse('https://apps.apple.com/app/id$appStoreId?action=write-review'),
      _ => null,
    };

const privacyPolicyUrl = 'https://storilex.github.io/privacy/';
const supportEmail = 'storilex.info@gmail.com';
