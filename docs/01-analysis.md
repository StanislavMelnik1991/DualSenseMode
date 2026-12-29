# Анализ задачи: поддержка DualSense в LonaRPG

Дата: 2026-12-29. Объект: `D:\Games\LonaRPG` (LonaRPG `B.0.10.7.5.13`).
Цель: мод, добавляющий базовую поддержку DualSense — игра должна видеть нажатия кнопок так же,
как видит их при запуске через Steam.

---

## 1. Коротко (TL;DR)

1. LonaRPG — RPG Maker VX Ace (RGSS3, 32-бит), скрипты распакованы и грузятся из папок
   (`Data/Scripts/...`, `ModScripts/*.rb`, `ModScripts/_Mods/<мод>`). Моды подключаются последними,
   поэтому мод может переопределять классы/модули игры.
2. В игре **уже есть полноценный геймпад-слой** `WolfPad` (`Data/Scripts/Frames/RVscript/2000_GamePad.rb`),
   но он читает **только XInput** (`XINPUT1_3.dll`). Все сцены игры завязаны на `WolfPad.trigger?(:X_LINK)` /
   `WolfPad.trigger?(:Z_LINK)`, маппинг настраивается в игровом меню (`[GamePad]` в `UserData/GameLona.ini`),
   есть PS-иконки (`GamePadUImode = PS`) и туториал `Tutorial_GamePad`.
3. DualSense (VID `054C`, PID `0CE6`) — HID-устройство, XInput-слота у Windows для него нет:
   проверено — `XInputGetState` возвращает `1167` (`ERROR_DEVICE_NOT_CONNECTED`) на всех 4 слотах,
   пока DualSense подключён. Поэтому `WolfPad.plugged_in?` = false, все `WolfPad.trigger?` = false.
4. **Выбранное решение:** мод-шим для `WolfPad.get_state` — читать DualSense напрямую через HID
   (Win32API, без сторонних DLL и драйверов) и отдавать состояние в XInput-формате.
   Для игры это неотличимо от «Xbox-пада», т.е. ровно то, что даёт Steam Input с Xbox-шаблоном.
5. Протокол DualSense проверен на живом устройстве (Bluetooth, этот ПК): отчёты `id=0x01`, 78 байт,
   «simple»-раскладка (см. `docs/dualsense-protocol.md` и `docs/research/capture-log.txt`).

---

## 2. Игра и её загрузчик скриптов

| Факт | Где видно |
|---|---|
| Движок RGSS301, 32-бит (PE32 i386) | `Game.ini` (`Library=System\RGSS301.dll`), `file Game.exe` |
| Версия игры `B.0.10.7.5.13` | `Game.ini` → `Title` |
| Проект RPG Maker VX Ace 1.02 | `Game.rvproj2` |
| Скрипты распакованы (`COMPRESSED = 0`), грузятся из каталогов | `Data/Scripts/103_FileGetter.rb:96-121`, `UserData/GameLona.ini` → `[LonaRPG] COMPRESSED = 0` |
| Порядок загрузки: `Frames/Modules` → `Game_InterpreterModifies` → `Frames/*.rb` → `fqScripts` → `Editables` → `RVscript` → `ModScripts/*.rb` | `103_FileGetter.rb:97-121` |
| `ModScripts/500_Mod_loader.rb` подгружает включённые моды из `ModScripts/_Mods/` | `ModScripts/500_Mod_loader.rb`, `730_Mod_InGameUI_mod_manager.rb:70-80` |

**Формат мода** (см. `ModScripts/_Mods/Lona_Booba_Graphics/`, `ModScripts/_DEMO_*/`):

- папка `ModScripts/_Mods/<Имя>/` с `_ModInfo.json`:
  `id`, `version`, `name`, `description`, `texts`, `entry`, `preload`, `requires` (`{"LonaRPG": [">=", 0.990]}`),
  `before`, `thumbnail`;
- `entry` — файл, который выполняется при загрузке; если пуст — грузятся все `*.rb` в корне папки
  (`710_Mod_InGameUI_ClassMod.rb:97-108`);
