# Windows playback fixtures

These four-second, 1 kHz tones let the Windows build check both radio codecs
without contacting a station or using speakers. The tones were generated with
FFmpeg's `sine=frequency=1000:sample_rate=44100:duration=4` source. The AAC tone
uses the AAC encoder in ADTS format. The MP3 tone uses libmp3lame. Both target
40 kbps.
