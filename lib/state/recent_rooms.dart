/// Rooms you opened lately, newest first (the web app's recentRoomIds), kept on the phone.
library;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecentRooms extends ValueNotifier<List<String>> {
  RecentRooms._() : super(const []) {
    SharedPreferences.getInstance().then((p) => value = p.getStringList(_key) ?? const []);
  }
  static final instance = RecentRooms._();
  static const _key = 'pn.recentRooms';

  void add(String roomId) {
    value = [roomId, ...value.where((id) => id != roomId)].take(30).toList();
    SharedPreferences.getInstance().then((p) => p.setStringList(_key, value));
  }
}