- включение: `UserData/GameMods.ini` → `[<имя папки>]` `Banned = 0`, `LoadOrder = N`
  (`730_..._mod_manager.rb:21-38`, `199-217`), либо встроенное меню модов в игре;
- подгрузка доп. файлов — `load_script($mod_manager.get_resource("<id>", "<относительный путь>"))`
  (так делают `_DEMO_2_ImportNewShit/loader.rb`, `_DEMO_7_TileMapHack/Loader.rb`);
- локализация текстов мода — `$game_text["<id>:<файл>:<ключ>"]`.

Вывод: мод грузится **после** всех скриптов игры, включая `2000_GamePad.rb`, `3000_InputMenu.rb`,
`4000_Mouse_Support.rb` → monkey-patch `WolfPad` безопасен и не требует правки файлов игры.

---

## 3. Как игра читает ввод

### 3.1 Клавиатура и мышь

- `Data/Scripts/Frames/RVscript/1000_Hime_AllKey.rb` — модуль `Input` (Hime AllKey):
  `GetKeyboardState` (`:256`), массивы `@pressed/@triggered/@released/@repeated[256]`,
  `Input.update` раз в кадр (`:289`), `Input.press?/trigger?/repeat?` по символам через
  `Input::SYM_KEYS` (3 слота на символ, значения — виртуальные коды клавиш из `Input::KEYMAP`).
  Привязки берутся из `UserData/GameLona.ini` → `[Keyboard]` (`<СИМВОЛ>_0..2`).
- `4000_Mouse_Support.rb:279+` — надстройка: `Input.update` вызывает `old_update`, затем `MouseUpdate`
  (колесо мыши через `System/LonaMouseWheel.dll`), `UpdatelastDirRecord`, `UpdateDoubleTap`;
  добавляет `:MLB/:MRB/:MZ_LINK/:MM_LINK/:MX_LINK`, `:WheelU/:WheelD`.

### 3.2 Геймпад: `WolfPad`

`Data/Scripts/Frames/RVscript/2000_GamePad.rb` — Gamepad Extender v1.1 (Lone Wolf), доработан под игру:

- XInput через Win32API: `XInputGetState` / `XInputSetState` из `XINPUT1_3` (фолбэк `XINPUT9_1_0`) — строки `494-497`;
- `PadConfig::CONTROLLERS = 1` (один пад);
- `WolfPad.update` (`149-166`): для каждого пада `input = get_state(pad_index)`, где
  `get_state` (`513-517`) вызывает `XInputGetState(pad_index, state)` и распаковывает
  `state.unpack("LSCCssss")` → `[packet, buttons(16 бит), leftTrigger, rightTrigger, thumbLX, thumbLY, thumbRX, thumbRY]`;
- если `packet` не изменился — пересчитываются только счётчики удержания (`set_holds`), состояние не трогается;
- `@buttons = (buttons | 0x10000).to_s(2)` → биты раскладываются в 26 слотов `@holds[pad, 0..25]`
  (`set_holds`, `518-532`):

| слот | что | слот | что |
|---|---|---|---|
| 0 | Y | 13 | D-pad LEFT |
| 1 | X | 14 | D-pad DOWN |
| 2 | B | 15 | D-pad UP |
| 3 | A | 16 | LT (>= 0.5) |
| 4, 5 | (не используются) | 17 | RT (>= 0.5) |
| 6 | RB | 18..21 | левый стик: вправо/влево/вниз/вверх (>= 0.5) |
| 7 | LB | 22..25 | правый стик: вправо/влево/вниз/вверх |
| 8 | R3 (нажатие правого стика) | | |
| 9 | L3 (нажатие левого стика) | | |
| 10 | Back / Select | | |
| 11 | Start | | |
| 12 | D-pad RIGHT | | |

- `WolfPad.press?/trigger?/repeat?` читают `@holds` (trigger — `holds == 1`, repeat — `1` или `>30 && %5==0`);
  `plugged_in?` — `@packet[pad] > 0` (`312-314`);
