/// Server search, a copy of lib/api/search.ts: GET /api/v1/search?q= (a 7-digit ID finds that room, text searches names).
library;

import 'package:panchayat/core/network/api_client.dart';
import 'package:panchayat/features/voice_rooms/data/voice_rooms_api.dart';

Future<List<VoiceRoom>> searchRooms(String q) async {
  final d = obj(await Api.instance.call('/api/v1/search?q=${Uri.encodeComponent(q.trim())}', auth: true, forbiddenIsAccess: true));
  final rooms = d?['rooms'];
  return rooms is List ? rooms.map(readVoiceRoom).whereType<VoiceRoom>().toList() : const [];
}

class FoundUser {
  final String id;
  final String publicId;
  final String name;
  final String? avatarUrl;
  final int? vipLevel;
  const FoundUser(this.id, this.publicId, this.name, this.avatarUrl, this.vipLevel);
}

/// People by their 7-digit ID or by name.
Future<List<FoundUser>> searchUsers(String q) async {
  final d = obj(await Api.instance.call('/api/v1/search?q=${Uri.encodeComponent(q.trim())}', auth: true, forbiddenIsAccess: true));
  final users = d?['users'];
  if (users is! List) return const [];
  return [
    for (final u in users)
      if (obj(u) case final o? when str(o['id']) != null && str(o['publicId']) != null)
        FoundUser(str(o['id'])!, str(o['publicId'])!, str(o['fullName']) ?? 'User ${str(o['publicId'])}', mediaSrc(o['avatarUrl']), numOf(o['vipLevel'])?.toInt()),
  ];
}
