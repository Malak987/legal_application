import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Display-only snapshot of the last profile verified live by Supabase on this
/// device.
///
/// Deliberately NOT an `AppProfile` and carries NO `role` or
/// `onboardingStatus`: it can never be passed to role checks, owner checks, or
/// authorization. It exists only so an offline/unavailable profile screen may
/// label who was last confirmed here, together with [cachedAt].
class CachedProfilePreview {
  const CachedProfilePreview({
    required this.uid,
    required this.displayName,
    required this.email,
    required this.cachedAt,
  });

  final String uid;
  final String displayName;
  final String email;

  /// UTC instant when Supabase last verified this profile on this device.
  final DateTime cachedAt;
}

/// Non-authoritative, display-only cache for basic profile labels.
///
/// Supabase is the single source of truth. This cache:
/// - is written ONLY after [AuthService.loadProfile] / an authorized profile
///   update succeeds against Supabase;
/// - stores ONLY `uid`, `name`, `email`, and the `cachedAt` timestamp — never
///   passwords, tokens, roles, onboarding status, phone, address, or avatar;
/// - NEVER establishes a session, role, or `signedIn` state.
///
/// When [SharedPreferences] is unavailable, an in-memory map keeps the same
/// display-only behavior for the process lifetime instead of crashing startup.
class UserCacheService {
  UserCacheService({SharedPreferences? preferences})
    : _prefs = preferences,
      _memoryFallback = preferences == null ? <String, String>{} : null;

  static const String _cachePrefix = 'user_cache_';
  static const List<String> _cachedFields = <String>['uid', 'name', 'email'];

  /// Upper bound for how long a display-only preview is kept on disk.
  static const Duration displayMaxAge = Duration(days: 30);

  final SharedPreferences? _prefs;
  final Map<String, String>? _memoryFallback;

  /// Injected clock for deterministic TTL tests.
  static DateTime Function() nowUtc = () => DateTime.now().toUtc();

  String _keyFor(String uid) => '$_cachePrefix$uid';

  String? _readRaw(String key) =>
      _prefs?.getString(key) ?? _memoryFallback?[key];

  void _evict(String key) {
    final prefs = _prefs;
    if (prefs != null) {
      prefs.remove(key);
    } else {
      _memoryFallback?.remove(key);
    }
  }

  /// Returns sanitized display fields (`uid`, `name`, `email`, `cachedAt`) for
  /// [uid], or null when absent, malformed, untimestamped (pre-remediation
  /// entries that also carried role data), or older than [displayMaxAge].
  Map<String, dynamic>? get(String uid) {
    final key = _keyFor(uid);
    final json = _readRaw(key);
    if (json == null) return null;
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, dynamic>) {
        _evict(key);
        return null;
      }
      final cachedUid = decoded['uid']?.toString().trim() ?? '';
      final cachedAt = DateTime.tryParse(
        decoded['cachedAt']?.toString() ?? '',
      )?.toUtc();
      if (cachedUid.isEmpty || cachedUid != uid.trim() || cachedAt == null) {
        _evict(key);
        return null;
      }
      final age = nowUtc().difference(cachedAt);
      if (age > displayMaxAge || age < const Duration(days: -1)) {
        _evict(key);
        return null;
      }
      return <String, dynamic>{
        'uid': cachedUid,
        'name': decoded['name']?.toString().trim() ?? '',
        'email': decoded['email']?.toString().trim() ?? '',
        'cachedAt': cachedAt.toIso8601String(),
      };
    } on FormatException {
      _evict(key);
      return null;
    }
  }

  /// Returns a display-only [CachedProfilePreview], or null if none is valid.
  CachedProfilePreview? preview(String uid) {
    final map = get(uid);
    if (map == null) return null;
    final name = map['name'] as String;
    final email = map['email'] as String;
    final at = email.indexOf('@');
    final fallback = at > 0 ? email.substring(0, at) : email;
    return CachedProfilePreview(
      uid: map['uid'] as String,
      displayName: name.isNotEmpty ? name : fallback,
      email: email,
      cachedAt: DateTime.parse(map['cachedAt'] as String),
    );
  }

  /// Persists sanitized display fields under [uid] with a fresh `cachedAt`.
  /// Authorization attributes (`role`, `onboardingStatus`) are never written.
  Future<void> set(String uid, Map<String, dynamic> profile) async {
    final resolvedUid = (profile['uid'] ?? uid).toString().trim();
    if (resolvedUid.isEmpty || resolvedUid != uid.trim()) return;
    final cached = <String, dynamic>{
      'uid': resolvedUid,
      'cachedAt': nowUtc().toIso8601String(),
    };
    for (final key in _cachedFields) {
      if (key == 'uid') continue;
      final value = profile[key];
      if (value != null && value.toString().trim().isNotEmpty) {
        cached[key] = value.toString().trim();
      }
    }
    final json = jsonEncode(cached);
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setString(_keyFor(uid), json);
    } else {
      _memoryFallback?[_keyFor(uid)] = json;
    }
  }

  /// Removes the cached display preview for [uid].
  Future<void> clear(String uid) async {
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.remove(_keyFor(uid));
    } else {
      _memoryFallback?.remove(_keyFor(uid));
    }
  }

  bool contains(String uid) =>
      _prefs?.containsKey(_keyFor(uid)) ??
      (_memoryFallback?.containsKey(_keyFor(uid)) ?? false);
}
