/// Common audio operations needed by the radio interface.
///
/// A future implementation can use a different native or browser player
/// without changing the station model or the screen's playback commands.
abstract interface class PlaybackEngine {
  /// Reports the engine's playing flag; this alone cannot prove audible sound.
  Stream<bool> get playingChanges;

  /// Reports whether the engine is waiting for more audio data.
  Stream<bool> get bufferingChanges;

  /// Reports the media playback position for diagnostic purposes.
  Stream<Duration> get positionChanges;

  /// Reports errors emitted asynchronously by the media engine.
  Stream<String> get errors;

  /// Opens the supplied URL and requests live playback.
  Future<void> open(Uri url);

  /// Stops playback and unloads the stream.
  Future<void> stop();

  /// Sets output volume on a scale from 0 to 100.
  Future<void> setVolume(double volume);

  /// Releases the audio engine when the application no longer needs it.
  Future<void> dispose();
}

/// A snapshot of the native receiver's available instrumentation readings.
/// A null value means the engine could not obtain that measurement.
class ReceiverMeasurements {
  /// Creates a measured cache and audio-level snapshot.
  const ReceiverMeasurements({this.cacheSeconds, this.rmsDbfs});

  /// Estimated seconds of media held ahead of the current decoding position.
  final double? cacheSeconds;

  /// Measured audio RMS level in decibels relative to digital full scale.
  final double? rmsDbfs;
}

/// Optional instrumentation support; simple playback engines need not implement it.
abstract interface class ReceiverInstrumentation implements PlaybackEngine {
  /// Delivers measurements from the actual playback engine.
  Stream<ReceiverMeasurements> get measurements;
}
