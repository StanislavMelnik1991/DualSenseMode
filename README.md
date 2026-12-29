# DualSenseMode — поддержка DualSense для LonaRPG

Мод для **LonaRPG** (RPG Maker VX Ace, движок RGSS3), который учит игру видеть геймпад
**DualSense (PS5)** так же, как она видит его при запуске через Steam: нажатия доходят до игры
через её собственный геймпад-слой (`WolfPad`), без внешних эмуляторов вроде DS4Windows/Steam Input.

Статус: **базовый уровень + тачпад-как-мышь реализованы и проверены в игре** — мод грузится,
находит DualSense по HID, декодирует кнопки/стики и отдаёт их в `WolfPad`; по Bluetooth сам
переводит пад в расширенный режим (`0x31`) и умеет работать тачпадом как мышью (при включённом
в игре «Управлении мышью»). Вибрация отклонена (игра её не вызывает).

## Документы

| Файл | Что внутри |
|---|---|
| [docs/01-analysis.md](docs/01-analysis.md) | Анализ: как игра читает ввод, почему DualSense не виден, варианты решения, архитектура, риски, решения пользователя |
| [docs/02-plan.md](docs/02-plan.md) | План работ по фазам, статусы, критерии приёмки, структура репозитория |
| [docs/dualsense-protocol.md](docs/dualsense-protocol.md) | Формат HID-отчётов DualSense (проверено на живом устройстве) и таблица маппинга кнопок |
| [docs/joiplay-android.md](docs/joiplay-android.md) | Android/JoiPlay: почему мод там не работает (mkxp, Win32API-заглушка) и как устроен keymap.json |
| [docs/testing.md](docs/testing.md) | Результаты smoke-теста и чек-лист ручной проверки в игре |
| [mod/DualSenseMode/](mod/DualSenseMode/) | **Сам мод** (`_ModInfo.json`, `DualSenseMode.rb`, `src/*.rb`, README) |
| [docs/research/probe_dualsense.py](docs/research/probe_dualsense.py) | Скрипт-разведчик: XInput-слоты, HID-устройства Sony, чтение отчётов |
| [docs/research/capture-log.txt](docs/research/capture-log.txt) | Вывод разведчика (XInput 1167, HID-путь, сырые отчёты) |
| [docs/research/game-smoke-test.log](docs/research/game-smoke-test.log) | Лог мода из игры: загрузка, подключение DualSense, нажатия ○ и ✕ |

## Как продолжить на другой машине

1. `git clone https://github.com/StanislavMelnik1991/DualSenseMode.git`
2. Установить мод: скопировать `mod/DualSenseMode` в `<LonaRPG>/ModScripts/_Mods/DualSenseMode`,
   в `UserData/GameMods.ini` добавить `[DualSenseMode]` / `Banned = 0` / `LoadOrder = 2`
   (или включить в игровом меню модов).
3. Для отладки: в `config.ini` мода поставить `debug_log = true` и смотреть `DualSenseMode.log`.
4. Дальше по плану: ручной чек-лист из `docs/testing.md` (фаза 6), затем фаза 7
   (вибрация, тачпад-как-мышь — см. `docs/02-plan.md`).

## Кратко о решении

- Игра уже умеет геймпад: `Data/Scripts/Frames/RVscript/2000_GamePad.rb` (`WolfPad`) читает
  **только XInput** (`XINPUT1_3.dll`), а DualSense — HID-устройство, XInput-слота у него нет
  (`XInputGetState` возвращает 1167 на всех слотах).
- Мод переопределяет `WolfPad.get_state` и читает DualSense напрямую через HID
  (Win32API: SetupAPI + hid.dll + kernel32, overlapped-чтение раз в кадр), возвращая состояние
  в XInput-формате. Дальше работает всё родное: маппинг из игрового меню `[GamePad]`,
  PS-иконки (`GamePadUImode = PS`), индикатор геймпада на титуле, подсказки.
- Установка: папка мода в `ModScripts/_Mods/DualSenseMode/` + включение в `UserData/GameMods.ini`.

## Целевая игра

`D:\Games\LonaRPG` — LonaRPG `B.0.10.7.5.13` (RPG Maker VX Ace 1.02, RGSS301.dll, 32-бит).
