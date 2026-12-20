import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/radio_station.dart';
import '../playback/playback_engine.dart';

/// Owns the single live receiver session shared by every application view.
///
/// Browsing changes the selected station only. Tuning changes the active
/// station and stream. A pause disconnects from live audio; playing again
/// reconnects at the live edge rather than replaying an old buffer.
class RadioController extends ChangeNotifier {
  /// Creates the receiver and subscribes to actual audio engine events.
  RadioController({required List<RadioStation> stations, required this._engine})
    : _stations = List.of(stations),
      _selected = stations.isEmpty ? null : stations.first,
      _selectedStream = stations.isEmpty ? null : stations.first.streams.first {
    _subscriptions.add(
      _engine.playingChanges.listen((value) {
        _enginePlaying = _requested && value;
        _notify();
      }),
    );
    _subscriptions.add(
      _engine.bufferingChanges.listen((value) {
        _buffering = _requested && value;
        _notify();
      }),
    );
    _subscriptions.add(
      _engine.positionChanges.listen((value) {
        if (_requested) {
          _position = value;
          _notify();
        }
      }),
    );
    final engine = _engine;
    if (engine is ReceiverInstrumentation) {
      _subscriptions.add(
        engine.measurements.listen((value) {
          if (_requested) {
            _measurements = value;
            _notify();
          }
        }),
      );
    }
    _subscriptions.add(
      _engine.errors.listen((value) {
        if (_requested) {
          _error = value;
          _notify();
        }
      }),
    );
  }

  /// The personal station library, independent of playback state.
  List<RadioStation> get stations => List.unmodifiable(_stations);
  List<RadioStation> _stations;
  final PlaybackEngine _engine;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  RadioStation? _selected;
  RadioStream? _selectedStream;
  RadioStation? _active;
  RadioStream? _activeStream;
  bool _requested = false;
  bool _enginePlaying = false;
  bool _buffering = false;
  bool _busy = false;
  bool _opening = false;
  bool _disposed = false;
  String? _error;
  double _volume = 100;
  double _volumeBeforeMute = 100;
  Duration _position = Duration.zero;
  ReceiverMeasurements _measurements = const ReceiverMeasurements();

  /// Current native instrument readings, cleared when changing stations.
  ReceiverMeasurements get measurements => _measurements;
  Future<void> _pendingCommand = Future<void>.value();
  Future<void> _outputCommands = Future<void>.value();
  bool _outputSilence = false;
  bool _outputMuted = false;
  int _outputRevision = 0;

  /// Coordinates the broadcast gain and the separate tuning-noise player.
  /// The saved user gain is never altered by this temporary output gate.
  /// Await the native silence command before allowing static to start, and
  /// await the static stop command before restoring broadcast gain.
  Future<void> synchronizeTuningAudio({
    required bool silence,
    required bool staticActive,
    required double gain,
    required FutureOr<void> Function(bool, double) effect,
  }) {
    if (_disposed) return Future<void>.value();
    _outputSilence = silence;
    final revision = ++_outputRevision;
    return _outputCommands = _outputCommands.then((_) async {
      if (_disposed || revision != _outputRevision) return;
      try {
        if (silence) {
          if (!_outputMuted) {
            await _engine.setVolume(0);
            _outputMuted = true;
          }
          if (_disposed || revision != _outputRevision) return;
          await effect(staticActive, gain);
        } else {
          await effect(false, gain);
          if (_disposed || revision != _outputRevision) return;
          if (_outputMuted) {
            await _engine.setVolume(_volume);
            _outputMuted = false;
          }
        }
      } catch (error) {
        debugPrint('[radio] Tuning audio handover failed: $error');
      }
    });
  }

  Timer? _dialTimer;
  int _dialGeneration = 0;
  RadioStation? _dialTarget;
  bool _dialMoving = false;

  /// Station under the rotary index, independent of library inspection.
  RadioStation? get dialStation => _dialTarget ?? _active ?? _selected;

  void _cancelDial() {
    _dialTimer?.cancel();
    _dialGeneration++;
    _dialTarget = null;
    _dialMoving = false;
  }

  /// Tracks the physical dial even before a station detent is crossed.
  /// The pending stream request waits until the rotary gesture finishes.
  void setDialMoving(bool moving) {
    if (_disposed || _dialMoving == moving) {
      return;
    }
    _dialMoving = moving;
    _notify();
  }

  /// Whether the tuning dial is settling on its next station.
  bool get isDialTuning => _dialMoving || _dialTarget != null;

