"""Opt-in non-destructive smoke test against a temporary Windows text field."""
import ctypes
from ctypes import wintypes as w
import os
import sys
import time
from bolt_input_plan import StopPlan, validate
from bolt_peer import WindowsDesktop, elevated_process
from bolt_win32_input import AppInput

def main():
    if sys.platform != "win32" or elevated_process() is not False or WindowsDesktop().busy() is not False:
        print("SKIP: standard, non-gaming Windows desktop is required.")
        return 77
    u = ctypes.WinDLL("user32", use_last_error=True)
    c = u.CreateWindowExW
    c.argtypes = [w.DWORD,w.LPCWSTR,w.LPCWSTR,w.DWORD,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_int,w.HWND,w.HMENU,w.HINSTANCE,w.LPVOID]
    c.restype = w.HWND
    u.SetFocus.argtypes = [w.HWND]
    u.SetFocus.restype = w.HWND
    u.DestroyWindow.argtypes = [w.HWND]
    u.GetWindowTextW.argtypes = [w.HWND,w.LPWSTR,ctypes.c_int]
    u.GetWindowTextW.restype = ctypes.c_int
    hwnd = c(0,"EDIT","",0x10CF0084,80,80,420,200,None,None,None,None)
    if not hwnd:
        raise OSError(ctypes.get_last_error(),"Could not open the temporary text field.")
    try:
        u.SetFocus(hwnd)
        active = True
        backend = AppInput(hwnd,os.getpid(),lambda:active)
        # Never send to a window other than this script's own temporary text field.
        try:
            backend.step(validate([{"kind":"type","text":"Bolt typed an isolated draft."}],(400,160))[0])
        except StopPlan as error:
            print(f"SKIP: {error}")
            return 77
        output = ctypes.create_unicode_buffer(256)
        u.GetWindowTextW(hwnd,output,len(output))
        assert output.value == "Bolt typed an isolated draft.", repr(output.value)
        active = False
        try:
            backend.step(validate([{"kind":"type","text":"unexpected"}],(400,160))[0])
        except StopPlan:
            pass
        else:
            raise AssertionError("Cancelled input was not rejected")
        u.GetWindowTextW(hwnd,output,len(output))
        assert output.value == "Bolt typed an isolated draft."
        print("PASS: real Win32 text entry and cancellation; no files or existing apps touched.")
        return 0
    finally:
        u.DestroyWindow(hwnd)

if __name__ == "__main__":
    raise SystemExit(main())
