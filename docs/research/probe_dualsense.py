#!/usr/bin/env python3
"""Разведка ввода для LonaRPG / DualSense (только чтение, ничего не меняет).

Что делает:
  1. Спрашивает XInput (слоты 0..3) — видит ли DualSense XInput-слой (как WolfPad в игре).
  2. Перечисляет HID-интерфейсы с VID 054C (Sony) через SetupAPI, печатает путь,
     VID/PID, product string и размеры input/output-отчётов.
  3. Читает 5 input-отчётов (overlapped ReadFile + таймаут) и печатает первые 16 байт.

Запуск (Hermes python или любой Python 3.10+ на Windows):
    python probe_dualsense.py
"""
import ctypes
import ctypes.wintypes as wt
import time

SONY_VID = 0x054C
HID_GUID_STR = "{4d1e55b2-f16f-11cf-88cb-001111000030}"


def probe_xinput():
    print("== XInput ==")
    try:
        xi = ctypes.WinDLL("xinput1_3.dll")
    except OSError:
        xi = ctypes.WinDLL("xinput9_1_0.dll")

    class XSTATE(ctypes.Structure):
        _fields_ = [("dwPacketNumber", wt.DWORD), ("wButtons", wt.WORD),
                    ("bLeftTrigger", ctypes.c_ubyte), ("bRightTrigger", ctypes.c_ubyte),
                    ("sThumbLX", ctypes.c_short), ("sThumbLY", ctypes.c_short),
                    ("sThumbRX", ctypes.c_short), ("sThumbRY", ctypes.c_short)]

    for i in range(4):
        st = XSTATE()
        r = xi.XInputGetState(i, ctypes.byref(st))
        print(f"  slot {i}: ret={r} (1167 = ERROR_DEVICE_NOT_CONNECTED) "
              f"packet={st.dwPacketNumber} buttons=0x{st.wButtons:04x}")


class GUID(ctypes.Structure):
    _fields_ = [("Data1", wt.DWORD), ("Data2", wt.WORD), ("Data3", wt.WORD),
                ("Data4", ctypes.c_ubyte * 8)]


class SP_DEVICE_INTERFACE_DATA(ctypes.Structure):
    _fields_ = [("cbSize", wt.DWORD), ("InterfaceClassGuid", GUID),
                ("Flags", wt.DWORD), ("Reserved", ctypes.c_void_p)]


class HIDD_ATTRIBUTES(ctypes.Structure):
    _fields_ = [("Size", wt.ULONG), ("VendorID", wt.USHORT),
                ("ProductID", wt.USHORT), ("VersionNumber", wt.USHORT)]


class HIDP_CAPS(ctypes.Structure):
    _fields_ = [("Usage", wt.USHORT), ("UsagePage", wt.USHORT),
                ("InputReportByteLength", wt.USHORT), ("OutputReportByteLength", wt.USHORT),
                ("FeatureReportByteLength", wt.USHORT), ("Reserved", wt.USHORT * 17),
                ("NumberLinkCollectionNodes", wt.USHORT), ("NumberInputButtonCaps", wt.USHORT),
                ("NumberInputValueCaps", wt.USHORT), ("NumberInputDataIndices", wt.USHORT),
                ("NumberOutputButtonCaps", wt.USHORT), ("NumberOutputValueCaps", wt.USHORT),
                ("NumberOutputDataIndices", wt.USHORT), ("NumberFeatureButtonCaps", wt.USHORT),
                ("NumberFeatureValueCaps", wt.USHORT), ("NumberFeatureDataIndices", wt.USHORT)]


class OVERLAPPED(ctypes.Structure):
    _fields_ = [("Internal", ctypes.c_void_p), ("InternalHigh", ctypes.c_void_p),
                ("Offset", wt.DWORD), ("OffsetHigh", wt.DWORD), ("hEvent", wt.HANDLE)]


