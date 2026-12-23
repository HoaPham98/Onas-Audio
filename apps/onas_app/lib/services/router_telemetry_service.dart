import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'router_telemetry_sink.dart';
import 'speech_service.dart';

class RouterTelemetryService extends ChangeNotifier
    with WidgetsBindingObserver {
  RouterTelemetryService({
    required SpeechEngineService speech,
    required RouterTelemetrySink sink,
    Future<void> Function(bool enabled)? onEnabledChanged,
    DateTime Function()? clock,
  }) : _speech = speech,
       _sink = sink,
       _onEnabledChanged = onEnabledChanged,
       _clock = clock ?? DateTime.now;

  final SpeechEngineService _speech;
  final RouterTelemetrySink _sink;
  final Future<void> Function(bool enabled)? _onEnabledChanged;
  final DateTime Function() _clock;

  bool _enabled = false;
  bool _disposed = false;
  bool _observerRegistered = false;
  StreamSubscription<String>? _subscription;
  RouterTelemetrySpoolStats? _stats;
  String? _operationError;
  Future<void> _queue = Future<void>.value();

  bool get enabled => _enabled;
  RouterTelemetrySpoolStats? get stats => _stats;
  String? get lastError => _operationError ?? _stats?.lastError;
  String get directoryPath => _stats?.directoryPath ?? '';
  int get segmentCount => _stats?.segmentCount ?? 0;
  int get totalBytes => _stats?.totalBytes ?? 0;

  Future<void> restore({required bool enabled}) async {
    if (_disposed) return;
    _registerObserver();
    await _refreshStats(notify: false);
    if (enabled) {
      await _start(persist: false);
    } else {
      notifyListeners();
    }
  }

  Future<void> setEnabled(bool enabled) async {
    if (_disposed) return;
    if (enabled == _enabled &&
        (enabled ? _subscription != null : _subscription == null)) {
      return;
    }
    if (enabled) {
      await _start(persist: true);
    } else {
      await _stop(persist: true);
    }
  }

  Future<void> _start({required bool persist}) async {
    if (_disposed) return;
    _operationError = null;
    try {
      _subscription ??= _speech.subscribeRouterTelemetry().listen(
        _onLine,
        onError: (Object error, StackTrace stackTrace) {
          _operationError = error.toString();
          notifyListeners();
        },
      );
      await _speech.setRouterTelemetryEnabled(
        enabled: true,
        includePhonemes: false,
      );
      _enabled = true;
      _operationError = null;
      await _refreshStats(notify: false);
      if (persist) {
        await _onEnabledChanged?.call(true);
      }
      notifyListeners();
    } catch (error) {
      _operationError = error.toString();
      final subscription = _subscription;
      _subscription = null;
      await subscription?.cancel();
      _enabled = false;
      notifyListeners();
    }
  }

  Future<void> _stop({required bool persist}) async {
    _enabled = false;
    notifyListeners();
    if (persist) {
      await _onEnabledChanged?.call(false);
    }
    try {
      await _speech.setRouterTelemetryEnabled(
        enabled: false,
        includePhonemes: false,
      );
      _operationError = null;
    } catch (error) {
      _operationError = error.toString();
    }
    final subscription = _subscription;
    _subscription = null;
    unawaited(subscription?.cancel());
    await _queue;
    try {
      await _sink.flush();
    } catch (error) {
      _operationError = error.toString();
    }
    await _refreshStats(notify: false);
    notifyListeners();
  }

  void _onLine(String line) {
    _queue = _queue.then((_) async {
      try {
        await _handleLine(line);
      } catch (error) {
        _operationError = error.toString();
        notifyListeners();
      }
    });
  }

  Future<void> _handleLine(String line) async {
    if (!_enabled || _disposed) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    final record = Map<String, dynamic>.of(decoded);
    record['ts'] = _clock().toUtc().toIso8601String();
    final encoded = jsonEncode(record);
    await _sink.appendLine(encoded);
    try {
      _stats = await _sink.readStats();
    } catch (error) {
      _operationError = error.toString();
    }
    notifyListeners();
  }

  Future<void> _refreshStats({bool notify = true}) async {
    try {
      _stats = await _sink.readStats();
    } catch (error) {
      _operationError = error.toString();
    }
    if (notify && !_disposed) notifyListeners();
  }

  Future<void> flush() async {
    await _queue;
    try {
      await _sink.flush();
    } catch (error) {
      _operationError = error.toString();
    }
  }

  void _registerObserver() {
    if (_observerRegistered) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observerRegistered = true;
    } catch (_) {}
  }

  void _detachObserver() {
    if (!_observerRegistered) return;
    try {
      WidgetsBinding.instance.removeObserver(this);
    } catch (_) {}
    _observerRegistered = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(flush());
    }
  }

  Future<void> shutdown() async {
    if (_disposed) return;
    _detachObserver();
    try {
      await _speech.setRouterTelemetryEnabled(
        enabled: false,
        includePhonemes: false,
      );
    } catch (_) {}
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {}
    await _queue;
    try {
      await _sink.flush();
    } catch (_) {}
    _enabled = false;
    _disposed = true;
    await _sink.dispose();
  }

  @override
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      _detachObserver();
      final subscription = _subscription;
      _subscription = null;
      unawaited(subscription?.cancel());
      unawaited(_sink.flush());
      unawaited(_sink.dispose());
    }
    super.dispose();
  }
}
