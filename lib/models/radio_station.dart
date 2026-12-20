/// An internet radio stream that can be selected independently for testing.
class RadioStream {
  /// A readable description of the stream or playlist format.
  final String label;

  /// The original broadcaster or streaming provider URL.
  final Uri url;

  /// Creates a stream from a validated HTTP or HTTPS address.
  RadioStream({required this.label, required this.url}) {
    if (label.trim().isEmpty) {
      throw const FormatException('A stream must have a label.');
    }
    if ((url.scheme != 'https' && url.scheme != 'http') ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const FormatException('Enter a valid HTTP or HTTPS stream URL.');
    }
  }

  /// Serializes this stream without changing its address.
  Map<String, dynamic> toJson() => {'label': label, 'url': url.toString()};

  /// Reads a stream definition from the version 1 station library.
  factory RadioStream.fromJson(Map<String, dynamic> json) {
    return RadioStream(
      label: json['label'] as String,
      url: Uri.parse(json['url'] as String),
    );
  }
}

/// Station identity and stream choices, independent of the audio engine.
class RadioStation {
  /// A stable identifier used even if the station name changes.
  final String id;

  /// The station's display name.
  final String name;

  /// Human-readable frequency, region or language information.
  final String description;

  /// Country for library grouping, if known.
  final String country;

  /// Main broadcast language, if known.
  final String language;

  /// Broadcast frequency as supplied by the station catalogue.
  /// Internet-only services and unknown frequencies leave this empty.
  final String frequency;

  /// Stream candidates in preferred testing order.
  final List<RadioStream> streams;

  /// Creates a station with at least one stream candidate.
  RadioStation({
    required this.id,
    required this.name,
    required this.description,
    this.country = '',
    this.language = '',
    this.frequency = '',
    required List<RadioStream> streams,
  }) : streams = List.unmodifiable(streams) {
    if (id.trim().isEmpty || name.trim().isEmpty || streams.isEmpty) {
      throw const FormatException('Station ID, name and stream are required.');
    }
  }

  /// Serializes the stable station identity and all listening options.
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'description': description,
    'country': country,
    'language': language,
    'frequency': frequency,
    'streams': streams.map((stream) => stream.toJson()).toList(),
  };

  /// Reads a station from the version 1 station library.
  factory RadioStation.fromJson(Map<String, dynamic> json) {
    final streamDefinitions = json['streams'] as List<dynamic>;
    return RadioStation(
      id: json['id'] as String,
      name: json['name'] as String,
      description: json['description'] as String,
      country: json['country'] as String? ?? '',
      language: json['language'] as String? ?? '',
      frequency: json['frequency'] as String? ?? '',
      streams: streamDefinitions.map((definition) {
        return RadioStream.fromJson(definition as Map<String, dynamic>);
      }).toList(),
    );
  }
}
