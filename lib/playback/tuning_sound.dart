import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// Plays the two original local effects using reusable, independent voices.
/// The broadcast player and its cache settings are left untouched.
class TuningSound {
  final _static = _EffectVoice('tuning_static', .80);
  final _mechanism = _EffectVoice('tuning_tick', .65);
  bool _disposed = false;
  double _gain = 100;
  bool _acquiring = false;
  bool _previewing = false;
  Timer? _previewTimer;

  /// Load the bundled waveforms before the first movement of the dial.
  Future<void> prepare() async {
    try {
      await Future.wait([_static.prepare(), _mechanism.prepare()]);
    } catch (error) {
      debugPrint('[tuning sound] Preparation failed: $error');
    }
  }

  /// Trigger one mechanical tick without blocking the broadcast receiver.
  Future<void> tick(double volume) async {
    if (_disposed || volume <= 0) return;
    _gain = volume;
    await _mechanism.play(() => _gain);
  }

  /// Follow receiver acquisition and buffering, independent of stream opening.
  Future<void> setStatic(bool active, double volume) async {
    if (_disposed) return;
    _acquiring = active;
    if (active) {
      _previewTimer?.cancel();
      _previewing = false;
    }
    _gain = volume;
    await _static.requestLoop(_acquiring || _previewing, _gain);
  }

  /// Audition static for two seconds without changing the broadcast station.
  Future<void> preview(double volume) async {
    if (_disposed || volume <= 0) return;
    _gain = volume;
    _previewing = true;
    await _static.requestLoop(true, _gain);
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(seconds: 2), () {
      _previewing = false;
      unawaited(_static.requestLoop(_acquiring, _gain));
    });
  }

  /// Follow the gain and mute controls while an effect is audible.
  Future<void> updateGain(double volume) async {
    _gain = volume;
    if (_previewing) {
      await _static.requestLoop(_acquiring || _previewing, volume);
    }
    await _mechanism.setGain(volume);
  }

  /// Release both sound effect players and their subscriptions.
  Future<void> dispose() async {
    _disposed = true;
    _previewTimer?.cancel();
    await Future.wait([_static.dispose(), _mechanism.dispose()]);
  }
}

class _EffectVoice {
  _EffectVoice(this.name, this.relativeGain);
  final String name;
  final double relativeGain;
  Player? _player;
  Future<Media>? _media;
  StreamSubscription<String>? _errors;
  bool _busy = false;
  bool _disposed = false;
  final _finished = Completer<void>();
  Future<void> _loopCommands = Future<void>.value();
  bool _loopWanted = false;
  bool _loopRunning = false;
  double _loopGain = 0;

  // Serialize changes and read the latest desired state after each await.
  // A fast dial movement cannot leave an obsolete loop running.
  Future<void> requestLoop(bool wanted, double volume) {
    if (_disposed) return Future<void>.value();
    _loopWanted = wanted;
    _loopGain = volume;
    return _loopCommands = _loopCommands.then((_) => _reconcileLoop());
  }

  Future<void> _reconcileLoop() async {
    if (_disposed) return;
    try {
      if (!_loopWanted) {
        if (_loopRunning) {
          await _player?.setVolume(0);
          await _player?.stop();
          _loopRunning = false;
        }
        return;
      }
      if (!_loopRunning) {
        final media = await (_media ??= _load());
        if (_disposed || !_loopWanted) return;
        final player = _ensurePlayer();
        await player.open(media, play: false);
        // Native file looping has no per-burst silence or completion timer.
        await player.setPlaylistMode(PlaylistMode.single);
        await player.setVolume(_loopGain * relativeGain);
        if (_disposed || !_loopWanted) {
          await player.stop();
          return;
        }
        await player.play();
        _loopRunning = true;
        debugPrint('[tuning sound:$name] Continuous static started.');
      } else {
        await _player?.setVolume(_loopGain * relativeGain);
      }
      if (!_loopWanted || _disposed) {
        await _player?.stop();
        _loopRunning = false;
      }
    } catch (error) {
      debugPrint('[tuning sound:$name] Continuous playback failed: $error');
      _loopRunning = false;
      _media = null;
      try {
        await _player?.stop();
      } catch (_) {
        // A failed optional sound must not affect the broadcast.
      }
    }
  }

  Future<Media> _load() async {
    final data = await rootBundle.load('assets/audio/$name.wav');
    // Load the actual bundled bytes. This avoids native asset URI resolution
    // and handles paths with spaces in the Windows development directory.
    return Media.memory(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      type: 'audio/wav',
    );
  }

  Future<void> prepare() async {
    if (_disposed) return;
    try {
      await (_media ??= _load());
    } catch (_) {
      _media = null;
      rethrow;
    }
    if (_disposed) return;
    _ensurePlayer();
    debugPrint('[tuning sound:$name] Asset prepared.');
  }

  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = Player();
    _player = player;
    _errors = player.stream.error.listen((error) {
      debugPrint('[tuning sound:$name] Native error: $error');
    });
    return player;
  }

  Future<void> play(double Function() gain) async {
    if (_disposed || _busy || gain() <= 0) return;
    _busy = true;
    StreamSubscription<bool>? completion;
    Timer? deadline;
    try {
      final media = await (_media ??= _load());
      if (_disposed || gain() <= 0) return;
      final player = _ensurePlayer();
      await player.setVolume(gain() * relativeGain);
      if (_disposed) return;
      final played = Completer<void>();
      completion = player.stream.completed.listen((done) {
        if (done && !played.isCompleted) played.complete();
      });
      // Reopen the clip: seeking a completed 65 ms file did not reliably
      // restart playback. Let the native player report actual completion.
      debugPrint(
        '[tuning sound:$name] Opening at gain ${gain() * relativeGain}.',
      );
      await player.open(media, play: true);
      if (_disposed) return;
      deadline = Timer(const Duration(milliseconds: 1500), () {
        if (!played.isCompleted) {
          debugPrint('[tuning sound:$name] No completion event received.');
          played.complete();
        }
      });
      await Future.any([played.future, _finished.future]);
      if (!_disposed) {
        await player.stop();
        debugPrint('[tuning sound:$name] Finished.');
      }
    } catch (error) {
      debugPrint('[tuning sound:$name] Playback failed: $error');
      _media = null;
    } finally {
      deadline?.cancel();
      await completion?.cancel();
      _busy = false;
    }
  }

  Future<void> setGain(double volume) async {
    try {
      await _player?.setVolume(volume * relativeGain);
    } catch (error) {
      debugPrint('[tuning sound:$name] Gain update failed: $error');
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    if (!_finished.isCompleted) _finished.complete();
    await _loopCommands;
    await _errors?.cancel();
    await _player?.dispose();
    _player = null;
  }
}
