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
  static const _enableAudioMeter = bool.fromEnvironment(
    'NABHAVANI_AUDIO_METER',
    defaultValue: true,
  );
  static bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;
  static bool get _useMacMeterLogs => _isMac && _enableAudioMeter;
  static const _rmsKey = 'lavfi.astats.Overall.RMS_level';
  static const _rmsFilter =
      'astats=metadata=1:reset=1:measure_perchannel=none:measure_overall=RMS_level';
  static final _rmsLogValue = RegExp(
    r'^Parsed_ametadata_\d+:\s+'
    '${RegExp.escape(_rmsKey)}=(\\S+)',
  );

  final Player _player = Player(
    configuration: PlayerConfiguration(
      // mpv reports FFmpeg's frame metadata at its verbose log level.
      logLevel: _diagnostics || _useMacMeterLogs
          ? MPVLogLevel.v
          : MPVLogLevel.error,
    ),
  );
  StreamSubscription<PlayerLog>? _nativeLogSubscription;
  StreamSubscription<bool>? _bufferingSubscription;
  late final StreamSubscription<bool> _completionSubscription;
  late final StreamSubscription<String> _errorSubscription;
  final _errors = StreamController<String>.broadcast();
  bool _reconnectNetworkStream = false;
  String? _interruptedRead;
  bool _reportedVersion = false;
  final _measurements = StreamController<ReceiverMeasurements>.broadcast();
  Timer? _meterTimer;
  int _meterGeneration = 0;
  bool _readingMeters = false;
  Future<void>? _pendingMeterRead;
  bool _attemptedMeter = false;
  bool _audioMeterEnabled = false;
  final _macMeterAge = Stopwatch();
  double? _macRmsDbfs;

  @override
  Stream<ReceiverMeasurements> get measurements => _measurements.stream;

  // Reading telemetry must not change the stream's buffering settings.
  void _clearMeasurements() {
    _meterGeneration++;
    _meterTimer?.cancel();
    _meterTimer = null;
    _macRmsDbfs = null;
    if (!_measurements.isClosed) {
      _measurements.add(const ReceiverMeasurements());
    }
  }

  Future<double?> _readNumber(NativePlayer native, String property) async {
    try {
      return _parseNumber(await native.getProperty(property));
    } catch (_) {
      return null;
    }
  }

  static double? _parseNumber(String value) {
    final raw = value.trim().toLowerCase();
    if (raw == '-inf' || raw == '-infinity') return -100;
    final result = double.tryParse(raw);
    return result != null && result.isFinite ? result : null;
  }

  Future<double?> _readRms(NativePlayer native) async {
    // libmpv's synchronous filter-metadata query can crash on macOS.
    // The Mac filter publishes RMS over the log stream instead.
    if (_isMac) {
      return _macMeterAge.elapsed < const Duration(milliseconds: 500)
          ? _macRmsDbfs
          : null;
    }
    return _readNumber(native, 'af-metadata/nabhavani_meter/by-key/$_rmsKey');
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
          ? await _readRms(native)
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
    if (_diagnostics || _useMacMeterLogs) {
      _nativeLogSubscription = _player.stream.log.listen((message) {
        if (_useMacMeterLogs && message.prefix == 'ffmpeg') {
          final value = _rmsLogValue.firstMatch(message.text)?.group(1);
          if (value != null) {
            _macRmsDbfs = _parseNumber(value);
            _macMeterAge
              ..reset()
              ..start();
          }
        }
        if (_diagnostics) {
          debugPrint(
            '[mpv ${message.level} ${message.prefix}] ${message.text}',
          );
        }
      });
    }
    if (_diagnostics) {
      _bufferingSubscription = _player.stream.buffering.listen((buffering) {
        debugPrint(
          '[radio ${DateTime.now().toIso8601String()}] buffering=$buffering',
        );
      });
    }
    _errorSubscription = _player.stream.error.listen((error) {
      // FFmpeg logs a failed read before trying to reconnect. The buffer can
      // keep playing, so only report that read as fatal if the stream ends.
      if (_reconnectNetworkStream &&
          error.startsWith('tcp: ffurl_read returned ') &&
          !_player.state.completed) {
        _interruptedRead = error;
        return;
      }
      _interruptedRead = null;
      _errors.add(error);
    });
    _completionSubscription = _player.stream.completed.listen((completed) {
      if (_diagnostics) {
        debugPrint(
          '[radio ${DateTime.now().toIso8601String()}] completed=$completed',
        );
      }
      if (_interruptedRead case final error? when completed) {
        _interruptedRead = null;
        _errors.add(error);
      }
    });
  }

  @override
  Stream<bool> get playingChanges => _player.stream.playing;

  @override
  Stream<bool> get bufferingChanges => _player.stream.buffering;

  @override
  Stream<Duration> get positionChanges => _player.stream.position;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Future<void> open(Uri url) async {
    _clearMeasurements();
    _interruptedRead = null;
    _reconnectNetworkStream = false;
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
      if (_enableAudioMeter &&
          (!_isMac || _useMacMeterLogs) &&
          !_attemptedMeter) {
        _attemptedMeter = true;
        try {
          // astats emits measurements without deliberately altering samples.
          // It is an optional native filter, not an audio enhancement.
          await nativePlayer.command([
            'af',
            'add',
            _isMac
                ? '@nabhavani_meter:lavfi=[asetnsamples=n=4096:p=0,$_rmsFilter,ametadata=mode=print:key=$_rmsKey]'
                : '@nabhavani_meter:$_rmsFilter',
          ]);
          _audioMeterEnabled = true;
          debugPrint('[radio meter] RMS filter requested.');
        } catch (error) {
          debugPrint('[radio meter] Audio measurement unavailable: $error');
        }
      }
      if (_isMac && (url.scheme == 'https' || url.scheme == 'http')) {
        await nativePlayer.setProperty(
          'stream-lavf-o',
          'reconnect=1,reconnect_streamed=1,reconnect_delay_max=4',
        );
        // Some live servers send a backlog on each reconnect. Bound how far
        // ahead mpv reads so recovery cannot accumulate minutes of audio.
        await nativePlayer.setProperty('cache-secs', '30');
        _reconnectNetworkStream = true;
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
    _interruptedRead = null;
    _reconnectNetworkStream = false;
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
    await _completionSubscription.cancel();
    await _errorSubscription.cancel();
    await _errors.close();
    await _player.dispose();
  }
}
