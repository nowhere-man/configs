#!/usr/bin/env python3

from pathlib import Path
import os
import shlex
import subprocess
import tempfile

repo = Path(__file__).resolve().parent.parent
bootstrap = (repo / "macos/bootstrap.sh").read_text()
preferences = (repo / "macos/preference.sh").read_text()

with tempfile.TemporaryDirectory(prefix="configs-output-test-") as directory:
    root = Path(directory)
    mock_bin = root / "bin"
    mock_bin.mkdir()
    mock = '''#!/bin/zsh
tool="${0:t}"
print -r -- "raw stdout: $tool $*"
print -u2 -r -- "raw stderr: $tool $*"
case "$tool:$OUTPUT_TEST_MODE" in
  sudo:hostname-failure | activateSettings:reload-failure) exit 23 ;;
  killall:restart-warning) [[ "$1" != Finder ]] || exit 1 ;;
  defaults:defaults-failure) [[ "$3" != AppleInterfaceStyle ]] || exit 23 ;;
  defaults:textedit-failure) [[ "$2" != com.apple.TextEdit ]] || exit 23 ;;
  defaults:safari-failure) [[ "$3" != HomePage ]] || exit 23 ;;
  defaults:safari-later-failure) [[ "$3" != SearchProviderShortName ]] || exit 23 ;;
esac
exit 0
'''
    for tool in ("sudo", "defaults", "killall", "activateSettings"):
        executable = mock_bin / tool
        executable.write_text(mock)
        executable.chmod(0o755)

    # Keep HOME intact and replace all system writes with temporary paths or mocks.
    assert '"$HOME/Pictures/Screenshots"' in preferences
    reload_command = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
    assert reload_command in preferences
    preference_script = root / "preference.sh"
    preference_script.write_text(
        preferences.replace('"$HOME/Pictures/Screenshots"', '"$OUTPUT_TEST_SCREENSHOTS"')
        .replace(reload_command, shlex.quote(str(mock_bin / "activateSettings")))
    )
    # Exercise the real logging and step functions without running installation steps.
    harness = root / "bootstrap.sh"
    harness.write_text(bootstrap.split('log_info "BOOTSTRAP START"', 1)[0] + '''
run_step 17 "Apply macOS preferences" run_cmd zsh -x "$OUTPUT_TEST_PREFERENCES"
bootstrap_completed=true
''')
    screenshots = root / "Pictures/Screenshots"
    for mode, expected_status in (
        ("success", 0),
        ("success-again", 0),
        ("hostname-failure", 23),
        ("defaults-failure", 23),
        ("textedit-failure", 23),
        ("safari-failure", 23),
        ("safari-later-failure", 23),
        ("reload-failure", 23),
        ("restart-warning", 0),
        ("directory-failure", 1),
    ):
        log = root / mode / "bootstrap.log"
        screenshot_path = screenshots
        if mode == "directory-failure":
            screenshot_path = root / "blocked"
            screenshot_path.write_text("existing file\n")
        environment = dict(os.environ)
        environment.update(
            PATH=f"{mock_bin}:{os.environ['PATH']}",
            BOOTSTRAP_LOG_FILE=str(log),
            OUTPUT_TEST_MODE=mode,
            OUTPUT_TEST_SCREENSHOTS=str(screenshot_path),
            OUTPUT_TEST_PREFERENCES=str(preference_script),
        )
        result = subprocess.run(
            ["/bin/zsh", str(harness)], env=environment, input="y\n",
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=10,
        )
        output = result.stdout
        assert result.returncode == expected_status, (mode, result.returncode, output)
        assert log.read_text() == output, f"Terminal/log output differs: {mode}"
        assert "raw stdout:" in output and "raw stderr:" in output, mode
        assert str(preference_script) in output, mode
        if expected_status:
            assert "STEP 17: Apply macOS preferences FAILED" in output, (mode, output)
            assert "STEP 17: Apply macOS preferences SUCCESS" not in output, mode
            assert "BOOTSTRAP SUCCESS" not in output, mode
            assert "[ERROR]" in output, mode
            assert "raw stdout: killall" not in output, mode
        else:
            assert "BOOTSTRAP SUCCESS" in output, mode
            assert screenshots.is_dir(), mode
        if mode == "restart-warning":
            assert "[WARNING] 未能重启 Finder" in output, mode
            assert "raw stdout: killall Dock" in output, mode
        if mode in ("textedit-failure", "safari-failure"):
            assert "完全磁盘访问权限" in output, mode
        print(f"PASS: {mode}")
