# Playback

`PlaybackEngine` defines the operations needed by the application. `MediaKitEngine` implements those operations using media_kit. The screen receives the interface through its constructor, so a replacement player or a test double can be supplied without importing media_kit into the interface.

The diagnostic screen serializes open and stop commands. A native open call that never returns can temporarily leave controls unavailable; cancellation and watchdog behaviour need to be designed and tested before release. Engine state and position are diagnostics, not proof that audible audio is reaching speakers. The initial build intentionally leaves reconnection, automatic failover and playlist parsing to later tested development. PLS support in the selected engine is unconfirmed. If PLS fails, inspect the playlist's ordinary public entries and test those addresses before implementing a resolver.
