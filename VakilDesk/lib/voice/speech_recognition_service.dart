import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'vakildesk_voice_service.dart';

enum SpeechLanguage {
  marathi('mr-IN'),
  hindi('hi-IN'),
  english('en-IN');

  const SpeechLanguage(this.tag);
  final String tag;
}

enum MicrophonePermission { granted, denied, blocked, unavailable }

enum SpeechStatus {
  idle,
  checking,
  available,
  starting,
  listening,
  stopping,
  awaitingReview,
  unavailable,
  modelMissing,
  permissionDenied,
  busy,
  error,
  timeout,
  interrupted,
  noMatch,
}

/// A fresh object for each final result, even when two commands sound alike.
/// Only this object, never partial text, can be submitted by the review UI.
final class Transcript {
  const Transcript._(this.text, this.language);
  final String text;
  final SpeechLanguage language;
}

abstract interface class SpeechRecognitionService implements Listenable {
  SpeechStatus get status;
  String get partial;
  Transcript? get transcript;
  Future<MicrophonePermission> permission({bool request = false});
  Future<SpeechStatus> availability(SpeechLanguage language);
  Future<void> start(SpeechLanguage language);
  Future<void> stop();
  void cancel();
  Future<VoiceResult?> submitReviewed(Transcript reviewed);
  Future<VoiceResult?> submitTyped(String command);
  void dispose();
}

