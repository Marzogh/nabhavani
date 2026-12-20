import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../models/radio_station.dart';

/// Edit a personal station without changing the current listening session.
class StationEditor extends StatefulWidget {
  /// Supply a station to edit, or omit it to create a new one.
  const StationEditor({super.key, this.station});

  /// Original station, whose identifier is retained when editing.
  final RadioStation? station;

  @override
  State<StationEditor> createState() => _StationEditorState();
}

class _StreamFields {
  _StreamFields(String label, String url)
    : label = TextEditingController(text: label),
      url = TextEditingController(text: url);
  final TextEditingController label;
  final TextEditingController url;

  void dispose() {
    label.dispose();
    url.dispose();
  }
}

class _StationEditorState extends State<StationEditor> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _country;
  late final TextEditingController _language;
  late final TextEditingController _frequency;
  late final List<_StreamFields> _streams;
  String? _error;

  @override
  void initState() {
    super.initState();
    final station = widget.station;
    _name = TextEditingController(text: station?.name);
    _description = TextEditingController(text: station?.description);
    _country = TextEditingController(text: station?.country);
    _language = TextEditingController(text: station?.language);
    _frequency = TextEditingController(text: station?.frequency);
    _streams =
        station?.streams
            .map((stream) => _StreamFields(stream.label, stream.url.toString()))
            .toList() ??
        [_StreamFields('Primary', '')];
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _description,
      _country,
      _language,
      _frequency,
    ]) {
      controller.dispose();
    }
    for (final stream in _streams) {
      stream.dispose();
    }
    super.dispose();
  }

  String _newIdentifier() {
    // A permanent random identifier, independent of the station's name.
    final random = Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'personal-$suffix';
  }

  void _save() {
    try {
      final result = RadioStation(
        id: widget.station?.id ?? _newIdentifier(),
        name: _name.text.trim(),
        description: _description.text.trim(),
        country: _country.text.trim(),
        language: _language.text.trim(),
        frequency: _frequency.text.trim(),
        streams: _streams
            .map(
              (stream) => RadioStream(
                label: stream.label.text.trim(),
                url: Uri.parse(stream.url.text.trim()),
              ),
            )
            .toList(),
      );
      Navigator.pop(context, result);
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool url = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      keyboardType: url ? TextInputType.url : TextInputType.text,
      autocorrect: !url,
      decoration: InputDecoration(labelText: label),
    ),
  );

  void _moveStream(int index, int direction) {
    final target = index + direction;
    if (target < 0 || target >= _streams.length) return;
    setState(() {
      final stream = _streams.removeAt(index);
      _streams.insert(target, stream);
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.station == null ? 'Add station' : 'Edit station'),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _field(_name, 'Station name'),
            _field(_description, 'Description'),
            _field(_country, 'Country'),
            _field(_language, 'Language'),
            _field(_frequency, 'Broadcast frequency'),
            const SizedBox(height: 12),
            const Text('Listening options'),
            for (var index = 0; index < _streams.length; index++) ...[
              const Divider(),
              Text(
                index == 0 ? 'Preferred stream' : 'Alternative stream $index',
              ),
              _field(_streams[index].label, 'Stream label'),
              _field(_streams[index].url, 'Stream URL', url: true),
              Wrap(
                children: [
                  IconButton(
                    tooltip: 'Move stream earlier',
                    onPressed: index > 0 ? () => _moveStream(index, -1) : null,
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Move stream later',
                    onPressed: index < _streams.length - 1
                        ? () => _moveStream(index, 1)
                        : null,
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: 'Remove stream',
                    onPressed: _streams.length > 1
                        ? () {
                            final removed = _streams[index];
                            setState(() => _streams.removeAt(index));
                            WidgetsBinding.instance.addPostFrameCallback(
                              (_) => removed.dispose(),
                            );
                          }
                        : null,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                  () => _streams.add(_StreamFields('Alternative', '')),
                ),
                icon: const Icon(Icons.add),
                label: const Text('Add listening option'),
              ),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}
