"""Move/click only inside a window owned by the isolated host process tree."""

import ctypes
import os
import time
from ctypes import wintypes


class _ProcessEntry(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("usage", wintypes.DWORD),
               ("pid", wintypes.DWORD), ("heap", ctypes.c_size_t),
               ("module", wintypes.DWORD), ("threads", wintypes.DWORD),
               ("parent", wintypes.DWORD), ("priority", wintypes.LONG),
               ("flags", wintypes.DWORD), ("exe", wintypes.WCHAR * 260)]


def _descendants(root):
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    kernel.Process32FirstW.argtypes = [wintypes.HANDLE, ctypes.POINTER(_ProcessEntry)]
    kernel.Process32NextW.argtypes = kernel.Process32FirstW.argtypes
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    snapshot = kernel.CreateToolhelp32Snapshot(2, 0)
    if snapshot == ctypes.c_void_p(-1).value:
        raise ctypes.WinError(ctypes.get_last_error())
    parents = {}
    entry = _ProcessEntry()
    entry.size = ctypes.sizeof(entry)
    try:
        found = kernel.Process32FirstW(snapshot, ctypes.byref(entry))
        while found:
            parents[entry.pid] = entry.parent
            found = kernel.Process32NextW(snapshot, ctypes.byref(entry))
    finally:
        kernel.CloseHandle(snapshot)
    owned = {root}
    while True:
        extended = owned | {pid for pid, parent in parents.items() if parent in owned}
        if extended == owned:
            return owned
        owned = extended


def _enum_host_windows(user, process, callback):
    desktop = getattr(process, '_quiet_desktop', None)
    user.EnumDesktopWindows.argtypes = [wintypes.HANDLE, type(callback), wintypes.LPARAM]
    if not user.EnumDesktopWindows(desktop, callback, 0):
        raise ctypes.WinError(ctypes.get_last_error())


def owned_window_pid(process):
    """Find the video window's process without activating it or moving input."""
    if os.name != 'nt':
        return process.pid
    user = ctypes.WinDLL('user32', use_last_error=True)
    user.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    user.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
    user.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user.IsWindowVisible.argtypes = [wintypes.HWND]
    owned = _descendants(process.pid)
    candidates = []
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    def visit(hwnd, _):
        pid = wintypes.DWORD()
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        window_class = ctypes.create_unicode_buffer(256)
        user.GetClassNameW(hwnd, window_class, len(window_class))
        if pid.value in owned and user.IsWindowVisible(hwnd) and window_class.value != 'ConsoleWindowClass':
            rect = wintypes.RECT()
            user.GetClientRect(hwnd, ctypes.byref(rect))
            video_class = window_class.value.startswith('WindowsForms10.Window.8') or window_class.value in ('mpv', 'mpv.exe')
            candidates.append((video_class, (rect.right - rect.left) * (rect.bottom - rect.top), pid.value))
        return True

    _enum_host_windows(user, process, callback_type(visit))
    if not candidates:
        raise RuntimeError('isolated host has no owned video window')
    return max(candidates)[2]


class WindowInput:
    def __init__(self, process, client):
        if getattr(process, '_quiet_host', False):
            raise RuntimeError('quiet hosts require DirectInput; desktop input is explicitly visible-only')
        self.process, self.client = process, client
        self.user = None
        self.hwnd = None
        if os.name == "nt":
            self.user = ctypes.WinDLL("user32", use_last_error=True)
            self.user.SetProcessDpiAwarenessContext.argtypes = [wintypes.HANDLE]
            self.user.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
            self.user.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
            self.user.IsWindowVisible.argtypes = [wintypes.HWND]
            self.user.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
            self.user.ClientToScreen.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.POINT)]
            self.user.SetForegroundWindow.argtypes = [wintypes.HWND]
            self.user.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
            self.original_cursor = wintypes.POINT()
            self.user.GetCursorPos(ctypes.byref(self.original_cursor))
            owned = _descendants(process.pid)
            candidates = []
            callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

            def visit(hwnd, _):
                pid = wintypes.DWORD()
                self.user.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
                rect = wintypes.RECT()
                window_class = ctypes.create_unicode_buffer(256)
                self.user.GetClassNameW(hwnd, window_class, len(window_class))
                if pid.value in owned and self.user.IsWindowVisible(hwnd):
                    self.user.GetClientRect(hwnd, ctypes.byref(rect))
                    area = (rect.right - rect.left) * (rect.bottom - rect.top)
                    if area > 10000 and window_class.value != 'ConsoleWindowClass':
                        candidates.append((area, hwnd))
                return True

            self.user.EnumWindows(callback_type(visit), 0)
            if not candidates:
                raise RuntimeError("isolated host has no visible owned window")
            self.hwnd = max(candidates)[1]
            pid = wintypes.DWORD()
            self.user.GetWindowThreadProcessId(self.hwnd, ctypes.byref(pid))
            if pid.value not in owned:
                raise RuntimeError("selected window no longer belongs to the isolated host")
            self.window_pid = pid.value
            self.kernel = ctypes.WinDLL('kernel32', use_last_error=True)
            self.kernel.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
            self.kernel.OpenProcess.restype = wintypes.HANDLE
            self.kernel.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
            self.kernel.CloseHandle.argtypes = [wintypes.HANDLE]
            # Retain the process identity; avoid enumeration in each move.
            self.window_process = self.kernel.OpenProcess(0x00100000, False, self.window_pid)
            if not self.window_process:
                raise ctypes.WinError(ctypes.get_last_error())
            self.user.SetForegroundWindow(self.hwnd)

    def move(self, x, y):
        if self.process.poll() is not None:
            raise RuntimeError("host exited before pointer input")
        if self.user:
            pid = wintypes.DWORD()
            self.user.GetWindowThreadProcessId(self.hwnd, ctypes.byref(pid))
            if pid.value != self.window_pid or self.kernel.WaitForSingleObject(self.window_process, 0) != 258:
                raise RuntimeError("window no longer belongs to the isolated host")
            rect = wintypes.RECT()
            self.user.GetClientRect(self.hwnd, ctypes.byref(rect))
            if not (0 <= x < rect.right and 0 <= y < rect.bottom):
                raise ValueError("pointer position lies outside the owned client area")
            point = wintypes.POINT(int(x), int(y))
            self.user.ClientToScreen(self.hwnd, ctypes.byref(point))
            stamp = time.perf_counter()
            if not self.user.SetCursorPos(point.x, point.y):
                raise ctypes.WinError(ctypes.get_last_error())
            return stamp
        else:
            stamp = time.perf_counter()
            self.client.command("mouse", int(x), int(y))
            return stamp

    def click(self, x, y):
        self.move(x, y)
        time.sleep(0.3)
        # Use mpv's button transport at the real native cursor position. This
        # still exercises section-area selection and the production input path.
        self.client.command("keydown", "MBTN_LEFT")
        try:
            time.sleep(0.2)
        finally:
            self.client.command("keyup", "MBTN_LEFT")

    def __enter__(self):
        return self

    def __exit__(self, *_):
        if self.user:
            self.user.SetCursorPos(self.original_cursor.x, self.original_cursor.y)
            self.kernel.CloseHandle(self.window_process)


