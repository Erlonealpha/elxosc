"""Regression tests for ownership-bounded real-host cleanup."""

import os
import subprocess
import sys
import time

import pytest

from lifecycle import NO_CONSOLE, OwnedProcess, run_quiet


@pytest.mark.skipif(os.name != 'nt', reason='checks Windows console visibility')
def test_quiet_helper_has_no_visible_console_window():
    probe = ('import ctypes\n'
             'from ctypes import wintypes\n'
             'kernel, user = ctypes.windll.kernel32, ctypes.windll.user32\n'
             'kernel.GetConsoleWindow.restype = wintypes.HWND\n'
             'user.IsWindowVisible.argtypes = [wintypes.HWND]\n'
             'print(user.IsWindowVisible(kernel.GetConsoleWindow()))')
    result = run_quiet([sys.executable, '-c', probe], capture_output=True, text=True, check=True)
    assert result.stdout.strip() == '0'


def test_cleanup_invokes_graceful_shutdown_before_waiting():
    process = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)"],
                               start_new_session=(os.name != "nt"), creationflags=NO_CONSOLE)
    owned = OwnedProcess(process)
    calls = []
    owned.cleanup(lambda: (calls.append("quit"), process.terminate()), timeout=1)
    assert calls == ["quit"]
    assert process.poll() is not None


def test_cleanup_falls_back_when_graceful_shutdown_does_not_end_process():
    process = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(30)"],
                               start_new_session=(os.name != "nt"), creationflags=NO_CONSOLE)
    owned = OwnedProcess(process)
    owned.cleanup(lambda: time.sleep(0.01), timeout=0.1)
    assert process.poll() is not None
