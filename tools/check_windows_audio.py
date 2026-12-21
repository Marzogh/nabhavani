"""Check that the packaged Windows libmpv decodes AAC and MP3 audio."""

import ctypes
from pathlib import Path
import sys
import time


def verify_audio(dll, tone_path, codec):
    mpv = ctypes.CDLL(str(dll.resolve()))
    pointer = ctypes.c_void_p
    text = ctypes.c_char_p
    mpv.mpv_create.restype = pointer
    mpv.mpv_set_option_string.argtypes = (pointer, text, text)
    mpv.mpv_initialize.argtypes = (pointer,)
    mpv.mpv_command.argtypes = (pointer, ctypes.POINTER(text))
    mpv.mpv_get_property_string.argtypes = (pointer, text)
    mpv.mpv_get_property_string.restype = pointer
    mpv.mpv_error_string.argtypes = (ctypes.c_int,)
    mpv.mpv_error_string.restype = text
    mpv.mpv_free.argtypes = (pointer,)
    mpv.mpv_free.restype = None
    mpv.mpv_terminate_destroy.argtypes = (pointer,)
    mpv.mpv_terminate_destroy.restype = None

    player = mpv.mpv_create()
    if not player:
        raise RuntimeError('Unable to create a libmpv player')

    def checked(status, operation):
        if status < 0:
            raise RuntimeError(f'{operation}: {mpv.mpv_error_string(status).decode()}')

    def command(*arguments):
        args = (text * (len(arguments) + 1))(*(argument.encode('utf-8') for argument in arguments))
        checked(mpv.mpv_command(player, args), arguments[0])

    def read_property(name):
        address = mpv.mpv_get_property_string(player, name.encode())
        if not address:
            return None
        try:
            return ctypes.string_at(address).decode()
        finally:
            mpv.mpv_free(address)

    try:
        # Use the normal audio decoder and a timed sink that needs no speakers.
        for name, value in ((b'config', b'no'), (b'vid', b'no'), (b'ao', b'null')):
            checked(mpv.mpv_set_option_string(player, name, value), name.decode())
        checked(mpv.mpv_initialize(player), 'Initialize libmpv')
        print(f'Checking {read_property("mpv-version")} with FFmpeg {read_property("ffmpeg-version")}', flush=True)

        command('loadfile', str(tone_path))
        deadline = time.monotonic() + 12
        position = decoder = rate = None
        while time.monotonic() < deadline:
            position = read_property('time-pos')
            decoder = read_property('audio-codec-name')
            rate = read_property('audio-params/samplerate')
            if position is not None and decoder and rate == '44100':
                if float(position) >= 1 and decoder.startswith(codec):
                    print(f'{codec.upper()} playback reached {float(position):.2f}s at {rate} Hz.', flush=True)
                    return
            time.sleep(0.1)
        raise RuntimeError(
            f'Expected {codec} playback at 44100 Hz. Last position={position}, '
            f'decoder={decoder}, sample rate={rate}'
        )
    finally:
        mpv.mpv_terminate_destroy(player)


if __name__ == '__main__':
    fixtures = Path(__file__).resolve().parents[1] / 'test/fixtures/windows_audio'
    for codec in ('aac', 'mp3'):
        verify_audio(Path(sys.argv[1]), fixtures / f'tone.{codec}', codec)
