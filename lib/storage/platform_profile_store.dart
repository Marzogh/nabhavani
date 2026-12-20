import 'profile_store.dart';
import 'profile_store_stub.dart'
    if (dart.library.io) 'profile_store_native_factory.dart'
    as platform;

/// Open storage appropriate for the running platform.
Future<ProfileStore?> openProfileStore() => platform.openProfileStore();