/// One owner per Flutter engine. Permission prompts, capture and submission
/// are distinct user gestures. No recognition event ever calls review/confirm.
final class AndroidSpeechService extends ChangeNotifier
    with WidgetsBindingObserver
    implements SpeechRecognitionService {
  AndroidSpeechService(VakilDeskVoiceService commands)
    : this._(commands.review, commands.cancel);

  @visibleForTesting
  AndroidSpeechService.forTesting(
    Future<VoiceResult> Function(String) review,
    VoidCallback revoke,
  ) : this._(review, revoke);

  AndroidSpeechService._(this._review, this._revoke) {
    if (_owner != null) throw StateError('Speech service already attached');
    _channel.setMethodCallHandler(_event);
    _owner = this;
    WidgetsBinding.instance.addObserver(this);
  }

  static const _channel = MethodChannel('vakildesk/speech');
  static AndroidSpeechService? _owner;
  static int _serial = 0;
  final Future<VoiceResult> Function(String) _review;
  final VoidCallback _revoke;
  int _id = 0;
  Timer? _deadline;
  bool _prompt = false;
  SpeechLanguage? _language;
  String _partial = '';
  Transcript? _transcript;
  SpeechStatus _status = SpeechStatus.idle;

  @override
  SpeechStatus get status => _status;
  @override
  String get partial => _partial;
  @override
  Transcript? get transcript => _transcript;
  bool get _attached => identical(_owner, this);
  bool get _foreground =>
      _attached &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _active => const {
    SpeechStatus.checking,
    SpeechStatus.starting,
    SpeechStatus.listening,
    SpeechStatus.stopping,
  }.contains(status);

  static SpeechStatus _failure(Object? code) => switch (code) {
    'permissionDenied' => SpeechStatus.permissionDenied,
    'modelMissing' => SpeechStatus.modelMissing,
    'unavailable' => SpeechStatus.unavailable,
    'busy' => SpeechStatus.busy,
    'timeout' => SpeechStatus.timeout,
    'interrupted' => SpeechStatus.interrupted,
    'noMatch' => SpeechStatus.noMatch,
    _ => SpeechStatus.error,
  };

  @override
  Future<MicrophonePermission> permission({bool request = false}) async {
    if (!_foreground || _active || _prompt) {
      return MicrophonePermission.unavailable;
    }
    _prompt = true;
    try {
      final value = await _channel
          .invokeMethod<Object?>(request ? 'requestPermission' : 'permission')
          .timeout(const Duration(seconds: 45));
      if (!_attached) return MicrophonePermission.unavailable;
      return switch (value) {
        'granted' => MicrophonePermission.granted,
        'denied' => MicrophonePermission.denied,
        'blocked' => MicrophonePermission.blocked,
        _ => MicrophonePermission.unavailable,
      };
    } catch (_) {
      return MicrophonePermission.unavailable;
    } finally {
      _prompt = false;
    }
  }

  void _publish(SpeechStatus value) {
    _status = value;
    notifyListeners();
  }

  Future<void> _release(int id) async {
    try {
      await _channel
          .invokeMethod<void>('cancel', {'id': id})
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      // Native lifecycle and watchdog independently destroy the recognizer.
    }
  }

  void _reset() {
    final previous = _id;
    _id = ++_serial;
    _deadline?.cancel();
    if (_active) unawaited(_release(previous));
    _partial = '';
    _transcript = null;
    _language = null;
    _revoke();
    _status = SpeechStatus.idle;
  }

  void _end(SpeechStatus result) {
    if (!_attached) return;
    _reset();
    _publish(result);
  }

  void _watch(int id, int seconds) {
    _deadline?.cancel();
    _deadline = Timer(Duration(seconds: seconds), () {
      if (_attached && _id == id) _end(SpeechStatus.timeout);
    });
  }

  @override
  Future<SpeechStatus> availability(SpeechLanguage language) =>
      _begin(language, probe: true);

  @override
  Future<void> start(SpeechLanguage language) async {
    await _begin(language, probe: false);
  }

  Future<SpeechStatus> _begin(
    SpeechLanguage language, {
    required bool probe,
  }) async {
    if (!_foreground) return SpeechStatus.interrupted;
    if (_active || _prompt || transcript != null) return SpeechStatus.busy;
    _reset();
    final id = _id;
    _language = language;
    _publish(probe ? SpeechStatus.checking : SpeechStatus.starting);
    if (_id != id) return SpeechStatus.interrupted;
    try {
      // Native start checks permission and installed support again on the
      // very recognizer that will listen. Cached availability is never used.
      final value = await _channel
          .invokeMethod<Object?>(probe ? 'availability' : 'start', {
            'id': id,
            'language': language.tag,
          })
          .timeout(const Duration(seconds: 8));
      if (_id != id) return SpeechStatus.interrupted;
      if (probe) {
        _publish(
          value == 'available' ? SpeechStatus.available : _failure(value),
        );
      } else if (value == null) {
        _watch(id, 30);
        _publish(SpeechStatus.listening);
      } else {
        _end(SpeechStatus.error);
      }
    } catch (error) {
      if (_id != id) return SpeechStatus.interrupted;
      _end(_exception(error));
    }
    return status;
  }

  SpeechStatus _exception(Object error) => switch (error) {
    TimeoutException() => SpeechStatus.timeout,
    MissingPluginException() => SpeechStatus.unavailable,
    PlatformException(:final code) => _failure(code),
    _ => SpeechStatus.error,
  };

  @override
  Future<void> stop() async {
    if (!_attached) return;
    if (status == SpeechStatus.starting || status == SpeechStatus.checking) {
      cancel();
      return;
    }
    if (status != SpeechStatus.listening) return;
    final id = _id;
    _watch(id, 5);
    _publish(SpeechStatus.stopping);
    if (id != _id) return;
    try {
      await _channel
          .invokeMethod<void>('stop', {'id': id})
          .timeout(const Duration(seconds: 5));
    } catch (error) {
      if (id == _id) _end(_exception(error));
    }
  }

  Future<void> _event(MethodCall call) async {
    final data = call.arguments;
    if (!_foreground ||
        call.method != 'event' ||
        data is! Map ||
        data['id'] is! int ||
        data['id'] != _id ||
        !_active ||
        status == SpeechStatus.checking) {
      return;
    }
    final type = data['type'];
    if (type == 'error') {
      _end(_failure(data['code']));
      return;
    }
    if (status == SpeechStatus.starting) {
      _end(SpeechStatus.error);
      return;
    }
    final text = data['text'];
    if (text is! String || text.length > 1024) {
      _end(SpeechStatus.error);
      return;
    }
    if (type == 'partial') {
      if (status == SpeechStatus.listening && text != partial) {
        _partial = text;
        notifyListeners();
      }
    } else if (type == 'final' && text.trim().isNotEmpty) {
      final language = _language!;
      _reset();
      _transcript = Transcript._(text.trim(), language);
      _publish(SpeechStatus.awaitingReview);
    } else {
      _end(type == 'final' ? SpeechStatus.noMatch : SpeechStatus.error);
    }
  }

  @override
  Future<VoiceResult?> submitReviewed(Transcript reviewed) async {
    if (!_foreground || !identical(reviewed, transcript)) return null;
    return _submit(reviewed.text);
  }

  @override
  Future<VoiceResult?> submitTyped(String command) async {
    if (!_foreground) return null;
    return _submit(command);
  }

  Future<VoiceResult?> _submit(String command) async {
    _reset();
    final id = _id;
    _publish(SpeechStatus.idle);
    if (id != _id || command.trim().isEmpty) return null;
    final result = await _review(command);
    return id == _id && _foreground ? result : null;
  }

  @override
  void cancel() => _end(SpeechStatus.idle);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _end(SpeechStatus.interrupted);
  }

  @override
  void dispose() {
    if (!_attached) return;
    WidgetsBinding.instance.removeObserver(this);
    _channel.setMethodCallHandler(null);
    _reset();
    _owner = null;
    super.dispose();
  }
}
