# Протокол HID DualSense (проверено на живом устройстве)

Устройство: `DualSense Wireless Controller`, `VID 0x054C`, `PID 0x0CE6`, подключение — Bluetooth,
Windows 11, драйвер `hidclass`. Замеры — `docs/research/probe_dualsense.py`, вывод —
`docs/research/capture-log.txt`. Сверено с `SDL_hidapi_ps5.c` (SDL3, ветка `main`).

## 1. Что видит ОС

```
== XInput ==
  slot 0..3: ret=1167 (ERROR_DEVICE_NOT_CONNECTED)
== HID (Sony VID 054C) ==
  path   : \\?\hid#{00001124-0000-1000-8000-00805f9b34fb}_vid&0002054c_pid&0ce6#c&294bcbcb&2&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}
  vid=0x054c pid=0x0ce6 product='DualSense Wireless Controller'
  inputReportLen=78 outputReportLen=547 usagePage=0x01 usage=0x05
```

- `usagePage=0x01`, `usage=0x05` — Generic Desktop / Game Pad, один HID-интерфейс.
- Путь Bluetooth-интерфейса содержит `vid&0002054c` (не `vid_054c`), поэтому фильтровать
  устройства нужно по `HidD_GetAttributes` (`VendorID == 0x054C`), а не по строке пути.
- `CreateFileW` открывается с `GENERIC_READ | GENERIC_WRITE` и `FILE_SHARE_READ | FILE_SHARE_WRITE`
  (для чтения достаточно `GENERIC_READ`).
- GUID HID-интерфейса: `{4d1e55b2-f16f-11cf-88cb-001111000030}` (`HidD_GetHidGuid`).

## 2. Отчёты по Bluetooth (как на этом ПК)

```
len=78 id=0x01 : 01 55 7a 7d 84 08 00 0c 00 00 00 01 00 c1 ae fd
len=78 id=0x01 : 01 45 72 7d 84 08 00 10 00 00 00 01 00 c1 ae fd
len=78 id=0x01 : 01 40 72 7d 84 08 00 14 00 00 00 01 00 c1 ae fd
len=78 id=0x01 : 01 3b 77 7d 85 08 00 18 00 00 00 01 00 c1 ae fd
len=78 id=0x01 : 01 39 79 7d 85 08 00 1c 00 00 00 01 00 c1 ae fd
```

`id = 0x01` при длине **78** — это «simple»-раскладка (SDL: `size == 78 || size == 10` →
`PS5SimpleStatePacket_t`), payload начинается со смещения 1:

| смещение | поле | замечания |
|---|---|---|
| `[0]` | report id | `0x01` |
| `[1..4]` | LX, LY, RX, RY | 0..255, центр ≈ `0x80`; LY растёт **вниз** |
| `[5]` | face + hat | ст. ниббл: `0x1` □, `0x2` ✕, `0x4` ○, `0x8` △; мл. ниббл: hat `0`=вверх, `1`=вверх-вправо, `2`=вправо, `3`=вниз-вправо, `4`=вниз, `5`=вниз-влево, `6`=влево, `7`=вверх-влево, `8`=нейтраль |
| `[6]` | плечи и служебные | `0x01` L1, `0x02` R1, `0x04` L2 (цифр.), `0x08` R2 (цифр.), `0x10` Create, `0x20` Options, `0x40` L3, `0x80` R3 |
| `[7]` | PS / тачпад + счётчик | мл. биты: `0x01` PS, `0x02` тачпад; в покое байт шёл `0x08, 0x0c, 0x10, 0x14, 0x18` (+4 за отчёт) — старшие биты счётчик, младшие 2 бита — кнопки |
| `[8]` | L2, аналог | 0..255 |
| `[9]` | R2, аналог | 0..255 |
| `[10..]` | прочее | гироскоп/аксель/таймстемпы, для мода не нужны |

