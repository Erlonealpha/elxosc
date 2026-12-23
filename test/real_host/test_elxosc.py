"""Smoke test for loading the real elxosc entry point in mpv.net."""

from pathlib import Path
import time
import wave
from direct_input import DirectInput
from test_ass_text_probe import resize_viewport

import pytest


def wait_for_property(client, process, log, name, expected, timeout=5):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        assert process.poll() is None, f"host exited; log:\n{log.read_text(errors='replace')}"
        try:
            last = client.command("get_property", name, timeout=1)
        except AssertionError:
            last = None
        if last == expected:
            return
        time.sleep(0.05)
    pytest.fail(f"{name}: expected {expected!r}, last observed {last!r}; "
                f"host log:\n{log.read_text(errors='replace')}")


@pytest.mark.real_host
def test_elxosc_script_loads_and_accepts_demo_message(real_host_factory):
    script = Path(__file__).parents[2] / "main.lua"
    with real_host_factory(f"--script={script}", "--force-window=yes",
                           "--geometry=1280x720", direct_input=True) as (client, _, process, log):
        # The command must be accepted while the script is loaded. The Lua
        # handler increments DemoState; the host remaining alive is the
        # portable observable result available through mpv IPC.
        wait_for_property(client, process, log, "user-data/elxosc-demo-open", "false")
        client.command("script-message", "elxosc-demo-open")
        wait_for_property(client, process, log, "user-data/elxosc-demo-count", "0")
        assert client.command("script-message", "elxosc-demo") is None
        assert process.poll() is None
        wait_for_property(client, process, log, "user-data/elxosc-demo-count", "1")
        count = client.command("get_property", "user-data/elxosc-demo-count")
        assert count == "1"
        dimensions = client.command("get_property", "osd-dimensions")
        assert dimensions is not None


def wait_for_navigation_key(client, process, log, enabled, timeout=5):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        assert process.poll() is None, log.read_text(errors="replace")
        bindings = client.command("get_property", "input-bindings")
        claimed = any(binding.get("section") == "elxosc-navigation"
                      and binding.get("key") == "ESC"
                      and binding.get("priority", -1) >= 0 for binding in bindings)
        if claimed == enabled:
            return
        time.sleep(0.05)
    pytest.fail(f"navigation ESC enabled={enabled} not reached; "
                f"host log:\n{log.read_text(errors='replace')}")


@pytest.mark.real_host
@pytest.mark.parametrize('preset', ['original', 'reduced'])
def test_settings_target_recovers_after_narrow_window(real_host_factory, tmp_path, preset):
    script = Path(__file__).parents[2] / 'main.lua'
    opts = tmp_path / 'config' / 'script-opts' / 'elxosc.conf'
    opts.parent.mkdir(parents=True, exist_ok=True)
    opts.write_text(f'player.layout.layout_option={preset}\nplayer.layout.scale=1.5\n'
                    'player.auto_hide.enabled=no\n', encoding='utf-8')
    media = tmp_path / 'settings.wav'
    with wave.open(str(media), 'wb') as stream:
        stream.setparams((1, 2, 48000, 0, 'NONE', 'not compressed'))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f'--script={script}', '--force-window=yes', '--geometry=1280x720',
                           direct_input=True) as (client, _, process, log):
        opened = 'user-data/elxosc-settings-open'
        wait_for_property(client, process, log, opened, 'false')
        client.command('set_property', 'pause', True)
        client.command('loadfile', str(media))
        wait_for_property(client, process, log, 'idle-active', False)
        with DirectInput(process, client) as pointer:
            for width, height, expected in [(640, 360, 'false'), (1280, 720, 'true')]:
                viewport = resize_viewport(client, process, log, width, height)
                x, y = round(viewport['w'] - 127 * 1.5), viewport['h'] - 60
                pointer.move(x, y)
                time.sleep(0.25)
                pointer.click(x, y)
                time.sleep(0.15)
                wait_for_property(client, process, log, opened, expected)


