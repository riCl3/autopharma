import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'package:autopharma/core/exceptions/app_exception.dart';
import 'package:autopharma/core/logging/diagnostics_config.dart';
import 'package:autopharma/core/logging/mongo_sink.dart';
import 'package:autopharma/core/logging/redactor.dart';

/// Diagnostics service: local queue, breadcrumbs, sessions and error reports.
///
/// Reports go to MongoDB Atlas when [DiagnosticsConfig.mongoUri] is set. When
/// it is not set, every method is a no-op.
///
/// The service never throws. Errors inside logging are swallowed so a broken
/// connection or a full disk can never crash the app.
class Diagnostics {
  Diagnostics._();

  static final Diagnostics instance = Diagnostics._();

  DiagnosticsConfig? _config;
  MongoSink? _sink;
  bool _initialized = false;
  bool _enabled = false;
  bool _verbose = false;

  String _installationId = '';
  String _sessionId = '';
  int _launchCount = 0;
  String? _firstSeen;
  late DateTime _sessionStartedAt;
  String? _screen;
  String? _previousScreen;
  DateTime? _lastActionAt;
  Map<String, Object?> _device = const {};

  final List<Map<String, Object?>> _breadcrumbs = [];
  final Map<String, List<Map<String, Object?>>> _queues = {};
  int _seq = 0;

  File? _queueFile;
  File? _sessionFile;
  File? _installationFile;
  Timer? _timer;
  Timer? _persistTimer;
  Future<void>? _flushing;
  DateTime? _retryAfter;

  bool get isEnabled => _enabled;
  bool get isVerbose => _verbose;
  String get sessionId => _sessionId;
  String get installationId => _installationId;

  /// Starts the pipeline. Safe to call more than once.
  Future<void> init(DiagnosticsConfig config) async {
    if (_initialized) return;
    _initialized = true;
    _config = config;
    if (!config.enabled) return;

    _verbose = config.verbose || kDebugMode;
    _sessionStartedAt = DateTime.now().toUtc();
    _sessionId = const Uuid().v4();

    await _initStorage();
    _device = _deviceInfo();
    await _loadInstallation();
    await _recoverPreviousSession();
    await _writeSessionMarker();

    _enqueue(DiagnosticsConfig.installationsCollection, {
      ..._common(),
      'first_seen': _firstSeen,
      'last_seen': _nowIso(),
      'launch_count': _launchCount,
    });
    _enqueue(DiagnosticsConfig.sessionsCollection, {
      ..._common(),
      'exit_type': 'active',
      'started_at': _sessionStartedAt.toIso8601String(),
      'ended_at': null,
      'duration_ms': null,
    });

    _sink = MongoSink(
      uri: config.mongoUri,
      databaseName: config.database,
    );
    _enabled = true;
    _timer = Timer.periodic(config.flushInterval, (_) => unawaited(flush()));
    info(
      'app.start',
      category: 'lifecycle',
      data: {'launch_count': _launchCount},
    );
  }

  /// Turns verbose (`info`) upload on or off at runtime.
  void setVerbose(bool value) {
    _verbose = value;
  }

  /// Records the current screen (route path) and a navigation breadcrumb.
  void setScreen(String? screen) {
    if (!_enabled) return;
    if (screen == _screen) return;
    _previousScreen = _screen;
    _screen = screen;
    info(
      'navigation',
      category: 'navigation',
      data: {'from': _previousScreen, 'to': screen},
    );
  }

  /// Records an informational event. Kept as a breadcrumb always; uploaded to
  /// the `logs` collection only in verbose mode.
  void info(
    String event, {
    String category = 'app',
    String? message,
    Map<String, Object?>? data,
  }) {
    _log(
      'info',
      event,
      category: category,
      message: message,
      data: data,
    );
  }

  /// Records a warning. Always uploaded to the `logs` collection.
  void warn(
    String event, {
    String category = 'app',
    String? message,
    Map<String, Object?>? data,
  }) {
    _log(
      'warn',
      event,
      category: category,
      message: message,
      data: data,
    );
  }

