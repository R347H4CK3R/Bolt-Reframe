"""Prototype Win32 app-scoped messages. No server route, global SendInput or focus stealing."""
import ctypes
from ctypes import wintypes as w
import sys

from bolt_input_plan import StopPlan

VK = {"TAB": 9, "ESC": 27, "UP": 38, "DOWN": 40, "LEFT": 37, "RIGHT": 39,
      "HOME": 36, "END": 35, "BACKSPACE": 8}

class _GUI(ctypes.Structure):
    _fields_ = [("cbSize", w.DWORD), ("flags", w.DWORD)] + [
        (name, w.HWND) for name in ("active", "focus", "capture", "menu", "move_size", "caret")
    ] + [("caret_rect", w.RECT)]

class AppInput:
    def __init__(self, hwnd, pid, granted):
        if sys.platform != "win32":
            raise OSError("Needs a Windows desktop.")
        if not isinstance(hwnd, int) or not isinstance(pid, int) or min(hwnd,pid) <= 0:
            raise ValueError("Select a foreground window first.")
        self.hwnd, self.pid, self.granted = hwnd, pid, granted
        u = self.u = ctypes.WinDLL("user32", use_last_error=True)
        def bind(name, result, *arguments):
            api = getattr(u, name)
            api.restype = result
            api.argtypes = list(arguments)
        bind("GetForegroundWindow", w.HWND)
        bind("GetWindowThreadProcessId", w.DWORD, w.HWND, ctypes.POINTER(w.DWORD))
        bind("GetGUIThreadInfo", w.BOOL, w.DWORD, ctypes.POINTER(_GUI))
        bind("IsChild", w.BOOL, w.HWND, w.HWND)
        bind("GetClientRect", w.BOOL, w.HWND, ctypes.POINTER(w.RECT))
        bind("ClientToScreen", w.BOOL, w.HWND, ctypes.POINTER(w.POINT))
        bind("ScreenToClient", w.BOOL, w.HWND, ctypes.POINTER(w.POINT))
        bind("WindowFromPoint", w.HWND, w.POINT)
        bind("SendMessageTimeoutW", w.LPARAM, w.HWND, w.UINT, w.WPARAM, w.LPARAM,
             w.UINT, w.UINT, ctypes.POINTER(ctypes.c_size_t))

    def _thread(self, window):
        owner = w.DWORD()
        thread = self.u.GetWindowThreadProcessId(window, ctypes.byref(owner))
        if not thread or owner.value != self.pid:
            raise StopPlan("Target window owner changed.")
        return thread

    def _ready(self):
        if not self.granted() or self.u.GetForegroundWindow() != self.hwnd:
            raise StopPlan("Input stopped: the approved window is no longer active.")
        return self._thread(self.hwnd)

    def _send(self, window, message, wp, lp=0):
        self._ready()
        self._thread(window)
        if window != self.hwnd and not self.u.IsChild(self.hwnd, window):
            raise StopPlan("Input target is outside the approved window.")
        result = ctypes.c_size_t()
        if not self.u.SendMessageTimeoutW(window, message, wp, lp, 2, 100, ctypes.byref(result)):
            raise StopPlan("Windows blocked input or the app did not respond.")

    def step(self, step):
        thread = self._ready()
        if step.kind == "click":
            x,y = step.value
            box = w.RECT()
            if not self.u.GetClientRect(self.hwnd, ctypes.byref(box)) or not 0 <= x < box.right or not 0 <= y < box.bottom:
                raise StopPlan("The click is outside the currently approved window.")
            point = w.POINT(x,y)
            if not self.u.ClientToScreen(self.hwnd, ctypes.byref(point)):
                raise StopPlan("Could not resolve the click location.")
            window = self.u.WindowFromPoint(point)
            if not window or not self.u.ScreenToClient(window, ctypes.byref(point)):
                raise StopPlan("Could not resolve the selected control.")
            lp = (point.x & 0xffff) | ((point.y & 0xffff) << 16)
            self._send(window, 0x0201, 1, lp)
            self._send(window, 0x0202, 0, lp)
            return
        gui = _GUI(cbSize=ctypes.sizeof(_GUI))
        if not self.u.GetGUIThreadInfo(thread, ctypes.byref(gui)) or not gui.focus:
            raise StopPlan("No focused control is available in this app.")
        if step.kind == "type":
            raw = step.value.encode("utf-16-le")
            for i in range(0,len(raw),2):
                self._send(gui.focus, 0x0102, int.from_bytes(raw[i:i+2],"little"), 1)
        elif step.kind == "key" and step.value in VK:
            value = VK[step.value]
            self._send(gui.focus, 0x0100, value, 1)
            self._send(gui.focus, 0x0101, value, 0xc0000001)
        else:
            raise StopPlan("This input kind is not enabled.")