- мёртвая зона стиков: `PadConfig.deadzone` = `0.7` (доля полной шкалы, `108-110`), направление стика
  считается нажатым при `|ось| >= 0.5` уже **после** этой зоны (`constrain_axis`, `321-324`; `set_holds`, `524-531`).
  То есть движение левым стиком начинается примерно с 70 % отклонения — это штатное поведение игры
  (одинаково для Xbox-пада), мод его не меняет, но может переопределить `PadConfig.deadzone` по желанию;
- `module Input` (`535-592`) OR-ит клавиатуру и `WolfPad`: `press?(sym)` → если символ есть в `WolfPad.keys`,
  проверяет и `WolfPad`, и клавиатуру; `Input.dir4/dir8` → `[WolfPad.dir4, vxa_dir4].max`;
- **маппинг геймпада настраивается в игре**: `3000_InputMenu.rb` — `@gamepadList` (`73-110`, дефолты
  «Xbox-раскладка → слот»), `load_gamepad_settings` (`479-496`) читает `UserData/GameLona.ini` → `[GamePad]`
  и пишет в `WolfPad.keys[символ] = номер_слота`; `WolfPad.keys`/`WolfPad.holds` открыты наружу (`708-723`).
  Это значит: **мод не должен заниматься привязками** — он лишь отдаёт физические кнопки в стандартные
  XInput-слоты, а игра сама раскладывает их по действиям через свой профиль.

### 3.3 Как игра использует геймпад

Геймпад в игре — «гражданин первого класса»:

- почти каждая сцена: `if Input.trigger?(:B) || WolfPad.trigger?(:X_LINK)` (отмена/меню),
  `if Input.trigger?(:C) || WolfPad.trigger?(:Z_LINK)` (подтвердить/взаимодействие) —
  `120_Scene_MapTitle.rb:378-385`, `110_Scene_File.rb:147-148`, `170_menu_base.rb:139-141` и др.;
- титульный экран показывает иконку геймпада при `WolfPad.plugged_in?` (`120_Scene_MapTitle.rb:379`);
- `Data/Scripts/Editables/122_Scene_TitleOption.rb:74` — опция `GamePadUImode` (`PS`/`XB`/`ND`/`KB`),
  в `GameLona.ini` уже `PS`; `3000_InputMenu.rb:279-325` — PS-глифы (`▲ ■ ● Ⅹ`, `L1/R1/L2/R2`);
- встроенный туториал по геймпаду: `Text/RUS/mail/Tutorial.txt:109-140` (`Tutorial_GamePad`).

Текущий профиль пользователя (`UserData/GameLona.ini` → `[GamePad]`):

| символ игры | слот WolfPad | физическая кнопка Xbox-раскладки | действие |
|---|---|---|---|
| `UP/DOWN/LEFT/RIGHT` | 21/20/19/18 | левый стик вверх/вниз/влево/вправо | движение |
| `C`, `Z_LINK` | 3 (A) | Cross/✕ | взаимодействие, подтвердить |
| `B`, `X_LINK` | 10 (Back) / 2 (B) | Create / Circle/○ | меню, отмена |
| `CTRL` | 7 (LB) | L1 | стелс/обзор/ускорение текста |
| `SHIFT` | 17 (RT) | R2 | бег |
| `ALT` | 16 (LT) | L2 | — |
| `S1..S3` | 1, 0, 2 | Square, Triangle, Circle | навыки |
| `S4` | 11 (Start) | Options | навык/экипировка с земли |
| `S5..S8` | 24, 23, 22, 25 | правый стик вниз/влево/вправо/вверх | навыки |
| `S9` | 6 (RB) | R1 | доп. клавиша навыка |
| `L`, `R` | 9, 8 | L3, R3 | листать |
| `D2/D4/D6/D8` | 14/13/12/15 | D-pad | доп. управление/скролл |
| `UI_Sort`, `UI_DeleteItem` | 3, 6 | A, RB | сортировка, удаление в хранилище |

---

## 4. Почему DualSense не виден

- XInput API обслуживает только устройства, зарегистрированные как XInput-совместимые (Xbox 360/One/Series).
  DualSense/DS4 — HID/DirectInput-устройства (`VID 054C`), Windows не создаёт для них XInput-слот.
- Проверено на этом ПК (`docs/research/capture-log.txt`, DualSense подключён по Bluetooth):

