import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'profile_store.dart';

/// Native JSON storage using the operating system's application support folder.
class NativeProfileStore implements ProfileStore {
  /// Accept an explicit directory for tests or alternative installations.
  NativeProfileStore(this.directory);

  /// Directory containing Nabhavani's persistent data.
  final Directory directory;

  /// Resolve the platform's standard application support directory.
  static Future<NativeProfileStore> open() async {
    final support = await getApplicationSupportDirectory();
    return NativeProfileStore(
      Directory('${support.path}${Platform.pathSeparator}nabhavani'),
    );
  }

  File _file(String name) =>
      File('${directory.path}${Platform.pathSeparator}$name');

  Future<String?> _read(String name) async {
    final file = _file(name);
    // A backup is left only if a prior replacement was interrupted.
    final backup = _file('$name.previous');
    if (await file.exists()) return file.readAsString();
    if (await backup.exists()) return backup.readAsString();
    return null;
  }

  Future<void> _write(String name, String source) async {
    await directory.create(recursive: true);
    final file = _file(name);
    final temporary = _file('$name.pending');
    final backup = _file('$name.previous');
    await temporary.writeAsString(source, flush: true);
    // Windows cannot always replace an existing file by renaming over it.
    // Keep the previous complete document until the replacement is in place.
    if (await file.exists()) {
      if (await backup.exists()) await backup.delete();
      await file.rename(backup.path);
    }
    try {
      await temporary.rename(file.path);
    } catch (_) {
      if (!await file.exists() && await backup.exists()) {
        await backup.rename(file.path);
      }
      rethrow;
    }
    if (await backup.exists()) await backup.delete();
  }

  @override
  Future<String?> readProfile() => _read('profile.json');

  @override
  Future<void> writeProfile(String source) => _write('profile.json', source);

  @override
  Future<String?> readCatalogue() => _read('discover.json');

  @override
  Future<void> writeCatalogue(String source) => _write('discover.json', source);
}
