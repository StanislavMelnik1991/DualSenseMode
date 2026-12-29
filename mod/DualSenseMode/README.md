# DualSenseMode — мод поддержки DualSense для LonaRPG

Версия 0.1.0. Читает DualSense (PS5) напрямую через HID и отдаёт его состояние игре
в XInput-формате (шим `WolfPad.get_state`). Внешние драйверы/DLL не нужны.

## Установка

1. Скопировать папку `DualSenseMode` в `<LonaRPG>/ModScripts/_Mods/DualSenseMode`.
2. Включить мод одним из способов:
   - в `UserData/GameMods.ini` добавить секцию:
     ```ini
     [DualSenseMode]
     Banned = 0
     LoadOrder = 2
     ```
   - или в игре: меню модов → DualSenseMode → включить (после включения игра может
     предложить перезапуск).
3. Запустить игру. В `ModScripts/_Mods/DualSenseMode/DualSenseMode.log` появится
   `DualSenseMode 0.1.0 loaded` и `DualSense connected`.

Не запускать одновременно DS4Windows / Steam Input с эмуляцией Xbox-пада:
при `mode = auto` мод уступает реальному XInput-паду, но лучше держать только один источник.

## Настройки (`config.ini` рядом с модом, создаётся при первом запуске)

| ключ | по умолчанию | смысл |
|---|---|---|
| `enabled` | `true` | включён ли мод |
| `mode` | `auto` | `auto` — DualSense, но уступить реальному XInput-паду; `dualsense` — всегда HID; `xinput` — мод выключен |
| `deadzone` | пусто | переопределить `PadConfig.deadzone` игры (0..1); пусто = как в игре (0.7) |
| `swap_face` | `false` | поменять местами ✕ (A) и ○ (B) |
| `ps_as` | `start` | кнопка PS → `none/back/start/a/b/x/y/lb/rb/lt/rt/l3/r3` |
| `touchpad_as` | `back` | нажатие тачпада → то же |
| `touchpad_mouse` | `off` | `on` — тачпад как мышь: палец двигает курсор, клик тачпада = ЛКМ. Работает только при включённом в игре «Управлении мышью» (MouseEnable); пока оно выключено, клик работает как `touchpad_as` |
| `touchpad_sensitivity` | `1.0` | чувствительность тачпада (1.0 = 1:1 к экрану 1920×1080) |
| `trigger_threshold` | `0.5` | порог цифрового срабатывания L2/R2 |
| `debug_log` | `false` | писать в лог каждое изменение состояния (кнопки/триггеры/стики) |

Привязки к действиям игры — штатные: меню игры → настройки управления → вкладка геймпада
(`[GamePad]` в `UserData/GameLona.ini`). Мод лишь отдаёт физические кнопки в стандартные
XInput-слоты: ✕=A, ○=B, □=X, △=Y, D-pad, левый/правый стик, L1/R1, L2/R2, L3/R3,
Create=Back, Options=Start, PS/тачпад — по `ps_as`/`touchpad_as`.

## Лог

`DualSenseMode.log` в папке мода. При `debug_log = true` пишутся изменения состояния
(`state buttons=0x... lt=... rt=... l=x,y r=x,y | layout=... face=... hat=...`).
При превышении 256 КБ лог пересоздаётся.

## Известные ограничения

- Вибрация и адаптивные триггеры пока не реализованы (см. docs/02-plan.md, фаза 7).
- Раскладка отчётов проверена на Bluetooth (78 байт, `id=0x01`, «simple»). USB и `0x31`
  обрабатываются парсером по описанию SDL, но на железе ещё не проверялись.
- Если DualSense скрыт программой HidHide, мод его не увидит.
