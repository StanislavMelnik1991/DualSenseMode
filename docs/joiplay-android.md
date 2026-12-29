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

### Скорректированная раскладка (`phone-joiplay-keymap-lonarpg.json`)

| DualSense | было | стало |
|---|---|---|
| ○ (97) | 32 D (S3) | **52 X** → B (отмена/меню, как `X_LINK` на ПК) |
| Select (109) | 111 Esc (дубль отмены) | **32 D** → S3 (девятый слот навыка) |
| PS (110) | — | **33 E** → S8 |
| тачпад (188) | — | **69 минус** → L (листать вниз) |
| (189) | — | **70 равно** → R (листать вверх) |

Остальные кнопки — как в оригинале (✕=Enter/C, □=A/S1, △=S/S2, L1=G/S5, R1=R/S9, L2=Q/S6,
R2=W/S7, L3=Ctrl, R3=Shift, Start=F/S4).
Итог: доступны движение, подтверждение/отмена/меню, все S1..S9, CTRL (стелс), SHIFT (бег),
L (листать вниз). Не закрыты: R (листать вверх), ALT (скрыть HUD), D2/D4/D6/D8 (в игре не используются).

## Ограничения JoiPlay (проверено на телефоне)

- **Правый стик не поддерживается** — JoiPlay его не маппит ни на что.
- **D-pad и левый стик жёстко привязаны к направлению** (стрелки) — переназначить их на отдельные
  действия нельзя (в `keymap.json` для них записи игнорируются).
- `keymap.json` описывает только кнопки (96..110, 188/189) — осей/крестовины в формате нет.
- Итого с DualSense в JoiPlay доступно 14 кнопок + движение; «лишние» действия (R, ALT) можно
  повесить только на экранные кнопки JoiPlay (`gamepad.json`, редактор геймпада в приложении).
- Если нужно больше кнопок с физического пада — это уже вне JoiPlay (системные ремапперы Android),
  мод тут помочь не может.

> Файл на телефоне: `<папка игры>/keymap.json` (в обеих копиях: `LonaRPG108340\LonaRPG108340\`
> и `LonaRPG_B0107513\`). Если файла нет — скопировать `docs/research/phone-joiplay-keymap-lonarpg.json`
> как `keymap.json`. Перед правкой лучше закрыть JoiPlay.