```
== XInput ==
  slot 0: ret=1167 (ERROR_DEVICE_NOT_CONNECTED) packet=0 buttons=0x0000
  slot 1..3: ret=1167
== HID (Sony VID 054C) ==
  path   : \\?\hid#{00001124-...}_vid&0002054c_pid&0ce6#c&294bcbcb&2&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}
  vid=0x054c pid=0x0ce6 product='DualSense Wireless Controller'
  inputReportLen=78 outputReportLen=547 usagePage=0x01 usage=0x05
== input reports ==
  len=78 id=0x01 : 01 55 7a 7d 84 08 00 0c 00 00 00 01 00 c1 ae fd
```

→ В игре `WolfPad.plugged_in? == false`, `@holds` пуст, ни один `WolfPad.trigger?` не срабатывает.

---

## 5. Что значит «как при запуске через Steam»

Steam Input для игр без нативной поддержки DualSense делает одно из двух:

1. **Xbox-шаблон** — создаёт виртуальный XInput-пад (через ViGEmBus), игра видит его как Xbox-контроллер
   (`XInputGetState` возвращает 0, `packet > 0`);
2. **Клавиатурно-мышиный шаблон** (по умолчанию для non-Steam игр) — превращает DualSense в
   WASD + мышь + несколько клавиш; игра видит синтетические клавиатурные события через `GetKeyboardState`.

Для LonaRPG осмысленный и полноценный вариант — **(1)**: игра нативно работает с XInput-падом
(маппинг, PS-иконки, подсказки, туториал), а вариант (2) теряет геймпад-функции и зависит от фокуса окна.
Поэтому «как через Steam» в этой задаче = «состояние DualSense доходит до `WolfPad` в XInput-виде».
Вариант (2) имеет смысл только как резервный режим в конфиге (см. §6, вариант B).

---

## 6. Варианты решения

| # | Подход | Плюсы | Минусы | Вердикт |
|---|---|---|---|---|
| **A** | **Мод-шим `WolfPad.get_state`: читать DualSense по HID и отдавать XInput-состояние** | Без внешних драйверов и DLL; работает весь нативный функционал (маппинг из меню, PS-глифы, `plugged_in?`, туториал); не зависит от фокуса окна; ничего не инжектится в чужие процессы; только `ModScripts/_Mods` | Нужен свой HID-слой на Ruby/Win32API (~300–400 строк); вибрация/адаптивные триггеры — отдельной задачей | **Выбран** |
| B | Мод: читать DualSense и эмулировать клавиатуру (`SendInput`/`keybd_event`) | Не зависит от `WolfPad` и `[GamePad]`; ведёт себя как Steam-шаблон WASD | Только клавиатурные привязки; нет геймпад-иконок/подсказок; зависит от фокуса окна; риск конфликтов с реальной клавиатурой | Резервный режим в конфиге (`mode = keyboard`) |
| C | Внешний слой: DS4Windows / Steam Input (виртуальный Xbox-пад через ViGEmBus) | Работает уже сейчас, ничего не кодить | Это не мод: нужен сторонний софт/драйвер, настройка на каждый запуск, двойной ввод при ошибке | Эталон для сравнения при тестировании и «план Б» для пользователей |
| D | Патч `RGSS301.dll` / инжект своей DLL в процесс игры | Полный контроль | Хрупко, ломается при обновлении игры, антивирусы, лишняя сложность | Отклонён |

---

## 7. Архитектура выбранного решения (вариант A)

### 7.1 Точка встраивания

```
Input.update (4000_Mouse_Support.rb)
  └─ old_update (2000_GamePad.rb)
       ├─ WolfPad.update ──► get_state(0) ──► XInputGetState   ◄── ПЕРЕОПРЕДЕЛЯЕТ МОД
       │                      └─ @packet/@buttons/@holds/@triggers/@lstick/@rstick
       └─ vxa_update (1000_Hime_AllKey.rb) — GetKeyboardState
```

Мод подменяет `WolfPad.get_state(pad_index)` (метод модуля, вызывается из `WolfPad.update`):

