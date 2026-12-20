"""Generate missing Flutter platform projects without overwriting app source."""
import argparse
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parent.parent
PLATFORMS = ("windows", "macos", "linux", "android")


def main():
    """Use the installed Flutter SDK to generate native platform shells."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--flutter", help="Path to an existing Flutter executable.")
    parser.add_argument("--platforms", nargs="+", choices=PLATFORMS,
                        default=PLATFORMS, help="Platform projects to check and generate.")
    args = parser.parse_args()
    flutter = args.flutter or shutil.which("flutter.bat") or shutil.which("flutter")
    if not flutter:
        raise SystemExit("Flutter is not on PATH. Install the stable Flutter SDK first.")
    # Never overwrite an existing native project, including a partial one.
    if "windows" in args.platforms and (ROOT / "windows").exists():
        if not all((ROOT / name).is_file() for name in (
            "windows/CMakeLists.txt", "windows/runner/CMakeLists.txt",
            "windows/flutter/CMakeLists.txt", "windows/runner/main.cpp",
        )):
            raise SystemExit("The existing windows/ project is incomplete. Back it up and move it outside the project before rerunning setup.")
    missing = [platform for platform in args.platforms if not (ROOT / platform).exists()]
    if not missing:
        print("All platform folders already exist; no files changed.")
        return
    with tempfile.TemporaryDirectory() as temporary_directory:
        shell = Path(temporary_directory) / "nabhavani"
        subprocess.run([flutter, "create", "--no-pub", "--project-name", "nabhavani",
                        "--org", "org.example", "--platforms", ",".join(missing), str(shell)], check=True)
        # Adjust permissions in the temporary files before copying them.
        if "android" in missing:
            manifest = shell / "android/app/src/main/AndroidManifest.xml"
            source = manifest.read_text(encoding="utf-8")
            if "android.permission.INTERNET" not in source:
                source = source.replace("<application", '<uses-permission android:name="android.permission.INTERNET" />\n    <application', 1)
                manifest.write_text(source, encoding="utf-8")
        if "macos" in missing:
            for filename in ("DebugProfile.entitlements", "Release.entitlements"):
                entitlements = shell / "macos/Runner" / filename
                source = entitlements.read_text(encoding="utf-8")
                if "com.apple.security.network.client" not in source:
                    source = source.replace("</dict>", "\t<key>com.apple.security.network.client</key>\n\t<true/>\n</dict>", 1)
                    entitlements.write_text(source, encoding="utf-8")
        for platform in missing:
            shutil.copytree(shell / platform, ROOT / platform)
            print(f"Generated {platform}/")
        if not (ROOT / ".metadata").exists() and (shell / ".metadata").exists():
            shutil.copy2(shell / ".metadata", ROOT / ".metadata")
    if "windows" in args.platforms and not all((ROOT / name).is_file() for name in (
        "windows/CMakeLists.txt", "windows/runner/CMakeLists.txt",
        "windows/flutter/CMakeLists.txt", "windows/runner/main.cpp",
    )):
        raise SystemExit("Windows platform generation did not produce the required files.")
    print("Run flutter pub get, flutter analyze, flutter test, then flutter run -d windows (or your target).")


if __name__ == "__main__":
    main()
