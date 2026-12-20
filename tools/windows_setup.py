"""Discover, provision and verify the Windows development toolchain.

Flutter includes Dart. Keep both commands tied to one SDK and do not
install a separate Dart SDK. Installation is confined to the current user
where possible. Visual Studio and Git may require administrator approval.
"""

import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import re
import shutil
import subprocess
import tempfile
import urllib.request
import zipfile


FLUTTER_RELEASES = (
    "https://storage.googleapis.com/flutter_infra_release/releases/"
    "releases_windows.json"
)
FLUTTER_WORKLOAD = "Microsoft.VisualStudio.Workload.NativeDesktop"


class SetupError(RuntimeError):
    """An environment problem that must be resolved before building."""


def prepend_path(directory):
    """Make an installed tool available to this process and its children."""
    directory = str(directory)
    entries = os.environ.get("PATH", "").split(os.pathsep)
    entries = [entry for entry in entries if os.path.normcase(entry) != os.path.normcase(directory)]
    os.environ["PATH"] = os.pathsep.join([directory] + entries)


def registry_path_entries():
    """Read fresh user and machine PATH values after an installer runs."""
    import winreg

    entries = []
    locations = (
        (winreg.HKEY_CURRENT_USER, "Environment"),
        (winreg.HKEY_LOCAL_MACHINE, r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment"),
    )
    for hive, key in locations:
        try:
            with winreg.OpenKey(hive, key) as registry_key:
                value, _ = winreg.QueryValueEx(registry_key, "Path")
            entries.extend(os.path.expandvars(value).split(os.pathsep))
        except FileNotFoundError:
            continue
    return entries


def refresh_path():
    """Retain this process's PATH and append newly installed tool paths."""
    entries = os.environ.get("PATH", "").split(os.pathsep)
    known = {os.path.normcase(entry) for entry in entries}
    for entry in registry_path_entries():
        if entry and os.path.normcase(entry) not in known:
            entries.append(entry)
            known.add(os.path.normcase(entry))
    os.environ["PATH"] = os.pathsep.join(entries)


def save_user_path(directory):
    """Add the Flutter bin directory to the user's PATH without replacing it.

    Do not use setx, which can truncate long PATH values. A new sign-in or
    terminal launched from a refreshed Explorer session may be necessary.
    """
    import ctypes
    import winreg

    directory = str(directory)
    with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, "Environment", 0, winreg.KEY_READ | winreg.KEY_WRITE) as key:
        try:
            value, value_type = winreg.QueryValueEx(key, "Path")
        except FileNotFoundError:
            value, value_type = "", winreg.REG_EXPAND_SZ
        entries = value.split(";") if value else []
        target = os.path.normcase(os.path.normpath(directory))
        entries = [entry for entry in entries if os.path.normcase(os.path.normpath(os.path.expandvars(entry.strip('"')))) != target]
        winreg.SetValueEx(key, "Path", 0, value_type, ";".join([directory] + entries))
    # Notify Explorer and other applications of the changed environment.
    result = ctypes.c_size_t()
    send_message = ctypes.windll.user32.SendMessageTimeoutW
    send_message.argtypes = [ctypes.c_void_p, ctypes.c_uint, ctypes.c_size_t, ctypes.c_wchar_p, ctypes.c_uint, ctypes.c_uint, ctypes.POINTER(ctypes.c_size_t)]
    send_message.restype = ctypes.c_ssize_t
    send_message(0xFFFF, 0x001A, 0, "Environment", 2, 5000, ctypes.byref(result))


def valid_sdk(root):
    """Check that both Windows command launchers belong to this SDK."""
    return (root / "bin/flutter.bat").is_file() and (root / "bin/dart.bat").is_file()


def find_flutter(explicit_root, install_root):
    """Find an existing Flutter installation without scanning whole disks."""
    if explicit_root is not None:
        if not valid_sdk(explicit_root):
            raise SetupError(f"Invalid --flutter-sdk directory: {explicit_root}")
        return explicit_root
    executable = shutil.which("flutter.bat") or shutil.which("flutter")
    home = Path.home()
    candidates = []
    if executable:
        candidates.append(Path(executable).resolve().parent.parent)
    if os.environ.get("FLUTTER_ROOT"):
        candidates.append(Path(os.environ["FLUTTER_ROOT"]))
    candidates.extend([install_root, home / "develop/flutter", home / "development/flutter",
                       home / "sdk/flutter", home / "flutter", Path(os.environ.get("SystemDrive", "C:") + "/src/flutter"),
                       Path(os.environ.get("SystemDrive", "C:") + "/flutter")])
    return next((root for root in candidates if valid_sdk(root)), None)


