"""Start a Windows test host on a private, non-input desktop."""

import _winapi
import ctypes
from ctypes import wintypes as w
from contextlib import ExitStack, contextmanager
import os
import msvcrt
import subprocess
import uuid


class StartupInfo(ctypes.Structure):
    _fields_ = [('cb', w.DWORD), ('reserved', w.LPWSTR), ('desktop', w.LPWSTR), ('title', w.LPWSTR),
                ('x', w.DWORD), ('y', w.DWORD), ('width', w.DWORD), ('height', w.DWORD),
                ('columns', w.DWORD), ('rows', w.DWORD), ('fill', w.DWORD), ('flags', w.DWORD),
                ('show', w.WORD), ('reserved_size', w.WORD), ('reserved_bytes', w.LPVOID),
                ('stdin', w.HANDLE), ('stdout', w.HANDLE), ('stderr', w.HANDLE)]


class ExtendedStartup(ctypes.Structure):
    _fields_ = [('info', StartupInfo), ('attributes', w.LPVOID)]


class ProcessInfo(ctypes.Structure):
    _fields_ = [('process', w.HANDLE), ('thread', w.HANDLE), ('pid', w.DWORD), ('tid', w.DWORD)]


class DesktopProcess:
    """The process operations used by OwnedProcess and the IPC clients."""

    def __init__(self, info):
        self.pid = info.pid
        self._handle = info.process
        self.returncode = None

    def wait(self, timeout=None):
        if self.returncode is not None:
            return self.returncode
        milliseconds = 0xffffffff if timeout is None else int(timeout * 1000)
        if _winapi.WaitForSingleObject(self._handle, milliseconds) == _winapi.WAIT_TIMEOUT:
            raise subprocess.TimeoutExpired(self.pid, timeout)
        self.returncode = _winapi.GetExitCodeProcess(self._handle)
        return self.returncode

    def poll(self):
        if self.returncode is not None:
            return self.returncode
        if _winapi.WaitForSingleObject(self._handle, 0) == _winapi.WAIT_TIMEOUT:
            return None
        self.returncode = _winapi.GetExitCodeProcess(self._handle)
        return self.returncode

    def kill(self):
        _winapi.TerminateProcess(self._handle, 1)


@contextmanager
def launch_quiet_host(arguments, log):
    user = ctypes.WinDLL('user32', use_last_error=True)
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    user.CreateDesktopW.argtypes = [w.LPCWSTR, w.LPCWSTR, w.LPVOID, w.DWORD, w.DWORD, w.LPVOID]
    user.CreateDesktopW.restype = w.HANDLE
    user.CloseDesktop.argtypes = [w.HANDLE]
    kernel.CreateProcessW.argtypes = [w.LPCWSTR, w.LPWSTR, w.LPVOID, w.LPVOID, w.BOOL, w.DWORD,
                                      w.LPVOID, w.LPCWSTR, ctypes.POINTER(StartupInfo), ctypes.POINTER(ProcessInfo)]
    kernel.InitializeProcThreadAttributeList.argtypes = [w.LPVOID, w.DWORD, w.DWORD, ctypes.POINTER(ctypes.c_size_t)]
    kernel.UpdateProcThreadAttribute.argtypes = [w.LPVOID, w.DWORD, ctypes.c_size_t, w.LPVOID,
                                                ctypes.c_size_t, w.LPVOID, w.LPVOID]
    kernel.DeleteProcThreadAttributeList.argtypes = [w.LPVOID]
    # subprocess.STARTUPINFO does not expose lpDesktop. STARTUPINFOEX also
    # restricts inheritance to these two streams when tests launch concurrently.
    name = 'elxosc-' + uuid.uuid4().hex
    with ExitStack() as resources:
        desktop = user.CreateDesktopW(name, None, None, 0, 0x01ff, None)
        if not desktop:
            raise ctypes.WinError(ctypes.get_last_error())
        resources.callback(user.CloseDesktop, desktop)
        startup = ExtendedStartup()
        startup.info.cb = ctypes.sizeof(startup)
        startup.info.desktop = name
        startup.info.flags = subprocess.STARTF_USESTDHANDLES | subprocess.STARTF_USESHOWWINDOW
        startup.info.show = 7  # SW_SHOWMINNOACTIVE
        with ExitStack() as launch:
            size = ctypes.c_size_t()
            kernel.InitializeProcThreadAttributeList(None, 1, 0, ctypes.byref(size))
            attributes = ctypes.create_string_buffer(size.value)
            if not kernel.InitializeProcThreadAttributeList(attributes, 1, 0, ctypes.byref(size)):
                raise ctypes.WinError(ctypes.get_last_error())
            launch.callback(kernel.DeleteProcThreadAttributeList, attributes)
            startup.attributes = ctypes.addressof(attributes)

            source = launch.enter_context(open(os.devnull, 'rb'))
            output = launch.enter_context(log.open('wb'))
            current = _winapi.GetCurrentProcess()
            handles = []
            for stream in (source, output):
                handle = _winapi.DuplicateHandle(current, msvcrt.get_osfhandle(stream.fileno()),
                                                 current, 0, True, _winapi.DUPLICATE_SAME_ACCESS)
                launch.callback(_winapi.CloseHandle, handle)
                handles.append(handle)
            allowed = (w.HANDLE * 2)(*handles)
            startup.info.stdin, startup.info.stdout = handles
            startup.info.stderr = startup.info.stdout
            handle_list_attribute = 0x20002  # PROC_THREAD_ATTRIBUTE_HANDLE_LIST
            if not kernel.UpdateProcThreadAttribute(attributes, 0, handle_list_attribute, allowed,
                                                    ctypes.sizeof(allowed), None, None):
                raise ctypes.WinError(ctypes.get_last_error())

            command = ctypes.create_unicode_buffer(subprocess.list2cmdline(arguments))
            info = ProcessInfo()
            flags = subprocess.CREATE_NO_WINDOW | 0x80000  # EXTENDED_STARTUPINFO_PRESENT
            if not kernel.CreateProcessW(arguments[0], command, None, None, True, flags, None, None,
                                         ctypes.byref(startup.info), ctypes.byref(info)):
                raise ctypes.WinError(ctypes.get_last_error())
            resources.callback(_winapi.CloseHandle, info.process)
            _winapi.CloseHandle(info.thread)
        process = DesktopProcess(info)
        process._quiet_desktop = desktop
        yield process
