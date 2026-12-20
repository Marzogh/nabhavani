"""Verify, prepare, test and launch Nabhavani on Windows x64.

The accepted libmpv binary is pinned to the verified Stage 2d release.
Reuse it only after checking its SHA-256. No global DLL or Flutter package
cache is modified by the native library preparation step.
"""

import argparse
from datetime import datetime
import hashlib
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile
import urllib.request

from windows_setup import SetupError, prepare_windows

ROOT = Path(__file__).resolve().parent.parent
RELEASE = "20261204"
REPOSITORY = "shinchiro/mpv-winbuild-cmake"
# Exact release proven on the user's Stage 2d and 3a Windows installations.
ACCEPTED_ASSET = "mpv-dev-x86_64-20261204-git-97f1d50712.7z"
ACCEPTED_ARCHIVE_SHA = "eab23d8f7ccdc68e09c12372338a23fee8e279e6f74ddccc5b449cf2919ad201"
ACCEPTED_DLL_SHA = "c9df787df3da482524d5156819b5dbd348fc7daa9b93f2d35f5dad234b1eb1ea"


def request(url):
    """Identify the client to GitHub and use the normal HTTPS certificate checks."""
    return urllib.request.Request(url, headers={"User-Agent": "Nabhavani-development"})


def sha256(path):
    """Hash a file incrementally to avoid loading a large archive into memory."""
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def prepare_library():
    """Verify, download if necessary, extract, and record the DLL fingerprint."""
    cache = ROOT / "verification" / "native-libraries" / RELEASE
    cache.mkdir(parents=True, exist_ok=True)
    archive = cache / ACCEPTED_ASSET
    expected_hash = ACCEPTED_ARCHIVE_SHA
    asset = {"name": ACCEPTED_ASSET,
             "browser_download_url": f"https://github.com/{REPOSITORY}/releases/download/{RELEASE}/{ACCEPTED_ASSET}"}
    dll = cache / "libmpv-2.dll"
    if dll.is_file() and sha256(dll) == ACCEPTED_DLL_SHA:
        print(f"Cached alternate DLL SHA-256 verified: {ACCEPTED_DLL_SHA}", flush=True)
        return dll
    if not archive.is_file() or sha256(archive) != expected_hash:
        print(f"Downloading {asset['name']} ...", flush=True)
        temporary = archive.with_suffix(".partial")
        with urllib.request.urlopen(request(asset["browser_download_url"]), timeout=120) as response:
            with temporary.open("wb") as destination:
                shutil.copyfileobj(response, destination)
        if sha256(temporary) != expected_hash:
            temporary.unlink()
            raise RuntimeError("Downloaded archive failed SHA-256 verification.")
        temporary.replace(archive)
    print(f"Archive SHA-256 verified: {expected_hash}", flush=True)
    # Use a fresh temporary extraction directory so a stale DLL cannot be
    # mistaken for the contents of the newly verified archive.
    tar = shutil.which("tar.exe")
    seven_zip = shutil.which("7z.exe") or shutil.which("7za.exe")
    if not tar and not seven_zip:
        raise RuntimeError("Windows tar or 7-Zip is required to extract the verified archive.")
    with tempfile.TemporaryDirectory(dir=cache) as temporary:
        directory = Path(temporary)
        if seven_zip:
            command = [seven_zip, "x", "-y", f"-o{directory}", str(archive)]
        else:
            command = [tar, "-xf", str(archive), "-C", str(directory)]
        subprocess.run(command, check=True)
        matches = list(directory.rglob("libmpv-2.dll"))
        if len(matches) != 1:
            raise RuntimeError("Archive must contain exactly one libmpv-2.dll.")
        dll = cache / "libmpv-2.dll"
        if sha256(matches[0]) != ACCEPTED_DLL_SHA:
            raise RuntimeError("Extracted DLL differs from the accepted Windows library.")
        shutil.copy2(matches[0], dll)
    provenance = {"release": RELEASE, "asset": asset["name"], "archiveSha256": expected_hash,
                  "dllSha256": sha256(dll), "source": asset["browser_download_url"]}
    (cache / "provenance.json").write_text(json.dumps(provenance, indent=2) + "\n", encoding="utf-8")
    print(f"Alternate DLL SHA-256: {provenance['dllSha256']}", flush=True)
    return dll