```ruby
module WolfPad
  class << self
    alias_method :xinput_get_state, :get_state
    def get_state(pad_index)
      # 1) если подключён DualSense (и режим позволяет) — вернуть состояние из HID-отчёта
      # 2) иначе — xinput_get_state(pad_index)  (поведение игры не меняется)
    end
  end
end
```

Возвращаемый массив — тот же, что даёт `unpack("LSCCssss")`:
`[packet, buttons16, left_trigger(0..255), right_trigger(0..255), thumbLX, thumbLY, thumbRX, thumbRY]`.
`packet` обязан меняться при каждом новом отчёте (иначе `WolfPad.update` пропустит пересчёт holds).
Всё остальное (`@holds`, trigger/repeat, `plugged_in?`, `Input.dir4/dir8`, `[GamePad]`-маппинг,
PS-глифы) продолжает работать без изменений.

### 7.2 HID-слой (Ruby + Win32API, RGSS3)

Функции (все — системные, x86-версии есть в Windows):

- поиск устройства: `hid.dll!HidD_GetHidGuid` → `setupapi!SetupDiGetClassDevsW(HidGuid, PRESENT|DEVICEINTERFACE)`
  → `SetupDiEnumDeviceInterfaces` → `SetupDiGetDeviceInterfaceDetailW` (путь вида
  `\\?\hid#...#{4d1e55b2-f16f-11cf-88cb-001111000030}`) → `CreateFileW` → `HidD_GetAttributes`
  (фильтр `VID 0x054C`, `PID 0x0CE6`; запас — `0x0DF2` DualSense Edge, `0x05C4/0x09CC` DS4);
- определение буфера: `HidD_GetPreparsedData` + `HidP_GetCaps` → `InputReportByteLength`;
- чтение без блокировки кадра: `CreateFileW(..., FILE_FLAG_OVERLAPPED)`, один висящий `ReadFile` с
  `OVERLAPPED` + событие; каждый кадр `GetOverlappedResult(bWait = FALSE)`; при завершении — разбор
  отчёта, немедленный перезапуск `ReadFile`. (RGSS3 не имеет надёжных фоновых потоков, а блокирующий
  `ReadFile` заморозил бы игру.)
- защита от «залипания» и потери нажатий: за кадр вычерпываются все готовые отчёты, в игру уходит
  последний; при отсутствии новых отчётов — последнее известное состояние;
- переподключение: при ошибке чтения/`ERROR_DEVICE_NOT_CONNECTED` — закрыть хэндл, пробовать
  переоткрыть раз в N кадров, в это время работать как обычно (фолбэк на XInput);
- `FILE_SHARE_READ|FILE_SHARE_WRITE` при открытии, чтобы не мешать Steam/DS4Windows/системе.

Запасной вариант, если Ruby/Win32API упрётся в ограничения: вендорить `hidapi.dll` (x86, ~100 КБ,
`hid_open_path`/`hid_read_timeout(…, 0)`), вызывать через `Win32API`. Компилятора C в системе нет
(`gcc/cl/clang` отсутствуют, .NET SDK нет) — поэтому основной путь без сборки.

### 7.3 Парсер отчётов DualSense

Раскладка зависит от `(report_id, length)`, поэтому парсер ветвится, а не хардкодит одну схему:

| источник | id | длина | раскладка payload |
|---|---|---|---|
| BT, «simple» (проверено на этом ПК) | `0x01` | 78 | `[0..3]` LX/LY/RX/RY, `[4]` face+hat, `[5]` L1/R1/L2/R2/Create/Options/L3/R3, `[6]` PS/touchpad + счётчик, `[7]` L2, `[8]` R2 |
| USB, extended | `0x01` | 64 | `[0..3]` стики, `[4]` L2, `[5]` R2, `[6]` счётчик, `[7]` face+hat, `[8]` плечи/служебные, `[9]` PS/touchpad/mute |
| BT, extended | `0x31` | 78 | payload со смещения 2 (байт 1 — `0x01`), далее как USB extended |

