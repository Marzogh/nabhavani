"""Check the packaged Windows libmpv with a local tone and the receiver's meter."""

from array import array
import ctypes
import math
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import time
import wave


def write_tone(path):
    sample_rate = 16_000
    # A 1 kHz sine wave at one-quarter full scale measures about -15 dBFS.
    period = array('h', (round(8192 * math.sin(index * math.pi / 8)) for index in range(16)))
    with wave.open(str(path), 'wb') as tone:
        tone.setnchannels(1)
        tone.setsampwidth(2)
        tone.setframerate(sample_rate)
        tone.writeframes((period * (sample_rate // len(period) * 8)).tobytes())


def verify_audio(dll, tone_path):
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

        meter_key = 'lavfi.astats.Overall.RMS_level'
        command('af', 'add',
                '@nabhavani_meter:astats=metadata=1:reset=1:measure_perchannel=none:measure_overall=RMS_level')
        command('loadfile', str(tone_path))
        deadline = time.monotonic() + 12
        position = rms = None
        while time.monotonic() < deadline:
            position = read_property('time-pos')
            rms = read_property(f'af-metadata/nabhavani_meter/by-key/{meter_key}')
            if position is not None and rms is not None:
                if float(position) >= 1 and -17 < float(rms) < -13:
                    print(f'Audio reached {float(position):.2f}s with RMS {float(rms):.2f} dBFS.', flush=True)
                    return
            time.sleep(0.1)
        raise RuntimeError(f'Expected progressing audio near -15 dBFS. Last position={position}, RMS={rms}')
    finally:
        mpv.mpv_terminate_destroy(player)


if __name__ == '__main__':
    with TemporaryDirectory() as directory:
        tone_path = Path(directory) / 'tone.wav'
        write_tone(tone_path)
        verify_audio(Path(sys.argv[1]), tone_path)
