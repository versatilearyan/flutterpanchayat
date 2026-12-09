/// The public app status (GET /api/v1/status): maintenance, the announcement and the APK download ribbon.
/// Same endpoint and fields as the web app's components/system/MaintenanceGuard.tsx.
library;

import 'package:panchayat/core/network/api_client.dart';

class AppStatus {
  final bool maintenance;
  final String message;
  final String announcement;
  final bool apkBannerEnabled;
  final String apkBannerText;
  final String apkBannerSoon;

  /// When maintenance should end (epoch ms), if the admin said.
  final int? until;

  /// Admin > App settings: off means no Light theme for anyone.
  final bool lightTheme;
  const AppStatus({
    this.maintenance = false,
    this.message = '',
    this.announcement = '',
    this.apkBannerEnabled = false,
    this.apkBannerText = '',
    this.apkBannerSoon = '',
    this.until,
    this.lightTheme = true,
  });
}

Future<AppStatus?> getAppStatus() async {
  try {
    final d = obj(await Api.instance.call('/api/v1/status'));
    if (d == null) return null;
    String s(String k) => d[k] is String ? d[k] as String : '';
    return AppStatus(
      maintenance: d['maintenance'] == true,
      message: s('message'),
      announcement: s('announcement'),
      apkBannerEnabled: d['apkBannerEnabled'] == true,
      apkBannerText: s('apkBannerText'),
      apkBannerSoon: s('apkBannerSoon'),
      until: numOf(d['until'])?.toInt(),
      lightTheme: d['lightThemeEnabled'] != false,
    );
  } catch (_) {
    // offline: leave whatever we last knew on screen
    return null;
  }
}