Биты (подтверждено по факту и сверено с `SDL_hidapi_ps5.c`):
`[4]` старший ниббл: `0x1` □, `0x2` ✕, `0x4` ○, `0x8` △; младший ниббл — hat: `0`=вверх … `7`=влево-вверх, `8`=нейтраль.
`[5]`: `0x01` L1, `0x02` R1, `0x04` L2, `0x08` R2, `0x10` Create, `0x20` Options, `0x40` L3, `0x80` R3.
`[6]`: `0x01` PS, `0x02` тачпад.
Стики — 0..255 (центр ≈ `0x80`), LY растёт вниз (как у XInput `sThumbLY`: +32767 вверх, поэтому
`thumbLY = (0x80 - LY) * 256`), триггеры — 0..255.

Подробности и сырые дампы — `docs/dualsense-protocol.md`.

### 7.4 Маппинг DualSense → XInput (дефолт, «Xbox-раскладка»)

| DualSense | XInput | слот WolfPad |
|---|---|---|
| ✕ Cross | A (`0x1000`) | 3 |
| ○ Circle | B (`0x2000`) | 2 |
| □ Square | X (`0x4000`) | 1 |
| △ Triangle | Y (`0x8000`) | 0 |
| D-pad | D-pad (`0x0001..0x0008`) | 15/14/13/12 |
| левый стик | sThumbLX/LY | 18..21 |
| правый стик | sThumbRX/RY | 22..25 |
| L1 / R1 | LB (`0x0100`) / RB (`0x0200`) | 7 / 6 |
| L2 / R2 | LT / RT (аналог 0..255, порог 0.5) | 16 / 17 |
| L3 / R3 | `0x0040` / `0x0080` | 9 / 8 |
| Create | Back (`0x0020`) | 10 |
| Options | Start (`0x0010`) | 11 |
| PS, тачпад | по умолчанию не мапятся (опционально: тачпад → Back, PS → Start) | — |

Мэппинг «физическая кнопка → XInput-бит» можно переопределять в `config.ini` мода
(например, поменять ✕/○ для японской раскладки, назначить тачпад/PS).

### 7.5 Конфигурация мода (`ModScripts/_Mods/DualSenseMode/config.ini`)

| ключ | по умолчанию | смысл |
|---|---|---|
| `enabled` | `true` | выключить мод без удаления |
| `mode` | `auto` | `auto` — DualSense, но уступить реальному XInput-паду; `dualsense` — всегда HID; `xinput` — только родной XInput; `keyboard` — резервная инъекция клавиш |
| `deadzone` | не задан (у игры `PadConfig.deadzone = 0.7`) | если задан — мод переопределяет `PadConfig.deadzone` (доля полной шкалы стика, 0..1); `0.7` у игры означает, что движение начинается только при отклонении стика на ~70 % |
| `trigger_threshold` | `0.5` | порог цифрового срабатывания L2/R2 |
| `swap_face` | `false` | поменять местами ✕ и ○ |
| `touchpad_as` | `none` | `none`/`back`/`start`/`a`/`b` |
| `ps_as` | `none` | то же для кнопки PS |
| `debug_log` | `false` | писать в `DualSenseMode.log` состояние/события |

### 7.6 Плановая структура мода (появится на фазе 2)

```
ModScripts/_Mods/DualSenseMode/
├─ _ModInfo.json            # id: "dualsensemode", entry: "DualSenseMode.rb"
├─ DualSenseMode.rb         # entry: подключает src/*.rb, ставит шим WolfPad
├─ src/config.rb            # чтение config.ini
├─ src/hid_device.rb        # SetupAPI/hid.dll/kernel32: поиск, открытие, overlapped-чтение
├─ src/dualsense_report.rb  # парсер отчётов → нормализованное состояние
├─ src/xinput_bridge.rb     # состояние → массив "LSCCssss" для WolfPad.get_state
├─ src/input_hook.rb        # monkey-patch WolfPad, hot-plug, фолбэк на XInput
├─ config.ini               # создаётся при первом запуске
└─ Text/RUS/…, Text/ENG/…   # описание мода/локализация
```

---

## 8. Ограничения и риски