@pytest.mark.real_host
def test_define_demo_button_opens_closes_and_reopens(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / "main.lua"
    media = tmp_path / "demo-controls.wav"
    with wave.open(str(media), "wb") as stream:
        stream.setparams((1, 2, 48000, 0, "NONE", "not compressed"))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f"--script={script}", "--force-window=yes",
                           "--geometry=1280x720", direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, "user-data/elxosc-demo-open", "false")
        client.command("set_property", "pause", True)
        client.command("loadfile", str(media))
        wait_for_property(client, process, log, "idle-active", False)
        dimensions = client.command("get_property", "osd-dimensions")
        width, height = dimensions["w"], dimensions["h"]
        with DirectInput(process, client) as pointer:
            trigger_x, trigger_y = int(width - 172 * 1.5), int(height - 40 * 1.5)
            # Extension popup is 168px wide centered above trigger; Demo button sits at trailing right of the row.
            popup_demo_x, popup_demo_y = int(trigger_x + 62 * 1.5), int(height - 80 * 1.5)
            pointer.move(trigger_x, trigger_y)
            deadline = time.monotonic() + 5
            while True:
                bindings = client.command("get_property", "input-bindings")
                if any(binding.get("section", "").startswith("elxosc-input")
                       and binding.get("key") == "MBTN_LEFT"
                       and binding.get("priority", -1) >= 0 for binding in bindings):
                    break
                assert time.monotonic() < deadline, "Main input sections were not enabled"
                time.sleep(0.05)
            # Hover on the extension popup trigger opens the popup after its short delay.
            time.sleep(0.35)
            pointer.move(popup_demo_x, popup_demo_y)
            time.sleep(0.08)
            pointer.click(popup_demo_x, popup_demo_y)
            wait_for_property(client, process, log, "user-data/elxosc-demo-open", "true")
            wait_for_property(client, process, log, "user-data/elxosc-demo-count", "0")
            client.command("script-message", "elxosc-demo")
            wait_for_property(client, process, log, "user-data/elxosc-demo-count", "1")
            pointer.click(width - 72, 80)
            wait_for_property(client, process, log, "user-data/elxosc-demo-open", "false")
            wait_for_navigation_key(client, process, log, False)
            pointer.move(trigger_x, trigger_y)
            time.sleep(0.35)
            pointer.move(popup_demo_x, popup_demo_y)
            time.sleep(0.08)
            pointer.click(popup_demo_x, popup_demo_y)
            wait_for_property(client, process, log, "user-data/elxosc-demo-open", "true")
            wait_for_property(client, process, log, "user-data/elxosc-demo-count", "0")