  /// Whether the receiver is tuning, opening a stream or awaiting audio.
  /// Pausing and terminal errors must not leave the tuning noise running.
  bool get isAcquiring =>
      _error == null &&
      (isDialTuning ||
          (_opening && !isPlaying) ||
          (!_busy && _requested && !isPlaying));

  /// Move the tuning mechanism immediately, then open only the final memory
  /// after the dial settles. The ordinary library selection remains silent.
  void tuneFromDial(RadioStation station) {
    if (_disposed) {
      return;
    }
    _dialTarget = station;
    _error = null;
    selectStation(station);
    final generation = ++_dialGeneration;
    _dialTimer?.cancel();
    void openWhenReady() {
      if (_disposed || generation != _dialGeneration) {
        return;
      }
      if (!_stations.any((entry) => entry.id == station.id)) {
        _dialTarget = null;
        _notify();
        return;
      }
      if (_busy || _dialMoving) {
        _dialTimer = Timer(const Duration(milliseconds: 100), openWhenReady);
        return;
      }
      if (_active?.id == station.id && isPlaying) {
        _dialTarget = null;
        _notify();
        return;
      }
      unawaited(
        _startTune(station, station.streams.first, dialGeneration: generation),
      );
    }

    _dialTimer = Timer(const Duration(milliseconds: 220), openWhenReady);
    _notify();
  }

  /// Station being inspected, or null if the library is empty.
  RadioStation? get selectedStation => _selected;

  /// Stream chosen in the station inspector, or null without a selection.
  RadioStream? get selectedStream => _selectedStream;

  /// Most recently tuned station, retained when live playback is paused.
  RadioStation? get activeStation => _active;

  /// Stream associated with the active station, even while paused.
  RadioStream? get activeStream => _activeStream;

  /// Whether the native engine reports playing and is not buffering.
  /// This flag cannot independently establish that audio is audible.
  bool get isPlaying => _requested && _enginePlaying && !_buffering;

  /// Whether a live stream has been requested and has not been stopped.
  bool get hasRequest => _requested;

  /// Whether the native engine is waiting for audio data.
  bool get isBuffering => _requested && _buffering;

  /// Whether an open or stop operation is in progress.
  bool get isBusy => _busy;

  /// Last error reported for the active playback request or command.
  String? get error => _error;

  /// Requested audio output volume, expressed as a percentage.
  double get volume => _volume;

  /// Media position reported by the engine, not an internet signal metric.
  Duration get position => _position;

  /// A plain-language description of the real receiver state.
  String get status {
    if (_busy) return _requested ? 'Connecting' : 'Switching';
    if (_error != null) return 'Playback error';
    if (isBuffering) return 'Buffering';
    if (isPlaying) return 'Playing';
    if (_requested) return 'Waiting for audio';
    return _active == null ? 'Ready' : 'Paused';
  }

  /// Inspect a station without interrupting the currently tuned stream.
  void selectStation(RadioStation station) {
    if (identical(_selected, station)) return;
    _selected = station;
    _selectedStream = station.streams.first;
    _notify();
  }

  /// Choose an alternative URL for the selected station without tuning it.
  void selectStream(RadioStream stream) {
    if (_selected?.streams.contains(stream) != true) return;
    _selectedStream = stream;
    _notify();
  }

  /// Start the selected station using the stream chosen in its inspector.
  Future<void> tuneSelected() {
    final station = _selected;
    if (station == null) return Future<void>.value();
    return tune(station, _selectedStream);
  }

  /// Replace the personal library without stopping or retuning live audio.
  /// The active station remains a snapshot of the stream actually opened.
  void replaceStations(List<RadioStation> stations) {
    _stations = List.of(stations);
    if (_dialTarget != null &&
        !_stations.any((entry) => entry.id == _dialTarget!.id)) {
      _cancelDial();
    }
    RadioStation? replacement;
    for (final station in _stations) {
      if (station.id == _selected?.id) replacement = station;
    }
    replacement ??= _stations.isEmpty ? null : _stations.first;
    if (!identical(replacement, _selected)) {
      _selected = replacement;
      _selectedStream = replacement?.streams.first;
    }
    if (!_requested &&
        !_busy &&
        !_stations.any((station) => station.id == _active?.id)) {
      _active = null;
      _activeStream = null;
    }
    _notify();
  }

  /// The nonzero gain restored when mute is turned off.
  double get volumeBeforeMute => _volumeBeforeMute;

  /// Restore the saved gain and mute state once at application startup.
  Future<void> restoreVolume(double volume, double beforeMute) async {
    _volumeBeforeMute = beforeMute.clamp(0.0, 100.0).toDouble();
    if (volume != _volume) await setVolume(volume);
  }