  /// Records an error or crash in the `errors` collection.
  void recordError(
    Object error,
    StackTrace? stackTrace, {
    String source = 'handled_exception',
    String category = 'error',
    bool handled = true,
    String? message,
    String? library,
    String? context,
    Map<String, Object?>? data,
    Map<String, String>? recordIds,
  }) {
    if (!_enabled) return;
    try {
      final now = DateTime.now().toUtc();
      final errorType = error.runtimeType.toString();
      final errMessage =
          message ?? (error is AppException ? error.message : error.toString());
      final stack = stackTrace?.toString() ?? '';
      final safeData = data == null ? null : redactMap(data);
      final safeIds = recordIds == null
          ? null
          : <String, Object?>{
              for (final entry in recordIds.entries)
                entry.key: truncate(entry.value, 200),
            };
      final fingerprint = _fingerprint(
        '$errorType|$errMessage|${_topFrames(stack)}',
      );

      _addBreadcrumb({
        'ts': now.toIso8601String(),
        'level': 'error',
        'event': '$source:$errorType',
        'data': {'message': truncate(errMessage, 200)},
      });

      _enqueue(DiagnosticsConfig.errorsCollection, {
        ..._common(),
        'level': 'error',
        'source': source,
        'category': category,
        'handled': handled,
        'error_type': errorType,
        'message': truncate(errMessage, 4000),
        'original_error': error is AppException && error.original != null
            ? truncate(error.original.toString(), 2000)
            : null,
        'stack_trace': truncate(stack, 20000),
        'library': library,
        'context': context,
        'fingerprint': fingerprint,
        'data': safeData,
        'record_ids': safeIds,
        'breadcrumbs': List<Map<String, Object?>>.from(_breadcrumbs),
        'previous_screen': _previousScreen,
        'seconds_since_launch': _secondsSince(_sessionStartedAt, now),
        'seconds_since_last_action': _lastActionAt == null
            ? null
            : _secondsSince(_lastActionAt!, now),
        'state': {
          'queue_size': _totalQueued(),
          'session_id': _sessionId,
        },
      });
      _lastActionAt = now;
      unawaited(flush());
    } catch (_) {
      // Diagnostics must never break the app.
    }
  }

  /// Records a Flutter framework error (`FlutterError.onError`).
  void recordFlutterError(FlutterErrorDetails details) {
    if (!_enabled) return;
    String? context;
    try {
      context = details.context?.toDescription();
    } catch (_) {
      context = null;
    }
    recordError(
      details.exception,
      details.stack,
      source: 'flutter_error',
      handled: false,
      message: details.exceptionAsString(),
      library: details.library,
      context: context,
      data: {
        'information_collector': details.informationCollector == null
            ? null
            : 'present',
      },
    );
  }

  /// Ends the current session and makes a best-effort flush.
  Future<void> endSession({String exitType = 'normal'}) async {
    if (!_enabled) return;
    try {
      final ended = DateTime.now().toUtc();
      _timer?.cancel();
      _persistTimer?.cancel();
      _enqueue(DiagnosticsConfig.sessionsCollection, {
        ..._common(),
        'exit_type': exitType,
        'started_at': _sessionStartedAt.toIso8601String(),
        'ended_at': ended.toIso8601String(),
        'duration_ms': ended.difference(_sessionStartedAt).inMilliseconds,
        'breadcrumbs_count': _breadcrumbs.length,
        'last_action_at': _lastActionAt?.toIso8601String(),
      });
      final file = _sessionFile;
      if (file != null) {
        try {
          if (await file.exists()) await file.delete();
        } catch (_) {
          // Ignore; the marker is only used to detect unclean exits.
        }
      }
      await flush(force: true).timeout(const Duration(seconds: 4));
    } catch (_) {
      // Ignore: the app is closing.
    }
  }

  /// Sends queued documents in batches. Safe to call often.
  Future<void> flush({bool force = false}) {
    if (!_enabled) return Future<void>.value();
    final retryAfter = _retryAfter;
    if (!force && retryAfter != null && DateTime.now().isBefore(retryAfter)) {
      return Future<void>.value();
    }
    final running = _flushing;
    if (running != null) return running;
    final future = _flushInternal().whenComplete(() {
      _flushing = null;
    });
    _flushing = future;
    return future;
  }

  Future<void> _flushInternal() async {
    final sink = _sink;
    final config = _config;
    if (sink == null || config == null) return;
    var failed = false;
    try {
      for (final collection in List<String>.from(_queues.keys)) {
        final queue = _queues[collection];
        if (queue == null || queue.isEmpty) continue;
        while (queue.isNotEmpty) {
          final batch = queue.take(config.batchSize).toList();
          final ok = await sink.insertMany(collection, [
            for (final doc in batch) Map<String, dynamic>.from(doc),
          ]);
          if (!ok) {
            failed = true;
            break;
          }
          queue.removeRange(0, batch.length);
        }
        if (failed) break;
      }
    } catch (_) {
      failed = true;
    }
    _retryAfter = failed
        ? DateTime.now().add(const Duration(seconds: 20))
        : null;
    await _persistQueue();
  }

