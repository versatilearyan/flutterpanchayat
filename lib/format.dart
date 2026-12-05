/// Number formats from the web app's components/ui/kit.tsx.
library;

String _short(num n, num d, String unit) {
  final v = n / d;
  final s = v.toStringAsFixed(v >= 100 ? 0 : 1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}$unit';
}

String _indian(num n) {
  // en-IN grouping: 12,34,567
  final s = n.floor().toString();
  if (s.length <= 3) return s;
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// A whole number with Indian grouping (toLocaleString("en-IN")): 12,34,567.
String fmtIn(num n) => _indian(n);

/// Short coin amounts for tight spots: 9,999 · 12.5K · 560K · 1.2M · 12.3B.
String formatCoins(num n) => n >= 1e9
    ? _short(n, 1e9, 'B')
    : n >= 1e6
        ? _short(n, 1e6, 'M')
        : n >= 10000
            ? _short(n, 1e3, 'K')
            : _indian(n);

String formatCount(num n) {
  if (n < 1000) return '${n.floor()}';
  final s = (n / 1000).toStringAsFixed(1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}K';
}

/// A room's 7-digit public ID from its backend id (lib/app/public-ids.ts publicRoomId; same formula as the backend).
String publicRoomId(String roomId) {
  final n = int.tryParse(roomId);
  if (n == null || n <= 0) return roomId;
  const span = 9000000;
  final m = ((n * 4782961 + 7777777) % span + span) % span;
  return '${1000000 + m}';
}

/// VIP points: 1.2M, 45K, or 9,500 (lib/app/levels.ts formatPoints).
String formatPoints(num n) {
  if (n >= 1000000) {
    final s = (n / 1000000).toStringAsFixed(n >= 10000000 ? 0 : 1);
    return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}M';
  }
  if (n >= 10000) return '${(n / 1000).round()}K';
  return _indian(n);
}

/// A person's 7-digit public ID from their backend user id (lib/app/public-ids.ts publicUserId).
String publicUserId(String userId) {
  final n = int.tryParse(userId);
  if (n == null || n <= 0) return userId;
  const span = 9000000;
  final m = ((n * 7654321 + 3141592) % span + span) % span;
  return '${1000000 + m}';
}