def choose_release(manifest, architecture):
    """Select the current stable archive for the actual Windows CPU."""
    stable_hash = manifest["current_release"]["stable"]
    for release in manifest["releases"]:
        release_arch = release.get("dart_sdk_arch", "x64").lower()
        if (release["hash"] == stable_hash and release["channel"] == "stable"
                and release_arch == architecture):
            return release
    raise SetupError(f"No current stable Flutter archive found for {architecture}.")


def download_archive(url, destination, expected_hash):
    """Download an official archive and verify SHA-256 before extraction."""
    if not re.fullmatch(r"[a-fA-F0-9]{64}", expected_hash):
        raise SetupError("The release manifest has no valid SHA-256 checksum.")
    digest = hashlib.sha256()
    downloaded = 0
    next_progress = 64 * 1024 * 1024
    with urllib.request.urlopen(url, timeout=60) as response, destination.open("wb") as output:
        while True:
            chunk = response.read(1024 * 1024)
            if not chunk:
                break
            output.write(chunk)
            digest.update(chunk)
            downloaded += len(chunk)
            if downloaded >= next_progress:
                print(f"Downloaded {downloaded // (1024 * 1024)} MiB", flush=True)
                next_progress += 64 * 1024 * 1024
    if digest.hexdigest().lower() != expected_hash.lower():
        raise SetupError("Flutter archive checksum mismatch. Nothing was installed.")


def extract_sdk(archive, staging_directory):
    """Reject unsafe archive paths and extract the SDK to a temporary folder."""
    with zipfile.ZipFile(archive) as bundle:
        for member in bundle.infolist():
            path = PurePosixPath(member.filename.replace("\\", "/"))
            if (not path.parts or path.parts[0] != "flutter" or path.is_absolute()
                    or ".." in path.parts or any(":" in part for part in path.parts)):
                raise SetupError(f"Unexpected archive path: {member.filename}")
        bundle.extractall(staging_directory)
    if not valid_sdk(staging_directory / "flutter"):
        raise SetupError("Downloaded archive does not contain a complete Flutter SDK.")


def install_flutter(root):
    """Install the official stable SDK without replacing an existing directory."""
    if root.exists():
        raise SetupError(f"Installation destination already exists: {root}. Use --flutter-sdk or --install-root.")
    machine = os.environ.get("PROCESSOR_ARCHITEW6432", platform.machine()).lower()
    architecture = {"amd64": "x64", "x86_64": "x64", "arm64": "arm64", "aarch64": "arm64"}.get(machine)
    if architecture is None:
        raise SetupError(f"Unsupported Windows architecture: {machine}")
    with urllib.request.urlopen(FLUTTER_RELEASES, timeout=60) as response:
        manifest = json.load(response)
    release = choose_release(manifest, architecture)
    # Construct the URL from the known official host, not an arbitrary manifest URL.
    archive_path = release["archive"]
    if not re.fullmatch(r"stable/windows/[A-Za-z0-9._-]+\.zip", archive_path):
        raise SetupError(f"Unexpected Flutter archive name: {archive_path}")
    url = "https://storage.googleapis.com/flutter_infra_release/releases/" + archive_path
    print(f"Installing Flutter {release['version']} to {root}", flush=True)
    root.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="nabhavani-sdk-", dir=root.parent) as temporary:
        staging = Path(temporary)
        archive = staging / "flutter.zip"
        download_archive(url, archive, release["sha256"])
        extract_sdk(archive, staging)
        (staging / "flutter").rename(root)
    return {"version": release["version"], "sha256": release["sha256"], "url": url}


def require_approval(message, arguments):
    """Allow the user to approve system installations; never bypass policy."""
    print(message, flush=True)
    if arguments.check_only:
        raise SetupError("Installation disabled by --check-only.")
    if not arguments.yes:
        try:
            approved = input("Proceed? [y/N] ").strip().lower() in ("y", "yes")
        except EOFError:
            approved = False
        if not approved:
            raise SetupError("Installation was not approved. Re-run after installing the prerequisite.")


