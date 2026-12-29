#!/usr/bin/env python3
"""Захват отчётов DualSense для поиска полей тачпада.

Пишет каждый отчёт (время от старта в мс + hex) в файл, затем печатает,
какие байты менялись, и сохраняет сегменты «покой» / «активность».

Запуск: python touchpad_probe.py <секунды> <файл-вывода>
"""
import ctypes
import ctypes.wintypes as wt
import sys
import time

HID_GUID = "{4d1e55b2-f16f-11cf-88cb-001111000030}"


def find_sony_path():
    setupapi = ctypes.WinDLL("setupapi", use_last_error=True)
    hid = ctypes.WinDLL("hid.dll")
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)

    class GUID(ctypes.Structure):
        _fields_ = [("Data1", wt.DWORD), ("Data2", wt.WORD), ("Data3", wt.WORD),
                    ("Data4", ctypes.c_ubyte * 8)]

    class DID(ctypes.Structure):
        _fields_ = [("cbSize", wt.DWORD), ("InterfaceClassGuid", GUID),
                    ("Flags", wt.DWORD), ("Reserved", ctypes.c_void_p)]

    class ATTR(ctypes.Structure):
        _fields_ = [("Size", wt.ULONG), ("VendorID", wt.USHORT),
                    ("ProductID", wt.USHORT), ("VersionNumber", wt.USHORT)]

    g = GUID()
    hid.HidD_GetHidGuid(ctypes.byref(g))
    setupapi.SetupDiGetClassDevsW.restype = ctypes.c_void_p
    setupapi.SetupDiGetClassDevsW.argtypes = [ctypes.POINTER(GUID), wt.LPCWSTR, wt.HWND, wt.DWORD]
    hdev = setupapi.SetupDiGetClassDevsW(ctypes.byref(g), None, None, 0x02 | 0x10)
    setupapi.SetupDiEnumDeviceInterfaces.argtypes = [
        ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(GUID), wt.DWORD, ctypes.POINTER(DID)]
    setupapi.SetupDiGetDeviceInterfaceDetailW.argtypes = [
        ctypes.c_void_p, ctypes.POINTER(DID), ctypes.c_void_p, wt.DWORD, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
    hid.HidD_GetAttributes.argtypes = [wt.HANDLE, ctypes.c_void_p]
    k32.CreateFileW.restype = wt.HANDLE
    k32.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, ctypes.c_void_p, wt.DWORD, wt.DWORD, wt.HANDLE]

    i = 0
    while True:
        did = DID()
        did.cbSize = ctypes.sizeof(DID)
        if not setupapi.SetupDiEnumDeviceInterfaces(hdev, None, ctypes.byref(g), i, ctypes.byref(did)):
            break
        i += 1
        need = wt.DWORD(0)
        setupapi.SetupDiGetDeviceInterfaceDetailW(hdev, ctypes.byref(did), None, 0, ctypes.byref(need), None)
        buf = ctypes.create_string_buffer(need.value + 8)
        ctypes.cast(buf, ctypes.POINTER(wt.DWORD))[0] = 8 if ctypes.sizeof(ctypes.c_void_p) == 8 else 6
        if not setupapi.SetupDiGetDeviceInterfaceDetailW(hdev, ctypes.byref(did), buf, need.value, ctypes.byref(need), None):
            continue
        path = ctypes.wstring_at(ctypes.addressof(buf) + 4)
        if "054c" not in path.lower():
            continue
        h = k32.CreateFileW(path, 0x80000000 | 0x40000000, 3, None, 3, 0, None)
        a = ATTR()
        a.Size = ctypes.sizeof(ATTR)
        hid.HidD_GetAttributes(wt.HANDLE(h), ctypes.byref(a))
        k32.CloseHandle(wt.HANDLE(h))
        if a.VendorID == 0x054C:
            return path
    return None


def main():
    duration = float(sys.argv[1]) if len(sys.argv) > 1 else 60.0
    out_path = sys.argv[2] if len(sys.argv) > 2 else "touchpad-capture.txt"
    path = find_sony_path()
    if not path:
        print("DualSense not found")
        return 1

    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateFileW.restype = wt.HANDLE
    k32.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, ctypes.c_void_p, wt.DWORD, wt.DWORD, wt.HANDLE]
    k32.ReadFile.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.DWORD, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
    k32.WaitForSingleObject.argtypes = [wt.HANDLE, wt.DWORD]
    k32.GetOverlappedResult.argtypes = [wt.HANDLE, ctypes.c_void_p, ctypes.POINTER(wt.DWORD), wt.BOOL]
    k32.CreateEventW.restype = wt.HANDLE
    k32.CreateEventW.argtypes = [ctypes.c_void_p, wt.BOOL, wt.BOOL, wt.LPCWSTR]
    k32.ResetEvent.argtypes = [wt.HANDLE]

    class OVERLAPPED(ctypes.Structure):
        _fields_ = [("Internal", ctypes.c_void_p), ("InternalHigh", ctypes.c_void_p),
                    ("Offset", wt.DWORD), ("OffsetHigh", wt.DWORD), ("hEvent", wt.HANDLE)]

    h = k32.CreateFileW(path, 0x80000000, 3, None, 3, 0x40000000, None)
    ev = k32.CreateEventW(None, True, False, None)
    buf = ctypes.create_string_buffer(128)
    ov = OVERLAPPED()
    ov.hEvent = ev
    t0 = time.time()
    rows = []
    with open(out_path, "w", encoding="utf-8") as f:
        f.write("# DualSense capture: ms_since_start hex_report\n")
        f.flush()
        while time.time() - t0 < duration:
            k32.ResetEvent(ev)
            got = wt.DWORD(0)
            ok = k32.ReadFile(h, buf, 128, ctypes.byref(got), ctypes.byref(ov))
            if not ok and ctypes.get_last_error() != 997:
                break
            if k32.WaitForSingleObject(ev, 300) != 0:
                continue
            n = wt.DWORD(0)
            k32.GetOverlappedResult(h, ctypes.byref(ov), ctypes.byref(n), False)
            data = buf.raw[:n.value]
            ms = int((time.time() - t0) * 1000)
            rows.append((ms, data))
            f.write(f"{ms} {data.hex()}\n")
            if len(rows) % 50 == 0:
                f.flush()
    k32.CloseHandle(h)

    # сводка
    if rows:
        L = min(len(r[1]) for r in rows)
        print(f"reports: {len(rows)}, len: {L}")
        varying = [i for i in range(L) if len(set(r[1][i] for r in rows)) > 1]
        print("varying offsets:", varying)
        for i in varying:
            vals = [r[1][i] for r in rows]
            print(f"  [{i}] min={min(vals):02x} max={max(vals):02x} uniq={len(set(vals))}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
