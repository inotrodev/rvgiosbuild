import 'package:flutter/foundation.dart' show kIsWeb;

/// Where the Odoo server lives.
///
///  * Android / iOS / desktop: always the production server.
///  * Web: the address the page itself was loaded from. Live, that is
///    `https://erp.rvgef.org` (the app is hosted under it), so nothing
///    changes; locally it is the dev proxy (`dart run tool/dev_proxy.dart`),
///    which avoids the browser's cross-origin (CORS) block.
///  * Either can be forced with `--dart-define=ODOO_URL=https://host`.
class AppConfig {
  AppConfig._();

  static const String _production = 'https://erp.rvgef.org';
  static const String _override = String.fromEnvironment('ODOO_URL');

  static String get baseUrl {
    if (_override.isNotEmpty) return _override;
    if (kIsWeb) return Uri.base.origin;
    return _production;
  }
}