@pytest.mark.real_host
def test_autohide_clears_thumbfast_without_a_pointer_leave(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / "main.lua"
    # Protocol peer proves the production script-message-to boundary. It does
    # not replace the external decoder or claim pixel-level thumbnail evidence.
    peer = tmp_path / "thumbfast.lua"
    peer.write_text(
        "local mp = require 'mp'\n"
        "local requests, clears = 0, 0\n"
        "mp.register_script_message('announce', function()\n"
        "    mp.commandv('script-message', 'thumbfast-info', "
        "'{\"width\":320,\"height\":180,\"available\":true,\"disabled\":false}')\n"
        "end)\n"
        "mp.register_script_message('thumb', function()\n"
        "    requests = requests + 1\n"
        "    mp.set_property('user-data/elxosc-test-thumb-state', 'visible')\n"
        "    mp.set_property('user-data/elxosc-test-thumb-requests', tostring(requests))\n"
        "end)\n"
        "mp.register_script_message('clear', function()\n"
        "    clears = clears + 1\n"
        "    mp.set_property('user-data/elxosc-test-thumb-state', 'cleared')\n"
        "    mp.set_property('user-data/elxosc-test-thumb-clears', tostring(clears))\n"
        "end)\n"
        "mp.set_property('user-data/elxosc-test-thumb-state', 'ready')\n",
        encoding="utf-8",
    )
    media = tmp_path / "thumb-controls.wav"
    with wave.open(str(media), "wb") as stream:
        stream.setparams((1, 2, 48000, 0, "NONE", "not compressed"))
        stream.writeframes(bytes(48000 * 2 * 12))
    with real_host_factory(f"--script={script}", "--force-window=yes",
                           "--geometry=1280x720", direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, "user-data/elxosc-demo-open", "false")
        client.command("load-script", str(peer))
        wait_for_property(client, process, log, "user-data/elxosc-test-thumb-state", "ready")
        client.command("set_property", "pause", True)
        client.command("loadfile", str(media))
        wait_for_property(client, process, log, "idle-active", False)
        client.command("script-message-to", "thumbfast", "announce")
        time.sleep(0.3)
        dimensions = client.command("get_property", "osd-dimensions")
        width, height = dimensions["w"], dimensions["h"]
        with DirectInput(process, client) as pointer:
            x, y = int(width * 0.3), int(height - 100 * 1.5)
            pointer.move(x, y)
            wait_for_property(client, process, log, "user-data/elxosc-test-thumb-state", "visible")
            requests = client.command("get_property", "user-data/elxosc-test-thumb-requests")
            wait_for_property(client, process, log, "user-data/elxosc-test-thumb-state", "cleared")
            assert client.command("get_property", "user-data/elxosc-test-thumb-clears") == "1"
            assert client.command("get_property", "user-data/elxosc-test-thumb-requests") == requests
            pointer.move(x + 30, y)
            wait_for_property(client, process, log, "user-data/elxosc-test-thumb-state", "visible")
            pointer.move(int(width / 2), int(height / 2))
            wait_for_property(client, process, log, "user-data/elxosc-test-thumb-state", "cleared")
            assert client.command("get_property", "user-data/elxosc-test-thumb-clears") == "2"


@pytest.mark.real_host
@pytest.mark.parametrize("sync_seek", [False, True], ids=["async-default", "sync-opt-out"])
def test_timeline_click_drag_resume_and_thumbfast_follow(real_host_factory, tmp_path, sync_seek):
    script = Path(__file__).parents[2] / "main.lua"
    peer = tmp_path / "thumbfast.lua"
    peer.write_text(
        "local mp = require 'mp'\n"
        "mp.register_script_message('announce', function()\n"
        "    mp.commandv('script-message', 'thumbfast-info', "
        "'{\"width\":320,\"height\":180,\"available\":true,\"disabled\":false}')\n"
        "end)\n"
        "mp.register_script_message('thumb', function(seconds)\n"
        "    mp.set_property('user-data/elxosc-test-thumb-time', seconds)\n"
        "end)\n"
        "mp.register_script_message('clear', function() end)\n"
        "local loads = 0\n"
        "mp.register_event('file-loaded', function()\n"
        "    loads = loads + 1\n"
        "    mp.set_property('user-data/elxosc-test-file-loads', tostring(loads))\n"
        "end)\n"
        "mp.set_property('user-data/elxosc-test-thumb-time', '-1')\n",
        encoding="utf-8",
    )
    media = tmp_path / "timeline-controls.wav"
    with wave.open(str(media), "wb") as stream:
        stream.setparams((1, 2, 48000, 0, "NONE", "not compressed"))
        stream.writeframes(bytes(48000 * 2 * 60))
    script_options = ["--script-opts=elxosc-timeline-async-seek=no"] if sync_seek else []
    with real_host_factory(f"--script={script}", "--force-window=yes", *script_options,
                           "--geometry=1280x720", direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, "user-data/elxosc-demo-open", "false")
        client.command("load-script", str(peer))
        wait_for_property(client, process, log, "user-data/elxosc-test-thumb-time", "-1")
        client.command("loadfile", str(media))
        wait_for_property(client, process, log, "idle-active", False)
        client.command("set_property", "pause", False)
        wait_for_property(client, process, log, "pause", False)
        client.command("script-message-to", "thumbfast", "announce")
        time.sleep(0.3)
        dimensions = client.command("get_property", "osd-dimensions")
        width, height = dimensions["w"], dimensions["h"]
        left, span = 25 * 1.5, width - 50 * 1.5
        x, target_x, y = int(left + span * 0.2), int(left + span * 0.5), int(height - 100 * 1.5)
        with DirectInput(process, client) as pointer:
            assert client.command("get_property", "user-data/elxosc-test-timeline-async") is (not sync_seek)
            pointer.move(x, y)
            time.sleep(0.3)
            pointer.down()
            try:
                time.sleep(0.2)
                assert client.command("get_property", "pause") is False, "press alone must not pause"
            finally:
                pointer.up()
            wait_for_property(client, process, log, "pause", False)
            assert 60 * 0.15 < client.command("get_property", "time-pos") < 60 * 0.3

            assert pointer.down()['capture'], 'timeline press did not acquire capture'
            try:
                pointer.move(target_x, y)
                wait_for_property(client, process, log, "pause", True)
                # Allow the pause observer to rebuild the production player;
                # the active seek callback must survive this replacement.
                time.sleep(0.3)
                target_x = int(left + span * 0.6)
                pointer.move(target_x, y)
                deadline = time.monotonic() + 5
                while True:
                    preview = float(client.command("get_property", "user-data/elxosc-test-thumb-time"))
                    if abs(preview - 60 * 0.6) < 0.2:
                        break
                    assert process.poll() is None, log.read_text(errors="replace")
                    assert time.monotonic() < deadline, f"drag preview stayed at {preview}"
                    time.sleep(0.05)
            finally:
                pointer.up()
            wait_for_property(client, process, log, "pause", False)
            assert abs(client.command("get_property", "time-pos") - 60 * 0.6) < 2

            client.command("set_property", "pause", True)
            time.sleep(0.3)
            pointer.move(x, y)
            pointer.down()
            try:
                pointer.move(int(left + span * 0.4), int(height / 2))
                time.sleep(0.3)
                assert abs(client.command("get_property", "time-pos") - 60 * 0.4) < 1, (
                    "a stationary drag must finish its pending seek before release"
                )
            finally:
                pointer.send("up", int(left + span * 0.45), int(height / 2), "left")
            wait_for_property(client, process, log, "pause", True)
            deadline = time.monotonic() + 5
            while True:
                position = client.command("get_property", "time-pos")
                if abs(position - 60 * 0.45) < 1:
                    break
                assert time.monotonic() < deadline, f"release position stayed at {position}"
                time.sleep(0.05)

            pointer.move(x, y)
            assert pointer.down()["capture"]
            pointer.move(int(left + span * 0.8), y)
            client.command("loadfile", str(media), "replace")
            wait_for_property(client, process, log, "user-data/elxosc-test-file-loads", "2")
            assert not pointer.up()["capture"]
            time.sleep(0.15)
            assert client.command("get_property", "time-pos") < 1, "old release must not seek the reloaded file"
            assert pointer.down()["capture"], "a new drag must work on the reloaded file"
            pointer.up()


@pytest.mark.real_host
def test_demo_navigation_returns_results_and_releases_escape(real_host_factory, tmp_path):
    script = Path(__file__).parents[2] / "main.lua"
    # mpv.net supplies its own default ESC=quit binding, overriding --input-conf.
    # A separate script gives both hosts an observable, non-navigation fallback.
    fallback = tmp_path / "host_escape.lua"
    fallback.write_text(
        "local mp = require 'mp'\n"
        "mp.add_forced_key_binding('ESC', 'host-escape', function()\n"
        "    mp.set_property('user-data/elxosc-test-escape', 'host')\n"
        "end)\n"
        "mp.set_property('user-data/elxosc-test-escape', 'ready')\n",
        encoding="utf-8",
    )
    with real_host_factory(f"--script={script}", "--force-window=yes",
                           "--geometry=1280x720", direct_input=True) as (client, _, process, log):
        wait_for_property(client, process, log, "user-data/elxosc-demo-open", "false")
        client.command("script-message", "elxosc-demo-open")
        wait_for_property(client, process, log, "user-data/elxosc-demo-route", "home")
        client.command("load-script", str(fallback))
        wait_for_property(client, process, log, "user-data/elxosc-test-escape", "ready")
        # Navigation begins after the entry point's initialization-only assembly.
        deadline = time.monotonic() + 5
        while "define window closed" not in log.read_text(errors="replace"):
            assert process.poll() is None, log.read_text(errors="replace")
            assert time.monotonic() < deadline, log.read_text(errors="replace")
            time.sleep(0.05)
        wait_for_navigation_key(client, process, log, False)
        client.command("script-message", "elxosc-demo")
        wait_for_property(client, process, log, "user-data/elxosc-demo-count", "1")
        client.command("script-message", "elxosc-demo", "page")
        wait_for_property(client, process, log, "user-data/elxosc-demo-route", "details")
        wait_for_navigation_key(client, process, log, True)
        # The covered home State and its PlayerContext message bridge stay alive.
        client.command("script-message", "elxosc-demo")
        wait_for_property(client, process, log, "user-data/elxosc-demo-count", "2")
        client.command("keypress", "ESC")
        wait_for_property(client, process, log, "user-data/elxosc-demo-result", "Page: dismissed")
        wait_for_property(client, process, log, "user-data/elxosc-demo-returns", "1")
        wait_for_property(client, process, log, "user-data/elxosc-demo-route", "home")

        client.command("script-message", "elxosc-demo", "popup")
        wait_for_property(client, process, log, "user-data/elxosc-demo-route", "popup")
        wait_for_navigation_key(client, process, log, True)
        client.command("keypress", "ESC")
        wait_for_property(client, process, log, "user-data/elxosc-demo-result", "Popup: dismissed")
        wait_for_property(client, process, log, "user-data/elxosc-demo-returns", "2")
        wait_for_navigation_key(client, process, log, False)
        client.command("keypress", "ESC")
        wait_for_property(client, process, log, "user-data/elxosc-test-escape", "host")
        assert client.command("get_property", "user-data/elxosc-demo-count") == "2"
