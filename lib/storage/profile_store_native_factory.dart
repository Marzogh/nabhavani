import 'native_profile_store.dart';
import 'profile_store.dart';

/// Open the native application support directory.
Future<ProfileStore?> openProfileStore() => NativeProfileStore.open();