def find_git():
    """Locate Git on PATH or in the standard per-user and machine locations."""
    found = shutil.which("git.exe") or shutil.which("git")
    if found:
        return found
    for base in (os.environ.get("ProgramFiles"), os.environ.get("ProgramFiles(x86)"),
                 os.environ.get("LOCALAPPDATA")):
        if base:
            for relative in ("Git/cmd/git.exe", "Programs/Git/cmd/git.exe"):
                candidate = Path(base) / relative
                if candidate.is_file():
                    return str(candidate)
    return None


def winget_command():
    """Use Windows Package Manager, without downloading third-party scripts."""
    command = shutil.which("winget.exe") or shutil.which("winget")
    if command is None:
        raise SetupError("Windows Package Manager is unavailable. Install/update App Installer or install the prerequisite from its official website, then re-run.")
    return command


def checked_step(name, command, run):
    """Run and record a required command, reporting its specific failure."""
    result = run(name, command)
    if result["exitCode"] != 0:
        raise SetupError(f"{name} failed (exit {result['exitCode']}). See {result['log']}.")
    return result


def ensure_git(arguments, run):
    """Verify Git, install it only if absent, and verify the installed command."""
    git = find_git()
    if git is None:
        require_approval("Git for Windows is missing. Install it using winget?", arguments)
        checked_step("install-git", [winget_command(), "install", "--id", "Git.Git", "--exact", "--source", "winget"], run)
        refresh_path()
        git = find_git()
    if git is None:
        raise SetupError("Git is still unavailable after installation. Restart the terminal and re-run.")
    prepend_path(Path(git).parent)
    checked_step("git-version", [git, "--version"], run)


def doctor_visual_studio_ok(output):
    """Identify the Windows Visual Studio check, ignoring mobile warnings."""
    output = re.sub(r"\x1b\[[0-9;]*m", "", output)
    for line in output.splitlines():
        match = re.search(r"\[([^\]]+)\]\s+Visual Studio\s*-\s*develop Windows apps", line, re.IGNORECASE)
        if match:
            return match.group(1).strip() in ("✓", "√", "✔", "OK")
    return False


def installed_visual_studio():
    """Find a complete existing Visual Studio instance using Microsoft's vswhere."""
    base = os.environ.get("ProgramFiles(x86)", os.environ.get("ProgramFiles", ""))
    installer = Path(base) / "Microsoft Visual Studio/Installer"
    vswhere = installer / "vswhere.exe"
    if not vswhere.is_file():
        return installer, None
    result = subprocess.run([str(vswhere), "-latest", "-products", "*", "-format", "json", "-utf8"],
                            capture_output=True, encoding="utf-8", errors="replace", check=True)
    instances = json.loads(result.stdout or "[]")
    return installer, instances[0] if instances else None


def ensure_visual_studio(arguments, flutter, run, read_log):
    """Verify the Windows C++ workload, install or modify it, and verify again."""
    initial = run("flutter-doctor-before", [flutter, "doctor", "-v"])
    if doctor_visual_studio_ok(read_log(initial)):
        return
    installer, instance = installed_visual_studio()
    if instance is not None:
        path = instance["installationPath"]
        require_approval(f"Visual Studio at {path} needs Windows desktop development tools. Open its installer to add the C++ workload?", arguments)
        setup = installer / "setup.exe"
        if not setup.is_file():
            raise SetupError("Visual Studio Installer is missing. Repair the existing installation through Microsoft first.")
        # Interactive setup allows the user to review workload changes and UAC.
        # Start-Process -Wait waits for the installer process tree to exit.
        # Encode the PowerShell command to preserve quoted installation paths.
        import base64
        def ps_quote(value):
            return "'" + str(value).replace("'", "''") + "'"
        arguments_list = ["modify", "--installPath", '"' + path + '"', "--channelId", instance["channelId"], "--add", FLUTTER_WORKLOAD, "--includeRecommended", "--norestart"]
        script = (f"$p = Start-Process -FilePath {ps_quote(setup)} -ArgumentList "
                  f"{','.join(ps_quote(item) for item in arguments_list)} -Verb RunAs -Wait -PassThru; exit $p.ExitCode")
        encoded = base64.b64encode(script.encode("utf-16-le")).decode("ascii")
        run("modify-visual-studio", ["powershell.exe", "-NoProfile", "-EncodedCommand", encoded])
    else:
        require_approval("Visual Studio is missing. Install Visual Studio Community 2022 with Desktop development with C++? Review Microsoft's licence and approve any elevation prompts.", arguments)
        override = f"--wait --norestart --add {FLUTTER_WORKLOAD} --includeRecommended"
        run("install-visual-studio", [winget_command(), "install", "--id", "Microsoft.VisualStudio.2022.Community", "--exact", "--source", "winget", "--override", override])
    refresh_path()
    final = run("flutter-doctor-after", [flutter, "doctor", "-v"])
    if not doctor_visual_studio_ok(read_log(final)):
        raise SetupError("Flutter still reports a Visual Studio problem. Complete the installer or restart Windows if required, then re-run. See flutter-doctor-after.log.")


