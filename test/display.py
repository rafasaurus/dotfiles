import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


DISPLAY = Path(__file__).resolve().parents[1] / "common/.local/bin/helpers/display"
DOCKED = json.dumps([{"name": "DP-5"}, {"name": "eDP-1", "enabled": False}, {"name": "HDMI-A-1"}])


class DisplayTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        home = Path(temp.name)
        self.bin = home / "bin"
        self.bin.mkdir()
        self.config = home / "custom config/kanshi/config"
        self.menu = home / "menu"
        self.log = home / "log"
        self.env = dict(
            os.environ, HOME=str(home), PATH=f"{self.bin}:/usr/bin:/bin",
            XDG_CONFIG_HOME=str(self.config.parents[1]), WAYLAND_DISPLAY="wayland-test",
            MENU=str(self.menu), LOG=str(self.log),
        )
        self.stub("notify-send", "exit 0")
        self.stub("dmenu_command", 'cat >"$MENU"\nprintf "%s\\n" "$CHOICE"')
        self.stub("kanshi", 'printf "%s\\n" "$@" >"$LOG"')
        self.stub(
            "kanshictl",
            'if [ "$1" = status ]; then exit "${STATUS_RC:-1}"; fi\n'
            'printf "%s\\n" "$@" >"$LOG"\n'
            'if [ -n "$SWITCH_ERROR" ]; then printf "%s\\n" "$SWITCH_ERROR" >&2; exit 1; fi',
        )
        self.stub(
            "wdisplays",
            'if [ "$1" = --help ]; then printf "%s\\n" "$LIVE_OPTIONS"; exit; fi\n'
            'printf "%s\\n" "$GDK_BACKEND" "$@" >"$LOG"',
        )
        self.stub(
            "wlr-randr",
            'if [ "$1" = --json ]; then\n'
            '    if [ -e "$MENU" ]; then printf "%s\\n" "${AFTER_MENU-$OUTPUTS}";\n'
            '    else printf "%s\\n" "${OUTPUTS:-[]}"; fi\n'
            'else printf "%s\\n" "$@" >"$LOG"; fi',
        )

    def stub(self, command, body):
        path = self.bin / command
        path.write_text(f"#!/bin/sh\n{body}\n")
        path.chmod(0o755)

    def write_config(self):
        self.config.parent.mkdir(parents=True)
        self.config.write_text(
            'profile { }\nprofile mobile { }\n'
            'profile "Work desk" { }\nprofile mobile { }\n# profile ignored { }\n'
        )

    def run_display(self, *args, code=0, **env):
        result = subprocess.run(
            [DISPLAY, *args], env=dict(self.env, **env), capture_output=True,
            text=True, timeout=5,
        )
        self.assertEqual(result.returncode, code, result.stderr)
        return result

    def test_no_config_opens_live_controls_without_a_picker(self):
        self.run_display(LIVE_OPTIONS="--no-auto-apply --no-preview --no-kanshi")
        self.assertEqual(
            self.log.read_text().splitlines(),
            ["wayland", "--no-auto-apply", "--no-preview", "--no-kanshi"],
        )
        self.assertFalse(self.menu.exists())

    def test_live_controls_work_with_profiles_and_an_older_wdisplays(self):
        self.write_config()
        self.run_display(CHOICE="Configure connected monitors")
        self.assertEqual(self.log.read_text(), "wayland\n")
        self.assertEqual(
            self.menu.read_text().splitlines(),
            ["Configure connected monitors", "Profile: mobile", "Profile: Work desk"],
        )

    def test_switches_a_quoted_profile_as_one_argument(self):
        self.write_config()
        self.run_display(CHOICE="Profile: Work desk")
        self.assertEqual(self.log.read_text().splitlines(), ["switch", "Work desk"])

    def test_both_extends_to_all_connected_displays_in_one_call(self):
        self.run_display(CHOICE="Both", OUTPUTS=DOCKED)
        self.assertEqual(
            self.menu.read_text().splitlines(),
            ["Both", "Built-in only", "External only", "Configure connected monitors"],
        )
        self.assertEqual(self.log.read_text().splitlines(), [
            "--output", "eDP-1", "--on", "--pos", "0,0",
            "--output", "DP-5", "--on", "--right-of", "eDP-1",
            "--output", "HDMI-A-1", "--on", "--right-of", "DP-5",
        ])

    def test_builtin_only_remains_available_alongside_saved_profiles(self):
        self.write_config()
        self.run_display(CHOICE="Built-in only", OUTPUTS=DOCKED)
        self.assertIn("Profile: Work desk\n", self.menu.read_text())
        self.assertEqual(self.log.read_text().splitlines(), [
            "--output", "eDP-1", "--on", "--pos", "0,0",
            "--output", "DP-5", "--off", "--output", "HDMI-A-1", "--off",
        ])

    def test_external_only_enables_externals_before_disabling_builtin(self):
        self.run_display(CHOICE="External only", OUTPUTS=DOCKED)
        self.assertEqual(self.log.read_text().splitlines(), [
            "--output", "DP-5", "--on", "--pos", "0,0",
            "--output", "HDMI-A-1", "--on", "--right-of", "DP-5",
            "--output", "eDP-1", "--off",
        ])

    def test_output_removed_while_menu_is_open(self):
        result = self.run_display(
            CHOICE="External only", OUTPUTS=DOCKED, AFTER_MENU='[{"name":"eDP-1"}]', code=1,
        )
        self.assertIn("Display setup changed", result.stderr)
        self.assertFalse(self.log.exists())

    def test_undocked_laptop_opens_live_controls(self):
        self.run_display(OUTPUTS='[{"name":"LVDS-1"},{"name":"HEADLESS-1"}]')
        self.assertEqual(self.log.read_text(), "wayland\n")
        self.assertFalse(self.menu.exists())

    def test_cancelling_or_typing_an_unknown_profile_does_not_apply_anything(self):
        self.write_config()
        self.run_display(CHOICE="")
        self.run_display(CHOICE="Profile: unknown", code=1)
        self.assertFalse(self.log.exists())

    def test_reports_the_actual_switch_error(self):
        self.write_config()
        result = self.run_display(
            CHOICE="Profile: mobile", code=1, SWITCH_ERROR="Profile does not match the current output configuration",
        )
        self.assertIn("Profile does not match the current output configuration", result.stderr)

    def test_starts_kanshi_with_the_same_config_the_picker_reads(self):
        self.write_config()
        self.run_display("--autostart")
        self.assertEqual(self.log.read_text().splitlines(), ["-c", str(self.config)])

    def test_skips_autostart_without_a_config_or_with_a_running_daemon(self):
        self.run_display("--autostart")
        self.assertFalse(self.log.exists())
        self.write_config()
        self.run_display("--autostart", STATUS_RC="0")
        self.assertFalse(self.log.exists())


if __name__ == "__main__":
    unittest.main()
