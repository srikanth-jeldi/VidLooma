import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'watch_link.dart';

abstract final class HubPlatform {
  static const channel = MethodChannel('vidlooma/hub');

  static Future<String> networkStatus() async {
    try {
      return await channel.invokeMethod<String>('networkStatus') ?? 'unknown';
    } on PlatformException {
      return 'unknown';
    } on MissingPluginException {
      return 'unknown';
    }
  }

  static Future<void> action(String method) =>
      channel.invokeMethod<void>(method);
}

typedef LocalVideo = ({String name, Uri uri});
typedef SharedVideo = ({String title, String creator, Uri url});

String _label(Object? raw, String fallback) {
  if (raw is! String || raw.trim().isEmpty) return fallback;
  return String.fromCharCodes(raw.trim().runes.take(140));
}

LocalVideo? _local(Object? item) {
  if (item is! Map || item['uri'] is! String) return null;
  final raw = item['uri'] as String;
  if (raw.length > 2048) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null || uri.scheme != 'content' || uri.host.isEmpty) return null;
  return (name: _label(item['name'], 'Local video'), uri: uri);
}

SharedVideo? _shared(Object? item) {
  if (item is! Map || item['url'] is! String) return null;
  final url = parseWatchLink(item['url']);
  if (url == null) return null;
  return (
    url: url,
    title: _label(item['title'], 'Shared video'),
    creator: _label(item['creator'], ''),
  );
}

/// Only one viewer's activity is retained. Switching viewers drops the
/// previous list and persisted file grants, never the files themselves.
class ViewerLibrary extends ChangeNotifier {
  static const _channel = HubPlatform.channel;
  static const _limit = 60;
  final List<LocalVideo> _downloads = [];
  final List<SharedVideo> _history = [];
  String? _owner;
  bool _remember = true;
  bool _disposed = false;
  bool _loaded = false;
  bool _saveFailed = false;
  Future<void> _tail = Future.value();

  bool get ready => _loaded;
  bool get saveFailed => _saveFailed;
  bool get rememberHistory => _remember;
  List<LocalVideo> get downloads => List.unmodifiable(_downloads);
  List<SharedVideo> get history => List.unmodifiable(_history);
  List<String> get creators => _history
      .map((v) => v.creator)
      .where((c) => c.isNotEmpty)
      .toSet()
      .toList();
  int get fileCount => _history.length + _downloads.length;
  Future<String> networkStatus() => HubPlatform.networkStatus();

  // A resume, a profile change and a picker result can arrive together.
  Future<void> _serial(Future<void> Function() work) {
    final result = _tail.then((_) => work());
    _tail = result.catchError((Object _) {});
    return result;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _release(Uri uri) async {
    try {
      await _channel.invokeMethod<void>('forgetDownload', uri.toString());
    } on PlatformException {
      // Android may already have revoked the grant.
    }
  }

  Future<void> _save() async {
    try {
      await _channel.invokeMethod<void>(
        'writeLibrary',
        jsonEncode({
          'owner': _owner,
          'remember': _remember,
          'downloads': [
            for (final file in _downloads)
              {'uri': file.uri.toString(), 'name': file.name},
          ],
          'history': [
            for (final visit in _history)
              {
                'url': visit.url.toString(),
                'title': visit.title,
                'creator': visit.creator,
              },
          ],
        }),
      );
      _saveFailed = false;
    } on PlatformException {
      _saveFailed = true;
    }
    _changed();
  }

  Future<void> refresh(String? viewerId) => _serial(() async {
    final key = viewerId == null ? 'guest' : 'viewer/$viewerId';
    if (!_loaded) {
      try {
        final raw = await _channel.invokeMethod<String>('readLibrary');
        final data = raw == null ? null : jsonDecode(raw);
        if (data is Map && data['owner'] is String) {
          _owner = data['owner'];
          _remember = data['remember'] != false;
          if (data['downloads'] is List) {
            _downloads.addAll(
              (data['downloads'] as List)
                  .map(_local)
                  .whereType<LocalVideo>()
                  .take(_limit),
            );
          }
          if (_remember && data['history'] is List) {
            _history.addAll(
              (data['history'] as List)
                  .map(_shared)
                  .whereType<SharedVideo>()
                  .take(_limit),
            );
          }
        }
      } on FormatException {
        // Discard malformed preferences without crashing on startup.
      }
      _loaded = true;
    }
    if (_owner != null && _owner != key) {
      final previous = _downloads.toList();
      _history.clear();
      _downloads.clear();
      _owner = key;
      _changed();
      await _save();
      for (final video in previous) {
        await _release(video.uri);
      }
    }
    _owner = key;
    _changed();
    final visits = await _channel.invokeListMethod<Object?>('takeVisits');
    if (!_remember || visits == null || visits.isEmpty) return;
    for (final visit in visits.map(_shared).whereType<SharedVideo>()) {
      _history.removeWhere((v) => v.url == visit.url);
      _history.insert(0, visit);
    }
    if (_history.length > _limit) _history.removeRange(_limit, _history.length);
    await _save();
  });

  Future<void> setRememberHistory(bool value) => _serial(() async {
    _remember = value;
    if (!value) _history.clear();
    await _channel.invokeMethod<void>('clearVisits');
    await _save();
  });

  Future<void> clearHistory() => _serial(() async {
    _history.clear();
    await _channel.invokeMethod<void>('clearVisits');
    await _save();
  });

  Future<void> removeCreator(String creator) => _serial(() async {
    _history.removeWhere((v) => v.creator == creator);
    await _save();
  });

  Future<void> forgetVisit(Uri url) => _serial(() async {
    _history.removeWhere((v) => v.url == url);
    await _save();
  });

  Future<bool> canRead(LocalVideo file) async =>
      await _channel.invokeMethod<bool>(
        'canReadDownload',
        file.uri.toString(),
      ) ==
      true;

  /// Some providers grant only temporary access. Play those items once.
  Future<LocalVideo?> pickDownload() async {
    final owner = _owner;
    final item = await _channel.invokeMapMethod<String, Object?>(
      'pickDownload',
    );
    if (item == null) return null;
    final file = _local(item);
    if (file == null) throw PlatformException(code: 'invalid_document');
    if (item['persisted'] != true) return file;
    await _serial(() async {
      if (owner != _owner) {
        await _release(file.uri);
        return;
      }
      _downloads.removeWhere((v) => v.uri == file.uri);
      _downloads.insert(0, file);
      if (_downloads.length > _limit) {
        await _release(_downloads.removeLast().uri);
      }
      await _save();
    });
    return null;
  }

  Future<void> forgetDownload(LocalVideo file) => _serial(() async {
    _downloads.removeWhere((v) => v.uri == file.uri);
    await _save();
    await _release(file.uri);
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
