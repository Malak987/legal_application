import 'package:flutter/foundation.dart';
import '../models/samaha_catalog.dart';
import '../services/samaha_repository.dart';

enum SamahaLoadState { idle, loading, ready, error }

/// Feature-scoped state; consumes the Supabase-only public directory loader.
/// Language changes do not alter authentication or unrelated English screens.
class SamahaController extends ChangeNotifier {
  SamahaController({
    required Future<SamahaCatalog> Function({bool forceRefresh}) loader,
    String language = 'en',
  }) : _loader = loader,
       _language = language.startsWith('ar') ? 'ar' : 'en';
  final Future<SamahaCatalog> Function({bool forceRefresh}) _loader;
  String _language;
  int _generation = 0;
  bool _disposed = false;
  SamahaLoadState _state = SamahaLoadState.idle;
  SamahaCatalog? _catalog;
  Object? _error;

  String get language => _language;
  SamahaLoadState get state => _state;
  SamahaCatalog? get catalog => _catalog;
  Object? get error => _error;
  SamahaDirectoryException? get directoryError =>
      _error is SamahaDirectoryException
          ? _error as SamahaDirectoryException
          : null;

  void setLanguage(String language) {
    final next = language.startsWith('ar') ? 'ar' : 'en';
    if (_disposed || next == _language) return;
    _language = next;
    notifyListeners();
  }

  Future<void> load() => _load(forceRefresh: false);

  /// Pull-to-refresh / explicit retry bypasses the repository's in-memory
  /// release cache so a newly published release can be observed.
  Future<void> refresh() => _load(forceRefresh: true);

  Future<void> _load({required bool forceRefresh}) async {
    if (_disposed) return;
    final generation = ++_generation;
    _state = SamahaLoadState.loading;
    _catalog = null; // A failed remote read is never replaced by a stale/local copy.
    _error = null;
    notifyListeners();
    try {
      final result = await _loader(forceRefresh: forceRefresh);
      if (_disposed || generation != _generation) return;
      _catalog = result;
      _state = SamahaLoadState.ready;
    } catch (error) {
      if (_disposed || generation != _generation) return;
      _error = error;
      _state = SamahaLoadState.error;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }
}
