"""Run the local Windows verification sequence and retain a report.

Discover and install missing Windows prerequisites, verify them, then
build the probe. It does not publish releases or test audible sound.
"""

import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import platform
import shutil
import subprocess
import sys

from windows_setup import SetupError, prepare_windows

PROJECT_ROOT = Path(__file__).resolve().parent.parent


def run_step(name, command, report_directory):
    """Run a command, show its output and save the same output to a log."""
    log_path = report_directory / f"{name}.log"
    print(f"\n--- {name}: {subprocess.list2cmdline(command)}", flush=True)
    with log_path.open("w", encoding="utf-8") as log_file:
        try:
            process = subprocess.Popen(
                command,
                cwd=PROJECT_ROOT,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                text=True,
                encoding="utf-8",
                errors="replace",
            )
            for line in process.stdout:
                print(line, end="", flush=True)
                log_file.write(line)
            return_code = process.wait()
        except OSError as error:
            print(error, file=sys.stderr)
            log_file.write(f"Could not start command: {error}\n")
            return_code = 1
    return {
        "step": name,
        "command": command,
        "exitCode": return_code,
        "log": log_path.name,
    }


def create_report(report_directory):
    """Create a fresh report with an explicit untested listening record."""
    catalogue_path = PROJECT_ROOT / "assets/stations/default_stations.json"
    catalogue = json.loads(catalogue_path.read_text(encoding="utf-8"))
    listening_checks = []
    for station in catalogue["stations"]:
        for stream in station["streams"]:
            listening_checks.append({
                "stationId": station["id"],
                "stationName": station["name"],
                "candidate": stream["label"],
                "url": stream["url"],
                "opens": None,
                "audibleCorrectStation": None,
                "playsFiveMinutes": None,
                "stops": None,
                "notes": "",
            })
    report = {
        "schemaVersion": 1,
        "startedAtUtc": datetime.now(timezone.utc).isoformat(),
        "platform": platform.platform(),
        "buildStatus": "not_run",
        "commands": [],
        "listeningChecks": listening_checks,
        "manualChecks": {
            "stationSwitchWithoutOverlap": None,
            "volumeChanges": None,
            "stopAndRestart": None,
            "invalidUrl": None,
            "networkLossAndRestoration": None,
            "closeDuringPlayback": None,
        },
        "manualNotes": "",
    }
    # Preserve a separate copy of the blank listening record for the tester.
    manual_report = {
        "listeningChecks": listening_checks,
        "manualChecks": report["manualChecks"],
        "manualNotes": "",
    }
    (report_directory / "listening-results.json").write_text(
        json.dumps(manual_report, indent=2) + "\n", encoding="utf-8"
    )
    return report


def save_report(report_directory, report):
    """Save results after every step, including when a later command fails."""
    (report_directory / "build-report.json").write_text(
        json.dumps(report, indent=2) + "\n", encoding="utf-8"
    )


def main():
    """Check the SDK, build the application and optionally start it."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--launch", action="store_true", help="Launch the Windows debug player after a successful build.")
    parser.add_argument("--check-only", action="store_true", help="Inspect prerequisites without installing, changing user PATH or building.")
    parser.add_argument("--yes", action="store_true", help="Approve proposed installations; vendor licence and elevation prompts remain.")
    parser.add_argument("--persist-path", action="store_true", help="Add the selected Flutter SDK bin directory to the user PATH.")
    parser.add_argument("--flutter-sdk", type=Path, help="Path to an existing Flutter SDK root, not its bin directory.")
    parser.add_argument("--install-root", type=Path, help="Destination for a new SDK (default: ~/develop/flutter).")
    arguments = parser.parse_args()
    timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    report_directory = PROJECT_ROOT / "verification" / timestamp
    report_directory.mkdir(parents=True)
    report = create_report(report_directory)
    print(f"Reports: {report_directory}", flush=True)
    report["environmentSetup"] = {}
    save_report(report_directory, report)

    def record_step(name, command):
        result = run_step(name, command, report_directory)
        report["commands"].append(result)
        save_report(report_directory, report)
        return result

    def read_log(result):
        return (report_directory / result["log"]).read_text(encoding="utf-8")

    try:
        flutter, dart = prepare_windows(arguments, record_step, read_log, report["environmentSetup"])
    except (SetupError, OSError, ValueError, KeyError, subprocess.SubprocessError, RuntimeError) as error:
        report["buildStatus"] = "blocked"
        report["blockers"] = [str(error)]
        save_report(report_directory, report)
        print(f"Setup stopped: {error}", file=sys.stderr)
        return 1
    report["environmentSetup"]["status"] = "passed"
    save_report(report_directory, report)
    if arguments.check_only:
        print("Prerequisite checks passed. Build not requested.")
        return 0

    # Use the same SDK commands documented in the project's README. The
    # formatter is intentionally allowed to change formatting, not behaviour.
    steps = [
        ("windows-devices", [flutter, "devices"]),
        ("bootstrap", [sys.executable, str(PROJECT_ROOT / "tools/bootstrap.py")]),
        ("dependencies", [flutter, "pub", "get"]),
        ("format", [dart, "format", "lib", "test"]),
        ("analysis", [flutter, "analyze"]),
        ("tests", [flutter, "test"]),
        ("api-documentation", [dart, "doc", "."]),
        ("windows-build", [flutter, "build", "windows", "--debug"]),
    ]
    report["buildStatus"] = "running"
    save_report(report_directory, report)
    for name, command in steps:
        result = record_step(name, command)
        if result["exitCode"] != 0:
            report["buildStatus"] = "failed"
            save_report(report_directory, report)
            print(f"Verification stopped at {name}. See {result['log']}.", file=sys.stderr)
            return 1
        save_report(report_directory, report)
    report["buildStatus"] = "passed"
    save_report(report_directory, report)
    lockfile = PROJECT_ROOT / "pubspec.lock"
    if lockfile.exists():
        shutil.copy2(lockfile, report_directory / "pubspec.lock")
    print("Build checks passed. Live listening is still untested.")
    if arguments.launch:
        # Keep the interactive Flutter session attached to the terminal.
        return subprocess.call([flutter, "run", "-d", "windows"], cwd=PROJECT_ROOT)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