def find_sony_hid():
    setupapi = ctypes.WinDLL("setupapi", use_last_error=True)
    hid = ctypes.WinDLL("hid.dll")
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)

    hid_guid = GUID()
    hid.HidD_GetHidGuid(ctypes.byref(hid_guid))
    setupapi.SetupDiGetClassDevsW.restype = ctypes.c_void_p
    setupapi.SetupDiGetClassDevsW.argtypes = [ctypes.POINTER(GUID), wt.LPCWSTR, wt.HWND, wt.DWORD]
    hdev = setupapi.SetupDiGetClassDevsW(ctypes.byref(hid_guid), None, None, 0x02 | 0x10)
    setupapi.SetupDiEnumDeviceInterfaces.argtypes = [
        ctypes.c_void_p, ctypes.c_void_p, ctypes.POINTER(GUID), wt.DWORD,
        ctypes.POINTER(SP_DEVICE_INTERFACE_DATA)]
    setupapi.SetupDiGetDeviceInterfaceDetailW.argtypes = [
        ctypes.c_void_p, ctypes.POINTER(SP_DEVICE_INTERFACE_DATA), ctypes.c_void_p,
        wt.DWORD, ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
    hid.HidD_GetPreparsedData.argtypes = [wt.HANDLE, ctypes.POINTER(ctypes.c_void_p)]
    hid.HidP_GetCaps.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    hid.HidD_GetProductString.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.ULONG]
    hid.HidD_GetAttributes.argtypes = [wt.HANDLE, ctypes.c_void_p]
    k32.CreateFileW.restype = wt.HANDLE
    k32.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, ctypes.c_void_p,
                                wt.DWORD, wt.DWORD, wt.HANDLE]

    print("== HID (Sony VID 054C) ==")
    found = []
    i = 0
    while True:
        did = SP_DEVICE_INTERFACE_DATA()
        did.cbSize = ctypes.sizeof(SP_DEVICE_INTERFACE_DATA)
        if not setupapi.SetupDiEnumDeviceInterfaces(hdev, None, ctypes.byref(hid_guid), i, ctypes.byref(did)):
            break
        i += 1
        need = wt.DWORD(0)
        setupapi.SetupDiGetDeviceInterfaceDetailW(hdev, ctypes.byref(did), None, 0, ctypes.byref(need), None)
        buf = ctypes.create_string_buffer(need.value + 8)
        # cbSize у SP_DEVICE_INTERFACE_DETAIL_DATA_W: 8 на x64, 6 на x86
        ctypes.cast(buf, ctypes.POINTER(wt.DWORD))[0] = 8 if ctypes.sizeof(ctypes.c_void_p) == 8 else 6
        if not setupapi.SetupDiGetDeviceInterfaceDetailW(hdev, ctypes.byref(did), buf, need.value, ctypes.byref(need), None):
            continue
        path = ctypes.wstring_at(ctypes.addressof(buf) + 4)
        # В Bluetooth-путях VID записан как "vid&0002054c", в USB — "vid_054c",
        # поэтому фильтруем по подстроке "054c" и дополнительно проверяем HidD_GetAttributes.
        if "054c" not in path.lower():
            continue
        h = k32.CreateFileW(path, 0x80000000 | 0x40000000, 3, None, 3, 0, None)
        attr = HIDD_ATTRIBUTES()
        attr.Size = ctypes.sizeof(HIDD_ATTRIBUTES)
        hid.HidD_GetAttributes(wt.HANDLE(h), ctypes.byref(attr))
        pp = ctypes.c_void_p()
        hid.HidD_GetPreparsedData(wt.HANDLE(h), ctypes.byref(pp))
        caps = HIDP_CAPS()
        hid.HidP_GetCaps(pp, ctypes.byref(caps))
        prod = ctypes.create_unicode_buffer(128)
        hid.HidD_GetProductString(wt.HANDLE(h), prod, 128)
        k32.CloseHandle(wt.HANDLE(h))
        print(f"  path   : {path}")
        print(f"  vid=0x{attr.VendorID:04x} pid=0x{attr.ProductID:04x} product={prod.value!r}")
        print(f"  inputReportLen={caps.InputReportByteLength} outputReportLen={caps.OutputReportByteLength} "
              f"usagePage=0x{caps.UsagePage:02x} usage=0x{caps.Usage:02x}")
        found.append((path, caps.InputReportByteLength))
    if not found:
        print("  не найдено")
    return found


def read_reports(path, length, count=5, timeout_ms=1000):
    print("== input reports ==")
    k32 = ctypes.WinDLL("kernel32", use_last_error=True)
    k32.CreateFileW.restype = wt.HANDLE
    k32.CreateFileW.argtypes = [wt.LPCWSTR, wt.DWORD, wt.DWORD, ctypes.c_void_p,
                                wt.DWORD, wt.DWORD, wt.HANDLE]
    k32.ReadFile.argtypes = [wt.HANDLE, ctypes.c_void_p, wt.DWORD,
                             ctypes.POINTER(wt.DWORD), ctypes.c_void_p]
    k32.WaitForSingleObject.argtypes = [wt.HANDLE, wt.DWORD]
    k32.GetOverlappedResult.argtypes = [wt.HANDLE, ctypes.c_void_p,
                                        ctypes.POINTER(wt.DWORD), wt.BOOL]
    k32.CreateEventW.restype = wt.HANDLE
    k32.CreateEventW.argtypes = [ctypes.c_void_p, wt.BOOL, wt.BOOL, wt.LPCWSTR]

    h = k32.CreateFileW(path, 0x80000000, 3, None, 3, 0x40000000, None)
    if h in (None, wt.HANDLE(-1).value):
        print("  CreateFileW failed, err =", ctypes.get_last_error())
        return
    ev = k32.CreateEventW(None, True, False, None)
    buf = ctypes.create_string_buffer(length + 8)
    ov = OVERLAPPED()
    ov.hEvent = ev
    t0 = time.time()
    got_n = 0
    while got_n < count and time.time() - t0 < 4:
        k32.ResetEvent(ev)
        got = wt.DWORD(0)
        ok = k32.ReadFile(h, buf, length, ctypes.byref(got), ctypes.byref(ov))
        if not ok:
            err = ctypes.get_last_error()
            if err != 997:  # ERROR_IO_PENDING
                print("  ReadFile err =", err)
                break
        if k32.WaitForSingleObject(ev, timeout_ms) != 0:
            print("  timeout waiting for report")
            k32.CancelIo(h)
            break
        n = wt.DWORD(0)
        k32.GetOverlappedResult(h, ctypes.byref(ov), ctypes.byref(n), False)
        data = buf.raw[:n.value]
        print(f"  len={n.value} id=0x{data[0]:02x} : {data[:16].hex(' ')}")
        got_n += 1
    k32.CloseHandle(h)


if __name__ == "__main__":
    probe_xinput()
    devs = find_sony_hid()
    if devs:
        read_reports(devs[0][0], devs[0][1])
