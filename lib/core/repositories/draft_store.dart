import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract interface class DraftStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureDraftStore implements DraftStore {
  const SecureDraftStore();
  static const storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => storage.delete(key: key);
}

// Writes are serialized so an older autosave cannot recreate a cleared draft.
class DraftSession {
  DraftSession(this.store, this.key, {this.onChanged});
  final DraftStore store;
  final String key;
  void Function()? onChanged;
  Timer? _timer;
  Future<void> _pending = Future.value();
  Map<String, dynamic>? _snapshot;
  bool _cleared = false;
  bool writeFailed = false;
  String status = 'Draft recovery ready';
  Future<Map<String, dynamic>?> restore() async {
    try {
      final value = await store.read(key);
      if (value == null) return null;
      final decoded = jsonDecode(value);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid draft');
      }
      status = 'Recovered your saved draft';
      return decoded;
    } catch (_) {
      status = 'Draft recovery unavailable. Keep this form open until saved.';
      return null;
    }
  }

  void update(Map<String, dynamic> data) {
    if (_cleared) return;
    _snapshot = Map.of(data);
    status = 'Saving draft on this device...';
    onChanged?.call();
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), flush);
  }

  Future<void> flush() {
    _timer?.cancel();
    final data = _snapshot;
    if (_cleared || data == null) return _pending;
    _snapshot = null;
    final encoded = jsonEncode(data);
    _pending = _pending.then((_) async {
      try {
        await store.write(key, encoded);
        writeFailed = false;
        status = 'Draft saved on this device';
      } catch (_) {
        writeFailed = true;
        if (!_cleared) _snapshot ??= data;
        status = 'Draft could not be saved locally. Keep this form open.';
      }
      onChanged?.call();
    });
    return _pending;
  }

  Future<void> clear() async {
    _cleared = true;
    _timer?.cancel();
    _snapshot = null;
    await _pending;
    try {
      await store.delete(key);
    } catch (_) {
      // The stable request ID makes a recovered, already-saved draft safe to retry.
      status = 'Record saved; local draft cleanup failed.';
    }
  }

  void dispose() {
    onChanged = null;
    unawaited(flush());
  }
}

String draftKey(
  String project,
  String owner,
  String schema,
  String action,
  String record,
) =>
    'hms.draft.v1.${base64Url.encode(utf8.encode(jsonEncode([project, owner, schema, action, record])))}';