  /// Tune a specific station and optional alternative stream.
  ///
  /// The old stream is stopped before its identity changes. Operations are
  /// serialized to prevent overlapping playback requests.
  Future<void> tune(RadioStation station, [RadioStream? stream]) {
    _cancelDial();
    return _startTune(station, stream ?? station.streams.first);
  }

  Future<void> _startTune(
    RadioStation station,
    RadioStream targetStream, {
    int? dialGeneration,
  }) {
    if (_busy || _disposed || !station.streams.contains(targetStream)) {
      return Future<void>.value();
    }
    _busy = true;
    _opening = true;
    _error = null;
    _notify();
    return _pendingCommand = _tune(station, targetStream, dialGeneration);
  }

  Future<void> _tune(
    RadioStation station,
    RadioStream stream,
    int? dialGeneration,
  ) async {
    try {
      await _engine.stop();
      if (_disposed) return;
      _requested = false;
      _enginePlaying = false;
      _buffering = false;
      _position = Duration.zero;
      _measurements = const ReceiverMeasurements();
      _notify();
      if (dialGeneration != null && dialGeneration != _dialGeneration) {
        // A newer detent arrived while stopping the old stream. Do not open the obsolete
        // station; its queued successor can start once this operation ends.
        _requested = false;
        _enginePlaying = false;
        _buffering = false;
        return;
      }
      if (!_disposed) {
        _active = station;
        _activeStream = stream;
        _requested = true;
        if (dialGeneration != null && dialGeneration == _dialGeneration) {
          _dialTarget = null;
        }
        _notify();
        // The UI may have requested an asynchronous output gate while the
        // old stream was stopping. Do not open the next stream ahead of it.
        await _outputCommands;
        if (_disposed ||
            (dialGeneration != null && dialGeneration != _dialGeneration)) {
          _requested = false;
          _enginePlaying = false;
          return;
        }
        await _engine.open(stream.url);
      }
    } catch (error) {
      _error = error.toString();
    } finally {
      if (dialGeneration != null && dialGeneration == _dialGeneration) {
        _dialTarget = null;
      }
      _opening = false;
      _busy = false;
      _notify();
    }
  }

  /// Disconnect live audio; retain the station unless removed from the library.
  Future<void> pause() {
    _cancelDial();
    if (_busy || _disposed) return Future<void>.value();
    _busy = true;
    _notify();
    return _pendingCommand = _pause();
  }

  Future<void> _pause() async {
    try {
      await _engine.stop();
      _requested = false;
      _enginePlaying = false;
      _buffering = false;
      _position = Duration.zero;
      _measurements = const ReceiverMeasurements();
      _error = null;
      if (!_stations.any((station) => station.id == _active?.id)) {
        _active = null;
        _activeStream = null;
      }
    } catch (error) {
      _error = error.toString();
    } finally {
      _busy = false;
      _notify();
    }
  }

  /// Control the active station, not the station being browsed.
  /// If no station has ever been tuned, start the current selection.
  Future<void> togglePlayback() {
    _cancelDial();
    if (isPlaying) return pause();
    if (_active == null) return tuneSelected();
    for (final station in _stations) {
      if (station.id == _active!.id) {
        // Prefer the previous URL if it remains part of the saved station.
        for (final stream in station.streams) {
          if (stream.url == _activeStream?.url) return tune(station, stream);
        }
        return tune(station);
      }
    }
    return tuneSelected();
  }

  /// Mute or restore the previous nonzero volume.
  Future<void> toggleMute() {
    if (_volume == 0) return setVolume(_volumeBeforeMute);
    _volumeBeforeMute = _volume;
    return setVolume(0);
  }

  /// Adjust the real engine output, clamped to the 0–100 range.
  Future<void> setVolume(double value) async {
    if (_disposed) return;
    _volume = value.clamp(0.0, 100.0).toDouble();
    if (_volume > 0) _volumeBeforeMute = _volume;
    _notify();
    await (_outputCommands = _outputCommands.then((_) async {
      if (_disposed || _outputSilence || _outputMuted) return;
      try {
        await _engine.setVolume(_volume);
      } catch (error) {
        _error = error.toString();
        _notify();
      }
    }));
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _dialTimer?.cancel();
    unawaited(_releaseEngine());
    super.dispose();
  }

  Future<void> _releaseEngine() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _pendingCommand;
    await _outputCommands;
    await _engine.dispose();
  }
}