def verify_library_selection():
    """Reject a source tree missing the supported DLL override; never edit it."""
    if "NABHAVANI_LIBMPV" not in (ROOT / "lib/main.dart").read_text(encoding="utf-8"):
        raise RuntimeError("The source is missing the native library override. Restore the accepted main.dart.")


def run_logged(command, log):
    """Run a Flutter command and retain console output for analysis."""
    print(subprocess.list2cmdline(command), flush=True)
    with log.open("w", encoding="utf-8") as output:
        with subprocess.Popen(command, cwd=ROOT, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                              errors="replace") as process:
            for line in process.stdout:
                print(line, end="", flush=True)
                output.write(line)
                output.flush()
            return process.wait()


def main():
    """Launch the same application with a selected library and cache profile."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bundled", action="store_true", help="Use the original DLL for comparison.")
    parser.add_argument("--radio-cache", action="store_true", help="Test longer live audio buffering.")
    parser.add_argument("--no-audio-meter", action="store_true", help="Disable the optional RMS measurement filter for troubleshooting.")
    parser.add_argument("--flutter-sdk", type=Path, help="Existing Flutter SDK root.")
    parser.add_argument("--yes", action="store_true", help="Approve missing prerequisite installations.")
    parser.add_argument("--persist-path", action="store_true", help="Save Flutter SDK PATH for the current user.")
    parser.add_argument("--install-root", type=Path, help="Location for a missing Flutter SDK.")
    parser.add_argument("--check-only", action="store_true", help="Check prerequisites only, without installing.")
    parser.add_argument("--docs", action="store_true", help="Generate Dart API documentation before launching.")
    args = parser.parse_args()
    if platform.system() != "Windows" or platform.machine().lower() not in ("amd64", "x86_64"):
        raise RuntimeError("This development experiment is for Windows x64 only.")
    verify_library_selection()
    mode = "bundled" if args.bundled else "full"
    if args.radio_cache:
        mode += "-cache"
    reports = ROOT / "verification" / f"mpv-{mode}-{datetime.now():%Y%m%d-%H%M%S-%f}"
    reports.mkdir(parents=True)
    setup_record = {}

    def setup_step(name, command):
        log = reports / f"{name}.log"
        return {"exitCode": run_logged(command, log), "log": log.name}

    def read_setup_log(result):
        return (reports / result["log"]).read_text(encoding="utf-8")

    try:
        flutter, dart = prepare_windows(args, setup_step, read_setup_log, setup_record)
    finally:
        (reports / "environment.json").write_text(json.dumps(setup_record, indent=2), encoding="utf-8")
    if args.check_only:
        print("Windows prerequisites verified.")
        return 0
    # Generate only the Windows shell if it is absent, using the same SDK.
    # The bootstrap copies platform files from a temporary project, leaving
    # the existing Dart source, station library and dependencies intact.
    bootstrap_command = [sys.executable, str(ROOT / "tools/bootstrap.py"),
                         "--flutter", flutter, "--platforms", "windows"]
    if run_logged(bootstrap_command, reports / "bootstrap.log"):
        raise RuntimeError(f"Windows platform preparation failed. See {reports}.")
    dll = None if args.bundled else prepare_library()
    commands = [[flutter, "pub", "get"], [dart, "format", "lib", "test"],
                [flutter, "analyze"], [flutter, "test"]]
    if args.docs:
        commands.append([dart, "doc", "."])
    for index, command in enumerate(commands, 1):
        result = run_logged(command, reports / f"check-{index}.log")
        if result:
            raise RuntimeError(f"Development check failed. See {reports}.")
    command = [flutter, "run", "-d", "windows", "--dart-define=NABHAVANI_MPV_LOG=true"]
    if dll:
        command.append(f"--dart-define=NABHAVANI_LIBMPV={dll}")
    if args.radio_cache:
        command.append("--dart-define=NABHAVANI_RADIO_CACHE=true")
    if args.no_audio_meter:
        command.append("--dart-define=NABHAVANI_AUDIO_METER=false")
    print(f"Playback log: {reports / 'playback.log'}", flush=True)
    print("Stage 3b: verify the personal library, Discover and saved preferences.", flush=True)
    print("Close the application when finished. Logs may include stream URLs.", flush=True)
    return run_logged(command, reports / "playback.log")


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (SetupError, OSError, RuntimeError, ValueError, KeyError, subprocess.SubprocessError) as error:
        raise SystemExit(f"Playback experiment stopped: {error}") from error
