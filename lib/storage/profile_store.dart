/// Storage boundary for the personal library and independent catalogue cache.
/// A browser implementation can use browser storage instead of native files.
abstract class ProfileStore {
  /// Read the personal profile, returning null on first use.
  Future<String?> readProfile();

  /// Save a serialized snapshot of the personal profile.
  Future<void> writeProfile(String source);

  /// Read the last locally saved Discover catalogue.
  Future<String?> readCatalogue();

  /// Save a validated Discover catalogue independently of personal data.
  Future<void> writeCatalogue(String source);
}