| Риск | Следствие | Мера |
|---|---|---|
| 32-битный процесс игры | 32-битные адреса/структуры, любые DLL только x86 | Win32API + `DL` (есть в RGSS3), никаких внешних DLL на базовом уровне |
| RGSS3 (Ruby 1.9.2) без нормальной многопоточности | блокирующий `ReadFile` заморозит кадр | overlapped I/O + опрос раз в кадр |
| Строки в Win32API | wide-API (`CreateFileW`) ждёт UTF-16LE | пути передавать строками с `encode("UTF-16LE")` |
| Одновременный доступ к HID | DS4Windows/Steam Input/HidHide могут скрыть или занять устройство | `FILE_SHARE_READ\|FILE_SHARE_WRITE`; в `mode=auto` уступать реальному XInput-паду; документировать «не запускать эмуляторы вместе с модом» |
| Сон/отключение пада | ошибки чтения, зависший хэндл | переоткрытие по таймеру, фолбэк на XInput, без исключений наружу |
| `packet` не меняется | `WolfPad.update` не пересчитывает holds | инкрементировать `packet` на каждый новый отчёт |
| Двойной ввод (реальный XInput-пад + DualSense) | «камера/персонаж дёргаются» | `mode=auto`: приоритет XInput |
| Вибрация (`XInputSetState`) | уйдёт в пустоту | базовая задача — не вибрация; опциональная фаза 7 (HID output report 0x02/0x31 + CRC32 для BT) |
| Антивирус/защита | Win32API-вызовы HID — обычная практика, но не подписанный бинарник | нет исполняемых файлов, только `.rb` + конфиг |
| Обновление игры | пути/классы могут поменяться | мод не трогает файлы игры; версия в `_ModInfo.json.requires` |

---

## 9. Критерии успеха базового уровня

1. С установленным модом и подключённым DualSense (Bluetooth **и** USB) игра:
   - показывает индикатор геймпада на титуле (`WolfPad.plugged_in? == true`);
   - реагирует на нажатия по текущему профилю `[GamePad]`: движение левым стиком/D-pad, ✕ —
     подтвердить/взаимодействие, ○/Create — отмена/меню, L1 — стелс/обзор, R2 — бег, кнопки навыков;
   - работает в меню, на карте, в бою, в инвентаре/хранилище;
   - отображает PS-глифы (`GamePadUImode = PS`).
2. Без DualSense (или с выключенным модом) поведение игры не меняется.
3. Отключение/включение пада на лету: мод не падает, откатывается на XInput, после переподключения
   подхватывает DualSense.
4. Задержка не больше кадра игры (16.7 мс) + транспорт; после отпускания кнопки «не залипают».
5. Мод не требует установки драйверов/сторонних программ и не изменяет файлы игры.

---

## 10. Решения пользователя (приняты)

1. Подход подтверждён: мод-шим `WolfPad.get_state` через HID (вариант A).
2. Вибрация: «если получится на какие-то игровые события — будет неплохо». Отложено в фазу 7
   (см. §11.2 — в игре сейчас нет ни одного вызова вибрации).
3. Кнопка PS и нажатие тачпада — назначить: по умолчанию `ps_as = start` (Options → Start),
   `touchpad_as = back` (тачпад → Back), меняется в `config.ini`.
4. В идеале — сенсор тачпада как мышь (прицеливание/движение) при включённом в игре режиме мыши
   (`MouseEnable`). Отложено в фазу 7 (см. §11.1): нужны координаты тачпада из расширенных отчётов.
5. Публикация: пушить в `origin` (github.com/StanislavMelnik1991/DualSenseMode) — да.

Статус: фазы 0–4 реализованы, smoke-тест в игре пройден (`docs/testing.md`).

---

## 11. Дополнительные находки (для фазы 7)

### 11.1 Режим мыши в игре и «тачпад как мышь»

- В игре есть отдельная опция `MouseEnable` (`$LonaINI["LonaRPG"]["MouseEnable"]`,
  `122_Scene_TitleOption.rb:180-186` → `Mouse.enable` / `Mouse.disable`).
- `module Mouse` (`4000_Mouse_Support.rb`) читает **реальный курсор** (`GetCursorPos`), пересчитывает
  его в координаты игры (`@m_x/@m_y`), умеет `pos?`, `within?`, `GetDirection` (направление от центра
  экрана, мёртвая зона 32×32), `GetScreenEdge`, авто-`idle` через 360 кадров без движения.
