import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'playback_engine.dart';

/// Adapts media_kit to Nabhavani's playback interface.
///
/// Native-library experiments are confined to this adapter. The default
/// profile leaves media_kit's caching settings unchanged. The optional
/// radio-cache profile tests longer buffering for live internet audio.
class MediaKitEngine implements ReceiverInstrumentation {
  static const bool _diagnostics = bool.fromEnvironment('NABHAVANI_MPV_LOG');
  static const bool _radioCache = bool.fromEnvironment('NABHAVANI_RADIO_CACHE');

  final Player _player = Player(
    configuration: const PlayerConfiguration(
      logLevel: _diagnostics ? MPVLogLevel.v : MPVLogLevel.error,
    ),
  );
  StreamSubscription<PlayerLog>? _nativeLogSubscription;
  StreamSubscription<bool>? _bufferingSubscription;
  StreamSubscription<bool>? _completionSubscription;
  bool _reportedVersion = false;
  static const _enableAudioMeter = bool.fromEnvironment(
    'NABHAVANI_AUDIO_METER',
    defaultValue: true,
  );
  final _measurements = StreamController<ReceiverMeasurements>.broadcast();
  Timer? _meterTimer;
  int _meterGeneration = 0;
  bool _readingMeters = false;
  Future<void>? _pendingMeterRead;
  bool _attemptedMeter = false;
  bool _audioMeterEnabled = false;

  @override
  Stream<ReceiverMeasurements> get measurements => _measurements.stream;

  // Reading telemetry must not change the stream's buffering settings.
  void _clearMeasurements() {
    _meterGeneration++;
    _meterTimer?.cancel();
    _meterTimer = null;
    if (!_measurements.isClosed) {
      _measurements.add(const ReceiverMeasurements());
    }
  }

  Future<double?> _readNumber(NativePlayer native, String property) async {
    try {
      final raw = (await native.getProperty(property)).trim().toLowerCase();
      if (raw == '-inf' || raw == '-infinity') {
        return -100;
      }
      final result = double.tryParse(raw);
      return result != null && result.isFinite ? result : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sampleMeters(NativePlayer native, int generation) async {
    if (_readingMeters ||
        generation != _meterGeneration ||
        _measurements.isClosed) {
      return;
    }
    _readingMeters = true;
    try {
      final cache = await _readNumber(native, 'demuxer-cache-duration');
      final rms =
          _audioMeterEnabled &&
              _player.state.playing &&
              !_player.state.buffering
          ? await _readNumber(
              native,
              'af-metadata/nabhavani_meter/by-key/lavfi.astats.Overall.RMS_level',
            )
          : null;
      if (generation == _meterGeneration && !_measurements.isClosed) {
        _measurements.add(
          ReceiverMeasurements(
            cacheSeconds: cache != null && cache >= 0 ? cache : null,
            rmsDbfs: rms,
          ),
        );
      }
    } finally {
      _readingMeters = false;
    }
  }

  void _startMeasurements(NativePlayer native) {
    final generation = _meterGeneration;
    _meterTimer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      if (!_readingMeters) {
        _pendingMeterRead = _sampleMeters(native, generation);
        unawaited(_pendingMeterRead);
      }
    });
  }

  /// Creates a player, optionally recording native diagnostics to the console.
  MediaKitEngine() {
    if (_diagnostics) {
      _nativeLogSubscription = _player.stream.log.listen((message) {
        debugPrint('[mpv ${message.level} ${message.prefix}] ${message.text}');
      });
      _bufferingSubscription = _player.stream.buffering.listen((buffering) {
        debugPrint(
          '[radio ${DateTime.now().toIso8601String()}] buffering=$buffering',
        );
      });
      _completionSubscription = _player.stream.completed.listen((completed) {
        debugPrint(
          '[radio ${DateTime.now().toIso8601String()}] completed=$completed',
        );
      });
    }
  }

  @override
  Stream<bool> get playingChanges => _player.stream.playing;

  @override
  Stream<bool> get bufferingChanges => _player.stream.buffering;

  @override
  Stream<Duration> get positionChanges => _player.stream.position;

  @override
  Stream<String> get errors => _player.stream.error;

  @override
  Future<void> open(Uri url) async {
    _clearMeasurements();
    final nativePlayer = _player.platform;
    if (nativePlayer is NativePlayer) {
      if (_diagnostics && !_reportedVersion) {
        for (final property in ['mpv-version', 'ffmpeg-version']) {
          try {
            debugPrint(
              '[radio] $property: ${await nativePlayer.getProperty(property)}',
            );
          } catch (error) {
            debugPrint('[radio] Could not read $property: $error');
          }
        }
        _reportedVersion = true;
      }
      if (_enableAudioMeter && !_attemptedMeter) {
        _attemptedMeter = true;
        try {
          // astats emits measurements without deliberately altering samples.
          // It is an optional native filter, not an audio enhancement.
          await nativePlayer.command([
            'af',
            'add',
            '@nabhavani_meter:astats=metadata=1:reset=1:measure_perchannel=none:measure_overall=RMS_level',
          ]);
          _audioMeterEnabled = true;
          debugPrint('[radio meter] RMS filter requested.');
        } catch (error) {
          debugPrint('[radio meter] Audio measurement unavailable: $error');
        }
      }
      if (_radioCache) {
        // Prefetch up to 30 seconds and wait for five seconds of audio before
        // resuming after an underrun. The byte limit still applies.
        // These are experimental settings, not a guaranteed repair for HLS.
        final settings = <String, String>{
          'cache': 'yes',
          'cache-secs': '30',
          'cache-pause': 'yes',
          'cache-pause-initial': 'yes',
          'cache-pause-wait': '5',
          'network-timeout': '15',
        };
        for (final entry in settings.entries) {
          await nativePlayer.setProperty(entry.key, entry.value);
          if (_diagnostics) {
            debugPrint(
              '[radio] ${entry.key}: ${await nativePlayer.getProperty(entry.key)}',
            );
          }
        }
      }
    }
    if (_diagnostics) debugPrint('[radio] Opening $url');
    await _player.open(Media(url.toString()));
    if (nativePlayer is NativePlayer) {
      _startMeasurements(nativePlayer);
    }
  }

  @override
  Future<void> stop() async {
    _clearMeasurements();
    await _player.stop();
  }

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> dispose() async {
    _clearMeasurements();
    await _pendingMeterRead;
    await _measurements.close();
    await _nativeLogSubscription?.cancel();
    await _bufferingSubscription?.cancel();
    await _completionSubscription?.cancel();
    await _player.dispose();
  }
}