  // ---------------------------------------------------------------------------
  // Logging internals
  // ---------------------------------------------------------------------------

  void _log(
    String level,
    String event, {
    String category = 'app',
    String? message,
    Map<String, Object?>? data,
  }) {
    if (!_enabled) return;
    try {
      final config = _config;
      if (config == null) return;
      final now = DateTime.now().toUtc();
      final safeData = data == null ? null : redactMap(data);
      _addBreadcrumb({
        'ts': now.toIso8601String(),
        'level': level,
        'event': event,
        'data': safeData,
      });
      _lastActionAt = now;
      if (level == 'warn' || _verbose) {
        _enqueue(DiagnosticsConfig.logsCollection, {
          ..._common(),
          'level': level,
          'category': category,
          'event': event,
          'message': message == null ? null : truncate(message),
          'data': safeData,
          'seq': ++_seq,
        });
      }
    } catch (_) {
      // Diagnostics must never break the app.
    }
  }

  void _addBreadcrumb(Map<String, Object?> entry) {
    final limit = _config?.breadcrumbLimit ?? 100;
    _breadcrumbs.add(entry);
    while (_breadcrumbs.length > limit) {
      _breadcrumbs.removeAt(0);
    }
  }

  Map<String, Object?> _common() {
    final config = _config!;
    final now = DateTime.now();
    return <String, Object?>{
      'ts': now.toUtc().toIso8601String(),
      'ts_local': now.toIso8601String(),
      'tz_offset_min': now.timeZoneOffset.inMinutes,
      'session_id': _sessionId,
      'installation_id': _installationId,
      'app_version': config.appVersion,
      'build_number': config.buildNumber,
      'git_commit': config.gitCommit.isEmpty ? null : config.gitCommit,
      'build_mode': kDebugMode
          ? 'debug'
          : (kProfileMode ? 'profile' : 'release'),
      'screen': _screen,
      'memory_rss_mb': _rssMb(),
      ..._device,
    };
  }

  Map<String, Object?> _deviceInfo() {
    final info = <String, Object?>{};
    try {
      info['platform'] = Platform.operatingSystem;
      info['os_version'] = Platform.operatingSystemVersion;
      info['hostname'] = Platform.localHostname;
      info['processor_count'] = Platform.numberOfProcessors;
      info['dart_version'] = Platform.version;
    } catch (_) {
      // Ignore missing platform details.
    }
    try {
      final dispatcher = WidgetsBinding.instance.platformDispatcher;
      info['locale'] = dispatcher.locale.toLanguageTag();
      final view = dispatcher.implicitView;
      if (view != null) {
        final size = view.physicalSize;
        final dpr = view.devicePixelRatio;
        info['screen_physical_width'] = size.width.round();
        info['screen_physical_height'] = size.height.round();
        info['device_pixel_ratio'] = dpr;
        if (dpr > 0) {
          info['screen_logical_width'] = (size.width / dpr).round();
          info['screen_logical_height'] = (size.height / dpr).round();
        }
      }
    } catch (_) {
      // Flutter view data is optional.
    }
    return info;
  }

  int? _rssMb() {
    try {
      return (ProcessInfo.currentRss / (1024 * 1024)).round();
    } catch (_) {
      return null;
    }
  }

  double _secondsSince(DateTime from, DateTime to) {
    final ms = to.difference(from).inMilliseconds;
    return (ms / 1000).roundToDouble();
  }

