import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Material;

import 'master_c/labels.dart';

enum AppBuildMode { production, evaluation }

/// Build-time application configuration.
///
/// The Android build writes a boolean resource for each flavour. This class
/// reads that immutable value at startup and selects one of two fixed
/// configurations. There is no user-facing switch that can turn a production
/// installation into an evaluation installation.
class AppConfig {
  const AppConfig._({
    required this.mode,
    required this.databaseName,
    required this.documentVaultDirectoryName,
  });

  static const productionDatabaseName = 'vakildesk.db';
  static const evaluationDatabaseName = 'vakildesk_synthetic_test.db';
  static const productionVaultDirectoryName = 'document_vault';
  static const evaluationVaultDirectoryName = 'evaluation_document_vault';

  static const production = AppConfig._(
    mode: AppBuildMode.production,
    databaseName: productionDatabaseName,
    documentVaultDirectoryName: productionVaultDirectoryName,
  );

  static const evaluation = AppConfig._(
    mode: AppBuildMode.evaluation,
    databaseName: evaluationDatabaseName,
    documentVaultDirectoryName: evaluationVaultDirectoryName,
  );

  static const _channel = MethodChannel('vakildesk/app_config');

  static AppConfig? _current;
  static bool _initialized = false;

  final AppBuildMode mode;
  final String databaseName;
  final String documentVaultDirectoryName;

  bool get isEvaluation => mode == AppBuildMode.evaluation;

  static AppConfig get current {
    if (_current != null) return _current!;
    if (!Platform.isAndroid) return production;
    throw StateError('Android build identity has not been verified.');
  }

  static AppConfig verifyAndroidBuild(Map<String, Object?>? result) {
    final evaluationFlag = result?['evaluation'];
    final id = result?['applicationId'];
    if (evaluationFlag is bool) {
      if (evaluationFlag && id == 'com.vakildesk.vakildesk.evaluation') {
        return evaluation;
      }
      if (!evaluationFlag && id == 'com.vakildesk.vakildesk') {
        return production;
      }
    }
    throw StateError('Invalid Android build identity.');
  }

  static bool get initialized => _initialized;

  /// Reads the immutable build flavour from the Android host.
  ///
  /// On a physical Android build the host must answer. A missing or malformed
  /// answer fails closed instead of guessing the database configuration.
  /// Host tests run outside Android and keep the production default unless a
  /// test explicitly overrides the configuration.
  static Future<AppConfig> initialize() async {
    if (_initialized) return current;
    if (!kIsWeb && Platform.isAndroid) {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'buildConfig',
      );
      _current = verifyAndroidBuild(result);
      _initialized = true;
      return current;
    }
    _current = const bool.fromEnvironment('VAKILDESK_EVALUATION')
        ? evaluation
        : production;
    _initialized = true;
    return current;
  }

  @visibleForTesting
  static void overrideForTesting(AppConfig config) {
    if (Platform.isAndroid) throw UnsupportedError('Host tests only');
    _current = config;
    _initialized = true;
  }

  @visibleForTesting
  static void resetForTesting() {
    if (Platform.isAndroid) throw UnsupportedError('Host tests only');
    _current = null;
    _initialized = false;
  }
}

/// Persistent banner shown on every route of an evaluation build.
class EvaluationModeBanner extends StatelessWidget {
  const EvaluationModeBanner({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppConfig.current.isEvaluation) return child;
    return Column(
      children: [
        Material(
          color: const Color(0xFFE4C37B),
          child: SafeArea(
            bottom: false,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Text(
                PracticeLabels.of(
                  context,
                  'EVALUATION BUILD - synthetic data only',
                ),
                semanticsLabel: switch (PracticeLabels.languageOf(context)) {
                  'hi' || 'mr' => null,
                  _ => 'EVALUATION BUILD — SYNTHETIC DATA ONLY',
                },
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF10243D),
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}
