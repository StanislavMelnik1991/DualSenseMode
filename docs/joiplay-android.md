# JoiPlay (Android): почему мод там не работает и что делать

Проверено 2026-12-29 на HONOR Magic V3 (Android), JoiPlay, копии игры
`JoiPlay/games/LonaRPG108340/LonaRPG108340` (и `LonaRPG_B0107513`).

## Что показали логи телефона

`ModScripts/_Mods/DualSenseMode/DualSenseMode.log` (JoiPlay):

```
INFO: config.ini created with defaults: /storage/emulated/0/JoiPlay/games/LonaRPG108340/.../config.ini
INFO: DualSenseMode 0.1.0 loaded (enabled=true mode=auto)
INFO: platform=aarch64-linux-android win32api=yes
INFO: WolfPad hook installed
```

- мод загружается и ставит шим, но строки `DualSense connected` нет — HID-слой не может открыть
  устройство: на Android `Win32API` в mkxp — заглушка (константа есть, вызовы ничего не делают).
- `logs.txt` игры подтверждает движок: `Applied patch ... MKXP.apply_overrides`, `SDL_APP_*` —
  JoiPlay запускает игру на **mkxp (SDL)**, а не на RGSS301, поэтому XInput/HID/Win32API недоступны.

**Вывод: на JoiPlay мод физически не может читать DualSense — он только для Windows.**
На телефоне его можно выключить (`Banned = 1` в `UserData/GameMods.ini`) или удалить папку.

## Как геймпад работает на телефоне

JoiPlay сам перехватывает DualSense (Android видит его как gamepad) и превращает нажатия
в **клавиатурные события** по файлу `<папка игры>/keymap.json`:

```json
[ { "button": 96, "keycode": 66, "device": "DualSense Wireless Controller" }, ... ]
```

`button` — Android keycode кнопки геймпада (96=A/✕, 97=B/○, 99=X/□, 100=Y/△, 102=L1, 103=R1,
104=L2, 105=R2, 106=L3, 107=R3, 108=Start, 109=Select, 110=PS/MODE, 188/189 — служебные),
`keycode` — Android keycode клавиши, которую получит игра (66=Enter, 52=X, 29=A, ...).
Это и есть «как через Steam»: игра видит клавиатуру, а не геймпад (в `GameLona.ini` телефона
`GamePadUImode = KB`).

### Оригинальная раскладка JoiPlay (`phone-joiplay-keymap-original.json`)

| DualSense | Android keycode | клавиша игры (`[Keyboard]`) |
|---|---|---|
| ✕ (96) | 66 Enter | C — подтвердить |
| ○ (97) | 32 D | S3 (не отмена!) |
| □ (99) | 29 A | S1 |
| △ (100) | 47 S | S2 |
| L1 (102) | 35 G | S5 |
| R1 (103) | 46 R | S9 |
| L2 (104) | 45 Q | S6 |
| R2 (105) | 51 W | S7 |
| L3 (106) | 113 Ctrl | CTRL |
| R3 (107) | 59 Shift | SHIFT |
| Start (108) | 34 F | S4 |
| Select (109) | 111 Esc | B — отмена/меню |

### Скорректированная раскладка (`phone-joiplay-keymap-lonarpg.json`, залита на телефон)

| DualSense | было | стало |
|---|---|---|
| ○ (97) | 32 D (S3) | **52 X** → B (отмена/меню, как `X_LINK` на ПК) |
| PS (110) | — | **33 E** → S8 |
| тачпад (188) | — | **69 минус** → L (листать вниз) |
| (189) | — | **70 равно** → R (листать вверх) |

Остальные кнопки — как в оригинале. Применено к копиям `LonaRPG108340` и `LonaRPG_B0107513`
(оригинал сохранён в `docs/research/phone-joiplay-keymap-original.json`).
Нужно проверить на телефоне: работают ли PS/тачпад (Android может не присылать 110/188 для них)
и двигают ли персонажа D-pad / левый стик (это JoiPlay обрабатывает отдельно, не через keymap.json).
