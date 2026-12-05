import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audio_model.dart';
import '../models/playlist_model.dart';

class RecentActivity extends ChangeNotifier {
  static final instance = RecentActivity();
  final _preferences = SharedPreferences.getInstance();
  SharedPreferences? _store;

  RecentActivity() {
    _preferences.then((store) {
      _store = store;
      notifyListeners();
    });
  }

  String _key(String type) =>
      'recent.$type.${FirebaseAuth.instance.currentUser?.uid ?? "guest"}';

  List<Map<String, dynamic>> _read(String key) =>
      (_store?.getStringList(key) ?? [])
          .map((item) => jsonDecode(item) as Map<String, dynamic>)
          .toList();

  List<AudioModel> get songs =>
      _read(_key('songs')).map(AudioModel.fromJson).toList();
  List<PlaylistModel> get playlists =>
      _read(_key('playlists')).map(PlaylistModel.fromJson).toList();

  Future<void> record(String type, Map<String, dynamic> item) async {
    final key = _key(type);
    _store = await _preferences;
    final rows = [item, ..._read(key).where((row) => row['id'] != item['id'])];
    final write = _store!.setStringList(
      key,
      rows.take(type == 'songs' ? 6 : 4).map(jsonEncode).toList(),
    );
    notifyListeners();
    await write;
  }
}
