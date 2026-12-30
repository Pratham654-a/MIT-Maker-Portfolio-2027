import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'speech_recognition_service.dart';

/// Speech capture used only by standalone voice notes.
///
/// It exposes a reviewed transcript string and has no command parser,
/// confirmation gate or database access. A note can only be saved by the
/// explicit editor save action.
abstract interface class NoteSpeechService implements Listenable {
  SpeechStatus get status;
  String get partial;
  String? get transcriptText;
  SpeechLanguage? get transcriptLanguage;
  Future<MicrophonePermission> permission({bool request = false});
  Future<SpeechStatus> availability(SpeechLanguage language);
  Future<void> start(SpeechLanguage language);
  Future<void> stop();
  void cancel();
  void clearTranscript();
  void dispose();
}

class AndroidNoteSpeechService extends ChangeNotifier
    with WidgetsBindingObserver
    implements NoteSpeechService {
  AndroidNoteSpeechService() {
    if (_owner != null) {
      throw StateError('Note speech service already attached');
    }
    _channel.setMethodCallHandler(_event);
    _owner = this;
    WidgetsBinding.instance.addObserver(this);
  }

  static const _channel = MethodChannel('vakildesk/note_speech');
  static AndroidNoteSpeechService? _owner;
  static int _serial = 0;

  int _id = 0;
  Timer? _deadline;
  bool _prompt = false;
  SpeechLanguage? _language;
  String _partial = '';
  String? _transcriptText;
  SpeechStatus _status = SpeechStatus.idle;

  @override
  SpeechStatus get status => _status;
  @override
  String get partial => _partial;
  @override
  String? get transcriptText => _transcriptText;
  @override
  SpeechLanguage? get transcriptLanguage => _language;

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
      // Native lifecycle and watchdog destroy the recognizer independently.
    }
  }

  void _reset() {
    final previous = _id;
    _id = ++_serial;
    _deadline?.cancel();
    if (_active) unawaited(_release(previous));
    _partial = '';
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
    if (_active || _prompt || _transcriptText != null) return SpeechStatus.busy;
    _reset();
    final id = _id;
    _language = language;
    _publish(probe ? SpeechStatus.checking : SpeechStatus.starting);
    if (_id != id) return SpeechStatus.interrupted;
    try {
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
      _end(switch (error) {
        TimeoutException() => SpeechStatus.timeout,
        MissingPluginException() => SpeechStatus.unavailable,
        PlatformException(:final code) => _failure(code),
        _ => SpeechStatus.error,
      });
    }
    return status;
  }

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
      if (id == _id) {
        _end(switch (error) {
          TimeoutException() => SpeechStatus.timeout,
          MissingPluginException() => SpeechStatus.unavailable,
          PlatformException(:final code) => _failure(code),
          _ => SpeechStatus.error,
        });
      }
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
      _reset();
      _transcriptText = text.trim();
      _publish(SpeechStatus.awaitingReview);
    } else {
      _end(type == 'final' ? SpeechStatus.noMatch : SpeechStatus.error);
    }
  }

  @override
  void cancel() => _end(SpeechStatus.idle);

  @override
  void clearTranscript() {
    _reset();
    _transcriptText = null;
    _language = null;
    _publish(SpeechStatus.idle);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _active) {
      _end(SpeechStatus.interrupted);
    }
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