def probe_directory_symlinks(project_root):
    """Test actual directory symlink creation on the project filesystem.

    A temporary target and link are removed automatically. Checking the
    Developer Mode registry value alone would miss filesystem restrictions
    and cases where the current process already has symlink privileges.
    """
    try:
        with tempfile.TemporaryDirectory(prefix=".nabhavani-symlink-", dir=project_root) as temporary:
            root = Path(temporary)
            target = root / "target"
            target.mkdir()
            link = root / "link"
            os.symlink(target, link, target_is_directory=True)
            try:
                if not link.is_symlink() or not link.is_dir():
                    return "The directory link could not be resolved."
            finally:
                # Remove only the link, never recurse through it.
                if link.is_symlink():
                    link.unlink()
    except OSError as error:
        return str(error)
    return None


def ensure_symlink_support(arguments, record, project_root):
    """Verify, guide the user through enabling support, then verify again.

    Developer Mode changes a Windows security setting and can require
    administrator approval. Open the official Settings page instead of
    changing registry values or overriding organisational policy.
    """
    initial_error = probe_directory_symlinks(project_root)
    record["symlinkCheck"] = {"initialError": initial_error}
    if initial_error is None:
        record["symlinkCheck"]["status"] = "passed"
        print("Directory symlink support verified.", flush=True)
        return
    record["symlinkCheck"]["status"] = "blocked"
    print(f"Directory symlink check failed: {initial_error}", flush=True)
    instructions = ("Enable Developer Mode in Windows Settings (ms-settings:developers). "
                    "Administrator approval may be required. If managed by an organisation, "
                    "follow its policy. Keep Device Portal and Device Discovery off unless needed.")
    if arguments.check_only:
        raise SetupError(instructions)
    require_approval("Open Windows Settings to enable Developer Mode?", arguments)
    try:
        os.startfile("ms-settings:developers")
    except OSError as error:
        print(f"Could not open Settings automatically: {error}", flush=True)
    print(instructions, flush=True)
    try:
        input("After enabling Developer Mode, return here and press Enter to recheck. ")
    except EOFError:
        raise SetupError("Developer Mode needs interactive approval. Enable it and rerun setup.")
    final_error = probe_directory_symlinks(project_root)
    record["symlinkCheck"]["finalError"] = final_error
    if final_error is not None:
        raise SetupError(f"Directory symlinks still unavailable: {final_error}. Check permissions and filesystem support, then rerun setup.")
    record["symlinkCheck"]["status"] = "passed"
    print("Directory symlink support verified after configuration.", flush=True)


def prepare_windows(arguments, run, read_log, record):
    """Run discovery, installation where required, and fresh verification."""
    if platform.system() != "Windows":
        raise SetupError("This setup runner targets Windows only.")
    ensure_symlink_support(arguments, record, Path(__file__).resolve().parent.parent)
    refresh_path()
    ensure_git(arguments, run)
    install_root = (arguments.install_root or Path.home() / "develop/flutter").expanduser().resolve()
    explicit_root = arguments.flutter_sdk.expanduser().resolve() if arguments.flutter_sdk else None
    sdk = find_flutter(explicit_root, install_root)
    if sdk is None:
        require_approval(f"Flutter and its bundled Dart SDK are missing. Download the official stable Flutter SDK to {install_root}?", arguments)
        record["downloadedSdk"] = install_flutter(install_root)
        sdk = install_root
    record["flutterSdk"] = str(sdk)
    prepend_path(sdk / "bin")
    flutter = str(sdk / "bin/flutter.bat")
    dart = str(sdk / "bin/dart.bat")
    checked_step("flutter-version", [flutter, "--version"], run)
    checked_step("dart-version", [dart, "--version"], run)
    if arguments.persist_path and not arguments.check_only:
        save_user_path(sdk / "bin")
        record["userPathUpdated"] = True
    ensure_visual_studio(arguments, flutter, run, read_log)
    return flutter, dart
