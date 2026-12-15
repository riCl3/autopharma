/// Configuration for the diagnostics pipeline.
///
/// Values come from `--dart-define` so no credentials live in source code:
///
/// ```
/// flutter run -d windows \
///   --dart-define=MONGO_URI="mongodb+srv://user:pass@cluster.mongodb.net/?retryWrites=true&safeAtlas=true" \
///   --dart-define=DIAG_APP_VERSION=1.0.0 \
///   --dart-define=DIAG_BUILD_NUMBER=1 \
///   --dart-define=DIAG_GIT_COMMIT=$(git rev-parse --short HEAD) \
///   --dart-define=DIAG_VERBOSE=true
/// ```
///
/// When [mongoUri] is empty the diagnostics pipeline is disabled, so normal
/// debug and test runs do not touch the network or the file system.
class DiagnosticsConfig {
  const DiagnosticsConfig({
    required this.mongoUri,
    this.database = 'autopharma_diagnostics',
    this.appVersion = '1.0.0',
    this.buildNumber = '1',
    this.gitCommit = '',
    this.verbose = false,
    this.flushInterval = const Duration(seconds: 10),
    this.batchSize = 50,
    this.maxQueue = 2000,
    this.breadcrumbLimit = 100,
  });

  final String mongoUri;
  final String database;
  final String appVersion;
  final String buildNumber;
  final String gitCommit;

  /// When true, `info` events are uploaded too (not only kept as breadcrumbs).
  final bool verbose;

  final Duration flushInterval;
  final int batchSize;
  final int maxQueue;
  final int breadcrumbLimit;

  bool get enabled => mongoUri.trim().isNotEmpty;

  /// Collections used in the Atlas database.
  static const String installationsCollection = 'installations';
  static const String sessionsCollection = 'sessions';
  static const String logsCollection = 'logs';
  static const String errorsCollection = 'errors';

  factory DiagnosticsConfig.fromEnvironment() => const DiagnosticsConfig(
    mongoUri: String.fromEnvironment('MONGO_URI'),
    database: String.fromEnvironment(
      'MONGO_DB',
      defaultValue: 'autopharma_diagnostics',
    ),
    appVersion: String.fromEnvironment(
      'DIAG_APP_VERSION',
      defaultValue: '1.0.0',
    ),
    buildNumber: String.fromEnvironment(
      'DIAG_BUILD_NUMBER',
      defaultValue: '1',
    ),
    gitCommit: String.fromEnvironment('DIAG_GIT_COMMIT'),
    verbose: bool.fromEnvironment('DIAG_VERBOSE'),
  );
}
