Pod::Spec.new do |spec|
  # CocoaPods skips prepare_command for local pods, so prepare before globbing.
  unless system('sh', File.join(__dir__, 'prepare-frameworks.sh'))
    raise 'Could not prepare the pinned macOS libmpv frameworks.'
  end

  spec.name                = 'media_kit_libs_macos_video'
  spec.version             = '1.1.4.1'
  spec.summary             = 'macOS media_kit libraries for radio playback and RMS measurement.'
  spec.homepage            = 'https://github.com/media-kit/media-kit'
  spec.license             = { :type => 'MIT', :file => '../LICENSE' }
  spec.author              = 'media_kit contributors'
  spec.source              = { :path => '.' }
  spec.source_files        = 'Classes/**/*.swift'
  spec.vendored_frameworks = 'Artifacts/Frameworks/*.xcframework'
  spec.dependency 'FlutterMacOS'
  spec.platform            = :osx, '12.0'
  spec.swift_version       = '5.0'
end