  /// Stable FNV-1a 32-bit hash used to group identical errors in Atlas.
  String _fingerprint(String input) {
    var hash = 0x811c9dc5;
    for (final unit in input.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  String _topFrames(String stack) {
    final lines = stack
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .take(6);
    return lines
        .map(
          (line) => line
              .replaceAll(RegExp(r'\(.*\)'), '')
              .replaceAll(RegExp(r'[0-9a-f]{8,}'), '#')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim(),
        )
        .join(' <- ');
  }

  String _nowIso() => DateTime.now().toUtc().toIso8601String();

  // ---------------------------------------------------------------------------
  // Queue and local storage
  // ---------------------------------------------------------------------------

  int _totalQueued() =>
      _queues.values.fold<int>(0, (sum, list) => sum + list.length);

  void _enqueue(String collection, Map<String, Object?> doc) {
    final config = _config;
    if (config == null) return;
    final queue = _queues.putIfAbsent(collection, () => []);
    queue.add(doc);
    _trimQueues(config);
    _schedulePersist();
  }

  void _trimQueues(DiagnosticsConfig config) {
    void trim(String name, int limit) {
      final queue = _queues[name];
      if (queue != null && queue.length > limit) {
        queue.removeRange(0, queue.length - limit);
      }
    }

    trim(DiagnosticsConfig.logsCollection, config.maxQueue);
    trim(DiagnosticsConfig.errorsCollection, config.maxQueue ~/ 5);
    trim(DiagnosticsConfig.sessionsCollection, 500);
    trim(DiagnosticsConfig.installationsCollection, 100);
  }

  void _schedulePersist() {
    if (_queueFile == null) return;
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_persistQueue());
    });
  }

  Future<void> _initStorage() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory(p.join(base.path, 'diagnostics'));
      await dir.create(recursive: true);
      _queueFile = File(p.join(dir.path, 'pending.json'));
      _sessionFile = File(p.join(dir.path, 'active_session.json'));
      _installationFile = File(p.join(dir.path, 'installation.json'));
      await _loadQueue();
    } catch (_) {
      // Continue without file persistence (in-memory queue only).
      _queueFile = null;
      _sessionFile = null;
      _installationFile = null;
    }
  }

  Future<void> _loadQueue() async {
    final file = _queueFile;
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final queues = decoded['queues'];
      if (queues is! Map) return;
      for (final entry in queues.entries) {
        final list = entry.value;
        if (list is! List) continue;
        _queues[entry.key.toString()] = [
          for (final item in list)
            if (item is Map) Map<String, Object?>.from(item),
        ];
      }
      final config = _config;
      if (config != null) _trimQueues(config);
    } catch (_) {
      // A corrupt queue file is ignored; new events still work.
    }
  }

  Future<void> _persistQueue() async {
    final file = _queueFile;
    if (file == null) return;
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      final payload = jsonEncode({'version': 1, 'queues': _queues});
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(payload, flush: true);
      if (await file.exists()) await file.delete();
      await tmp.rename(file.path);
    } catch (_) {
      // Ignore disk errors; the in-memory queue still works.
    }
  }

  Future<void> _loadInstallation() async {
    String? id;
    String? firstSeen;
    var launches = 0;
    final file = _installationFile;
    if (file != null) {
      try {
        if (await file.exists()) {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is Map) {
            if (decoded['installation_id'] is String) {
              id = decoded['installation_id'] as String;
            }
            if (decoded['first_seen'] is String) {
              firstSeen = decoded['first_seen'] as String;
            }
            if (decoded['launch_count'] is int) {
              launches = decoded['launch_count'] as int;
            }
          }
        }
      } catch (_) {
        // Start a fresh installation record.
      }
    }
    _installationId = (id == null || id.isEmpty)
        ? const Uuid().v4()
        : id;
    _firstSeen = firstSeen ?? _nowIso();
    _launchCount = launches + 1;
    if (file != null) {
      try {
        await file.writeAsString(
          jsonEncode({
            'installation_id': _installationId,
            'first_seen': _firstSeen,
            'launch_count': _launchCount,
          }),
          flush: true,
        );
      } catch (_) {
        // Ignore disk errors.
      }
    }
  }

  Future<void> _recoverPreviousSession() async {
    final file = _sessionFile;
    if (file == null) return;
    try {
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final previousId = decoded['session_id'];
      if (previousId is! String || previousId.isEmpty) return;
      _enqueue(DiagnosticsConfig.sessionsCollection, {
        ..._common(),
        'session_id': previousId,
        'exit_type': 'unknown',
        'started_at': decoded['started_at'],
        'ended_at': null,
        'duration_ms': null,
        'note':
            'Previous session did not close cleanly (crash or force kill).',
      });
    } catch (_) {
      // Ignore a corrupt marker.
    }
  }

  Future<void> _writeSessionMarker() async {
    final file = _sessionFile;
    if (file == null) return;
    try {
      await file.writeAsString(
        jsonEncode({
          'session_id': _sessionId,
          'started_at': _sessionStartedAt.toIso8601String(),
        }),
        flush: true,
      );
    } catch (_) {
      // Ignore disk errors.
    }
  }
}
