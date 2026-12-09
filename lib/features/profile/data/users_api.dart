/// Your own profile (GET /api/v1/users/me) and other people's (GET /api/v1/users/{id}/profile). Same as lib/api/users.ts.
library;

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/shared/effects/vip_effects.dart';

class UserProfile {
  final String? id;
  final String? email;
  final String? fullName;
  final String? gender;
  final String? bio;
  final String? nameFont;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? publicId;
  final int? level;
  final int? vipLevel;
  final bool? profileCompleted;

  /// Charm points from gifts received (public profiles).
  final int? charmPoints;

  /// Joined before the admin charm ladder started: their level uses the original ladder (null: not said).
  final bool? charmLegacy;

  /// Frame, badge, bubble, entry and page effect they wear (null when the response doesn't say if they're VIP).
  final VipFx? fx;

  /// When VIP ends (ISO), and whether it's on now (null when the response didn't say).
  final String? vipExpiresAt;

  /// ISO country code and up to 5 short tags shown on the profile.
  final String? country;
  final List<String> tags;
  final bool? vipActive;

  /// An official account's code (blue tick, no level or charm), and the safety team's internal accounts.
  final String? officialCode;
  final bool internal;

  const UserProfile({
    this.id,
    this.email,
    this.fullName,
    this.gender,
    this.bio,
    this.nameFont,
    this.avatarUrl,
    this.bannerUrl,
    this.publicId,
    this.level,
    this.vipLevel,
    this.profileCompleted,
    this.charmPoints,
    this.charmLegacy,
    this.fx,
    this.vipExpiresAt,
    this.country,
    this.tags = const [],
    this.vipActive,
    this.officialCode,
    this.internal = false,
  });

  factory UserProfile.read(dynamic raw) {
    final d = withExtras(obj(raw)) ?? const <String, dynamic>{};
    final vip = numOf(d['vipLevel']);
    final lvl = d['level'];
    return UserProfile(
      id: str(d['id'] ?? d['userId']),
      email: str(d['email']),
      fullName: str(d['fullName']) ?? str(d['name']),
      gender: str(d['gender'])?.toLowerCase(),
      bio: d['bio'] == null ? '' : str(d['bio']),
      nameFont: str(d['nameFont']),
      avatarUrl: httpsUrl(d['avatarUrl']),
      bannerUrl: httpsUrl(d['bannerUrl']),
      publicId: d['publicId'] == null ? null : '${d['publicId']}',
      level: lvl is num && lvl.isFinite ? lvl.toInt() : null,
      vipLevel: vip != null && vip > 0 ? vip.toInt() : null,
      profileCompleted: d['profileCompleted'] is bool ? d['profileCompleted'] as bool : null,
      charmPoints: numOf(d['charmPoints'])?.toInt(),
      charmLegacy: d['charmLegacy'] is bool ? d['charmLegacy'] as bool : null,
      fx: VipFx.fromProfile(d),
      country: str(d['country']) != null && str(d['country'])!.isNotEmpty ? str(d['country']) : null,
      tags: [for (final t in listOf(d['tags'])) if (str(t) case final x? when x.trim().isNotEmpty) x].take(5).toList(),
      vipExpiresAt: str(d['vipExpiresAt']) != null && DateTime.tryParse(str(d['vipExpiresAt'])!) != null ? str(d['vipExpiresAt']) : null,
      vipActive: d['vipActive'] is bool ? d['vipActive'] as bool : null,
      officialCode: str(d['officialCode']) != null && str(d['officialCode'])!.isNotEmpty ? str(d['officialCode']) : null,
      internal: d['internal'] == true,
    );
  }
}

Future<UserProfile> getMyProfile() async => UserProfile.read(await Api.instance.call('/api/v1/users/me', auth: true));

/// 403 means "not allowed", not a dead session.
Future<UserProfile> getPublicProfile(String userId) async => UserProfile.read(
    await Api.instance.call('/api/v1/users/${Uri.encodeComponent(userId)}/profile', auth: true, forbiddenIsAccess: true));

/// GET /users/me/stats (lib/api/users.ts getMyStats). Server-controlled: the app only shows these.
class UserStats {
  final int level, expPoints, charmPoints, vipPoints, expInLevel, expToNext;

  /// See [UserProfile.charmLegacy].
  final bool? charmLegacy;
  const UserStats({this.level = 0, this.expPoints = 0, this.charmPoints = 0, this.vipPoints = 0, this.expInLevel = 0, this.expToNext = 0, this.charmLegacy});
}

Future<UserStats> getMyStats() async {
  final d = obj(await Api.instance.call('/api/v1/users/me/stats', auth: true)) ?? const <String, dynamic>{};
  int n(String k) => (numOf(d[k]) ?? 0).toInt();
  return UserStats(level: n('level'), expPoints: n('expPoints'), charmPoints: n('charmPoints'), vipPoints: n('vipPoints'), expInLevel: n('expInLevel'), expToNext: n('expToNext'), charmLegacy: d['charmLegacy'] is bool ? d['charmLegacy'] as bool : null);
}

/// GET/PUT /users/me/privacy (lib/api/chat.ts getPrivacy / setShowOnline).
Future<bool> getShowOnline() async {
  final d = obj(await Api.instance.call('/api/v1/users/me/privacy', auth: true, forbiddenIsAccess: true));
  return d?['showOnline'] != false;
}

Future<bool> setShowOnline(bool showOnline) async {
  final d = obj(await Api.instance.call('/api/v1/users/me/privacy', method: 'PUT', body: {'showOnline': showOnline}, auth: true, forbiddenIsAccess: true));
  return d?['showOnline'] != false;
}

/// GET /users/me/account: whether "Delete my account" is switched on by the admin.
Future<bool> getCanDeleteAccount() async {
  final d = obj(await Api.instance.call('/api/v1/users/me/account', auth: true));
  return d?['canDelete'] == true;
}

/// VIP level from growth points (lib/app/levels.ts vipLevel / VIP_THRESHOLDS).
({int level, int points, int? next, double progress}) vipLevelFor(int growth, {bool member = true}) {
  if (!member) return (level: 0, points: 0, next: null, progress: 0.0);
  const t = [0, 10000, 50000, 250000, 600000, 1400000, 3000000, 6000000, 10800000, 20000000, 48000000];
  final p = growth < 0 ? 0 : growth;
  var level = 0;
  for (var i = 0; i < t.length; i++) {
    if (p >= t[i]) level = i + 1;
  }
  final floor = level > 0 ? t[level - 1] : 0;
  final next = level < t.length ? t[level] : null;
  final progress = next == null ? 1.0 : ((p - floor) / (next - floor)).clamp(0.0, 1.0);
  return (level: level, points: p, next: next, progress: progress);
}


/// The server keeps country, tags and the gender / age locks inside "extras" (the web's readExtras in
/// lib/api/users.ts). This puts them at the top level too, so every screen reads them the same way.
Map<String, dynamic>? withExtras(Map<String, dynamic>? d) {
  final e = obj(d?['extras']);
  if (d == null || e == null) return d;
  final out = Map<String, dynamic>.of(d);
  final c = e['country'];
  if (c is String && RegExp(r'^[A-Z]{2}$').hasMatch(c)) out['country'] = c;
  if (e['tags'] is List) out['tags'] = [for (final t in e['tags'] as List) if (t is String && t.trim().isNotEmpty) t].take(5).toList();
  for (final k in const ['genderLockedUntil', 'ageLockedUntil']) {
    if (e[k] is String && DateTime.tryParse(e[k] as String) != null) out[k] = e[k];
  }
  return out;
}