def resize_owned_window(process, width, height):
    """Resize the owned video window without moving the cursor or activating it."""
    user = ctypes.WinDLL('user32', use_last_error=True)
    user.SetProcessDpiAwarenessContext.argtypes = [wintypes.HANDLE]
    user.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
    user.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    user.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
    user.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    user.IsWindowVisible.argtypes = [wintypes.HWND]
    user.SetWindowPos.argtypes = [wintypes.HWND, wintypes.HWND, ctypes.c_int, ctypes.c_int,
                                  ctypes.c_int, ctypes.c_int, wintypes.UINT]
    owned = _descendants(process.pid)
    candidates = []
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)

    def visit(hwnd, _):
        pid = wintypes.DWORD()
        user.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
        window_class = ctypes.create_unicode_buffer(256)
        user.GetClassNameW(hwnd, window_class, len(window_class))
        rect = wintypes.RECT()
        if pid.value in owned and window_class.value != 'ConsoleWindowClass':
            user.GetClientRect(hwnd, ctypes.byref(rect))
            area = (rect.right - rect.left) * (rect.bottom - rect.top)
            if user.IsWindowVisible(hwnd):
                video_class = window_class.value.startswith('WindowsForms10.Window.8') or window_class.value in ('mpv', 'mpv.exe')
                candidates.append((video_class, area, hwnd, pid.value))
        return True

    _enum_host_windows(user, process, callback_type(visit))
    if not candidates:
        raise RuntimeError('isolated host has no owned video window to resize')
    _, _, hwnd, expected_pid = max(candidates)
    pid = wintypes.DWORD()
    user.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    if pid.value != expected_pid or process.poll() is not None:
        raise RuntimeError('resize window no longer belongs to the isolated host')
    if getattr(process, '_quiet_host', False):
        class Placement(ctypes.Structure):
            _fields_ = [('length', wintypes.UINT), ('flags', wintypes.UINT),
                       ('show', wintypes.UINT), ('min', wintypes.POINT),
                       ('max', wintypes.POINT), ('normal', wintypes.RECT)]
        user.GetWindowPlacement.argtypes = [wintypes.HWND, ctypes.POINTER(Placement)]
        user.SetWindowPlacement.argtypes = [wintypes.HWND, ctypes.POINTER(Placement)]
        placement = Placement()
        placement.length = ctypes.sizeof(placement)
        if not user.GetWindowPlacement(hwnd, ctypes.byref(placement)):
            raise ctypes.WinError(ctypes.get_last_error())
        # Update the restore rectangle and show mode in a single operation, so
        # no frame is first restored over the user's desktop.
        x = user.GetSystemMetrics(76) + user.GetSystemMetrics(78) + 1024
        y = user.GetSystemMetrics(77) + user.GetSystemMetrics(79) + 1024
        placement.flags = 0
        placement.show = 4  # SW_SHOWNOACTIVATE
        placement.normal = wintypes.RECT(x, y, x + width, y + height)
        if not user.SetWindowPlacement(hwnd, ctypes.byref(placement)):
            raise ctypes.WinError(ctypes.get_last_error())
        flags = 0x14  # SWP_NOZORDER | SWP_NOACTIVATE
    else:
        x = y = 0
        flags = 0x16  # SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE
    if not user.SetWindowPos(hwnd, None, x, y, width, height, flags):
        raise ctypes.WinError(ctypes.get_last_error())
    rect = wintypes.RECT()
    if not user.GetClientRect(hwnd, ctypes.byref(rect)):
        raise ctypes.WinError(ctypes.get_last_error())
    return rect.right - rect.left, rect.bottom - rect.top