- Мышь используется для: наведения в меню и клика по пунктам (`Window_ChoiceList#update_mouse_option_window`,
  `Scene_File#mouse_input`, `Window_TradeStorageLeft#mouse_input`), движения/прицеливания
  (`140_Old_MovementSystem.rb`: `mouse_moveTrace`, `check_mouseDIR_input`, `check_mouseDIR`,
  `KeyboardMouseDir4`, `TriggerMouseDir4?` по правой кнопке `:MRB`).
- **Вывод:** «тачпад как мышь» не требует интеграции с внутренними классами игры — достаточно,
  чтобы тачпад двигал системный курсор (относительные `SendInput`/`mouse_event` с `MOUSEEVENTF_MOVE`)
  и клик тачпада нажимал левую кнопку мыши (`MZ_LINK` = подтверждение в UI, `MLB` = действие).
  Тогда игра сама подхватит движение курсора своим `Mouse`-слоем (при `MouseEnable = ON`).
- **Реализовано и проверено в игре (2026-12-29):**
  - в BT-«simple» отчёте (78 байт, `id=0x01`) координат тачпада нет: по записи 57 000 отчётов
    хвост отчёта статичен и на палец на панели не реагирует (`docs/research/touchpad-capture.txt`);
  - мод переводит пад в расширенный режим: output report `0x31` (78 байт, `31 00 10` + нулевые
    эффекты + CRC32 по `0xA2 || data[0..73]` в конце) через `WriteFile` — как SDL/DS4Windows.
    После этого пад шлёт отчёты `0x31` (~670/с) с сенсорами и тачпадом (проверено в игре:
    `BT enhanced mode requested`, `layout=bt_ext`);
  - поля тачпада в расширенном payload (смещение payload 2 у `0x31`): counter1 `p32`,
    данные `p33..p35`, counter2 `p36`, данные `p37..p39`; `down = (counter & 0x80) == 0`;
    x = `d0 | ((d1 & 0x0F) << 8)`, y = `(d1 >> 4) | (d2 << 4)` (12 бит, 0..1919 / 0..1079);
  - «мышь»: относительное движение курсора через `user32!mouse_event(MOUSEEVENTF_MOVE)`
    (масштаб ширина_экрана/1920 × `touchpad_sensitivity`), клик тачпада → ЛКМ
    (`LEFTDOWN/LEFTUP`) вместо маппинга `touchpad_as`;
  - работает только при включённом в игре режиме мыши (`MouseEnable = ON`, настройки →
    «Управление мышью»): игра сама читает курсор (`4000_Mouse_Support.rb`) для наведения в меню
    и направления движения/прицеливания (`Mouse.GetDirection`). Пока режим выключен, мод пишет
    в лог `touchpad_mouse: waiting for in-game mouse mode` и клик работает как `touchpad_as`;
  - проверено пользователем: после включения «Управление мышью» в настройках игры тачпад
    двигает курсор и кликает.
- Флаг в конфиге: `touchpad_mouse = off|on` (по умолчанию `off`), `touchpad_sensitivity = 1.0`.

### 11.2 Вибрация — отклонено

Решение пользователя (2026-12-29): вибрацию не делать, раз игра сама её не вызывает. Этап пропущен.

- В игре **нет ни одного вызова** `WolfPad.vibrate` / `set_motors`: `PadConfig.enable_vibration`
  по умолчанию `false`, и игровые скрипты вибрацию не запрашивают (проверено grep по `Data/`).
  То есть «вибрация на игровые события» = сначала найти события в игре (получение урона, атака,
  использование навыка, критический удар и т.п.) и вызвать из них вибрацию.
- Технически вывод на DualSense: HID output report `0x02` (USB) / `0x31` (BT, с CRC32) с байтами
  моторов (right/left) и флагами; для BT нужен CRC32 (реализуется на Ruby, ~20 строк).
- План: перехват `WolfPad.set_motors` (или собственный `vibrate`) + хук на 2–3 игровых события
  (например, `Game_Actor#item_apply`/`Game_Battler#on_damage`-подобные методы из скриптов игры),
  с настраиваемой силой и длительностью. Оценка: +0.5–1 день, после базового уровня.

