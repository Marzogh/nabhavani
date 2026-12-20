import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/radio_station.dart';
import '../playback/playback_engine.dart';

/// A temporary diagnostic interface for testing real streams on each platform.
///
/// This screen deliberately exposes stream URLs and engine events. The finished
/// radio will have a separate, more compact listener-facing interface.
class PlaybackProbeScreen extends StatefulWidget {
  /// Available station presets, loaded from a local JSON file.
  final List<RadioStation> stations;

  /// The audio engine owned by this screen for the life of the application.
  final PlaybackEngine engine;

  /// Creates the diagnostic screen with an injectable playback implementation.
  const PlaybackProbeScreen({
    super.key,
    required this.stations,
    required this.engine,
  });

  @override
  State<PlaybackProbeScreen> createState() => _PlaybackProbeScreenState();
}

class _PlaybackProbeScreenState extends State<PlaybackProbeScreen> {
  final _urlController = TextEditingController();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  late RadioStation _selectedStation;
  bool _busy = false;
  bool _playing = false;
  bool _buffering = false;
  bool _requested = false;
  Duration _position = Duration.zero;
  double _volume = 100;
  String? _error;
  String? _activeUrl;

  PlaybackEngine get _engine => widget.engine;

  @override
  void initState() {
    super.initState();
    _selectedStation = widget.stations.first;
    _urlController.text = _selectedStation.streams.first.url.toString();
    // Native playback events may arrive after the open command completes.
    // Subscribe once so the interface reflects the engine rather than guesses.
    _subscriptions.add(
      _engine.playingChanges.listen((playing) {
        if (mounted) setState(() => _playing = playing);
      }),
    );
    _subscriptions.add(
      _engine.bufferingChanges.listen((buffering) {
        if (mounted) setState(() => _buffering = buffering);
      }),
    );
    _subscriptions.add(
      _engine.positionChanges.listen((position) {
        if (mounted) setState(() => _position = position);
      }),
    );
    _subscriptions.add(
      _engine.errors.listen((error) {
        if (mounted && _requested) setState(() => _error = error);
      }),
    );
  }

  Future<void> _openStream() async {
    if (_busy) return;
    final RadioStream stream;
    try {
      stream = RadioStream(
        label: 'Selected URL',
        url: Uri.parse(_urlController.text.trim()),
      );
    } catch (error) {
      setState(() => _error = error.toString());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _requested = false;
      _position = Duration.zero;
      _activeUrl = null;
    });
    try {
      // Serialize open and stop commands so two streams cannot be requested
      // concurrently. A stop before open also clears the previous live stream.
      await _engine.stop();
      if (!mounted) return;
      setState(() {
        _requested = true;
        _activeUrl = stream.url.toString();
      });
      await _engine.open(stream.url);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopStream() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _requested = false;
    });
    try {
      await _engine.stop();
      if (mounted) {
        setState(() {
          _activeUrl = null;
          _position = Duration.zero;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeVolume(double volume) async {
    if (_busy) return;
    setState(() => _volume = volume);
    try {
      await _engine.setVolume(volume);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  String get _status {
    if (_error != null) return 'Engine reported an error';
    if (_busy) return 'Command in progress';
    if (!_requested) return 'Stopped';
    if (_buffering) return 'Buffering';
    if (_playing) return 'Engine reports playing';
    return 'Waiting for playback';
  }

  @override
  void dispose() {
    _urlController.dispose();
    // Stop receiving events before releasing the native player.
    unawaited(_releaseEngine());
    super.dispose();
  }

  Future<void> _releaseEngine() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _engine.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nabhavani / Playback test')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Text('Station candidates', style: TextStyle(fontSize: 24)),
              const SizedBox(height: 8),
              const Text(
                'Select a station and stream, then press Play. These URLs have not yet been independently verified.',
              ),
              const SizedBox(height: 16),
              for (final station in widget.stations)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(station.name),
                  subtitle: Text(station.description),
                  selected: station.id == _selectedStation.id,
                  trailing: station.id == _selectedStation.id
                      ? const Icon(Icons.check)
                      : null,
                  onTap: _busy
                      ? null
                      : () {
                          setState(() {
                            _selectedStation = station;
                            _urlController.text = station.streams.first.url
                                .toString();
                          });
                        },
                ),
              const Divider(height: 32),
              Text(
                _selectedStation.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final stream in _selectedStation.streams)
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => setState(
                              () => _urlController.text = stream.url.toString(),
                            ),
                      child: Text(stream.label),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _urlController,
                enabled: !_busy,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Stream URL (editable for testing)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _busy ? null : _openStream,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Play'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _stopStream,
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop'),
                  ),
                ],
              ),
              Row(
                children: [
                  const Icon(Icons.volume_up),
                  Expanded(
                    child: Slider(
                      value: _volume,
                      min: 0,
                      max: 100,
                      onChanged: _busy ? null : _changeVolume,
                    ),
                  ),
                  Text('${_volume.round()}%'),
                ],
              ),
              const Divider(height: 32),
              Text(_status, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              SelectableText('Requested URL: ${_activeUrl ?? "None"}'),
              Text('Engine position: ${_position.inSeconds} s'),
              Text('Playing flag: $_playing | Buffering flag: $_buffering'),
              if (_error != null)
                SelectableText(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 12),
              const Text(
                'Confirm that audio is actually audible and matches the station. A playing flag or advancing position alone does not establish successful playback.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