Пример покоя: `01 | 81 7f 7d 85 | 08 | 00 | 08 | 00 00` → стики около центра, лицо не нажато, hat = 8
(нейтраль), плечи не нажаты, триггеры 0.

## 3. Другие раскладки (на случай USB / расширенного режима)

| источник | id | длина | payload |
|---|---|---|---|
| USB extended | `0x01` | 64 | `[1..4]` стики, `[5]` L2, `[6]` R2, `[7]` счётчик, `[8]` face+hat, `[9]` L1/R1/L2/R2/Create/Options/L3/R3, `[10]` PS/тачпад/mute |
| BT extended | `0x31` | 78 | `[0]`=`0x31`, `[1]`=`0x01`, payload со смещения 2 → далее как USB extended |

Правило выбора раскладки в парсере:

```
id == 0x01 && (len == 78 || len == 10)  -> simple  (стики [1..4], face+hat [5], buttons1 [6], buttons2 [7], L2 [8], R2 [9])
id == 0x01 && len >= 64                 -> usb extended (стики [1..4], L2 [5], R2 [6], counter [7], face+hat [8], buttons1 [9], buttons2 [10])
id == 0x31                              -> bt extended  (то же, что usb extended, но payload со смещения 2)
```

> Проверено на этом ПК: **BT даёт именно simple-раскладку в 78-байтном отчёте `0x01`**, а не `0x31`.
> USB-раскладку и `0x31` нужно подтвердить на реальном USB-подключении (фаза 6 тестов),
> до тех пор парсер должен корректно обрабатывать все три варианта и писать в лог неопознанные отчёты.

## 4. Преобразование в XInput-состояние (`WolfPad.get_state`)

`WolfPad.get_state` возвращает `state.unpack("LSCCssss")`:

| элемент | XInput | из DualSense |
|---|---|---|
| `packet` | `dwPacketNumber` | счётчик, увеличиваем на каждый новый отчёт (гарантированно > 0) |
| `buttons` | `wButtons` (16 бит) | см. таблицу ниже |
| `left_trigger` | `bLeftTrigger` | L2 аналог 0..255 |
| `right_trigger` | `bRightTrigger` | R2 аналог 0..255 |
| `thumbLX` | `sThumbLX` | `(LX - 0x80) * 256`, кламп `-32768..32767` |
| `thumbLY` | `sThumbLY` | `(0x80 - LY) * 256` (инверсия: в XInput вверх = +) |
| `thumbRX` | `sThumbRX` | `(RX - 0x80) * 256` |
| `thumbRY` | `sThumbRY` | `(0x80 - RY) * 256` |

Биты `wButtons`:

| DualSense | бит XInput | значение |
|---|---|---|
| D-pad вверх / вниз / влево / вправо | `0x0001` / `0x0002` / `0x0004` / `0x0008` | `XINPUT_GAMEPAD_DPAD_*` |
| Options | `0x0010` | START |
| Create | `0x0020` | BACK |
| L3 / R3 | `0x0040` / `0x0080` | LEFT_THUMB / RIGHT_THUMB |
| L1 / R1 | `0x0100` / `0x0200` | LB / RB |
| ✕ Cross / ○ Circle / □ Square / △ Triangle | `0x1000` / `0x2000` / `0x4000` / `0x8000` | A / B / X / Y |

Порог триггеров и мёртвая зона применяются уже внутри `WolfPad`: `holds[16/17]` — при `>= 0.5`,
направления стиков — при `|ось| >= 0.5` после `PadConfig.deadzone` (по умолчанию `0.7`, т.е. движение
начинается с ~70 % отклонения). Мод может переопределить `PadConfig.deadzone` через `config.ini`.

## 5. Полезные ссылки

- SDL3 `src/joystick/hidapi/SDL_hidapi_ps5.c` — разбор `PS5SimpleStatePacket_t` /
  `PS5StatePacketCommon_t`, выбор смещения по `(id, length)`.
- Linux `hid-playstation` (`drivers/hid/hid-playstation.c`) — эталон структуры отчётов DS5.
