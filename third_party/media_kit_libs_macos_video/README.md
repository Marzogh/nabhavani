# media_kit macOS libraries for Nabhavani

This adapter is based on [media_kit_libs_macos_video 1.1.4](https://pub.dev/packages/media_kit_libs_macos_video/versions/1.1.4). It retains the upstream MIT license and loads media_kit's usual `Mpv.framework` on macOS. CocoaPods runs the checked-in preparation script, which downloads and verifies the [upstream v0.6.0 Mac video encoding build](https://github.com/media-kit/libmpv-darwin-build/releases/tag/v0.6.0). This variant includes HLS and MPEG-TS playback and the FFmpeg filters used to measure decoded audio levels. The frameworks are downloaded build inputs.

The adapter's MIT license covers its source. The downloaded native components have their own licenses. See the [upstream license information](https://github.com/media-kit/libmpv-darwin-build/blob/v0.6.0/LICENSE.txt) when preparing a distribution.
