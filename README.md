# DualSenseMode — поддержка DualSense для LonaRPG

Мод для **LonaRPG** (RPG Maker VX Ace, движок RGSS3), который учит игру видеть геймпад
**DualSense (PS5)** так же, как она видит его при запуске через Steam: нажатия доходят до игры
через её собственный геймпад-слой (`WolfPad`), без внешних эмуляторов вроде DS4Windows/Steam Input.

Статус: **этап 0 — анализ и план** (код мода ещё не написан).

## Документы

| Файл | Что внутри |
|---|---|
| [docs/01-analysis.md](docs/01-analysis.md) | Анализ: как игра читает ввод, почему DualSense не виден, варианты решения, архитектура, риски |
| [docs/02-plan.md](docs/02-plan.md) | План работ по фазам, критерии приёмки, структура репозитория, открытые вопросы |
| [docs/dualsense-protocol.md](docs/dualsense-protocol.md) | Формат HID-отчётов DualSense (проверено на живом устройстве) и таблица маппинга кнопок |
| [docs/research/probe_dualsense.py](docs/research/probe_dualsense.py) | Скрипт-разведчик: XInput-слоты, HID-устройства Sony, чтение отчётов |
| [docs/research/capture-log.txt](docs/research/capture-log.txt) | Фактический вывод разведчика на этом ПК |

## Кратко о решении

- Игра уже умеет геймпад: `Data/Scripts/Frames/RVscript/2000_GamePad.rb` (`WolfPad`) читает
  **только XInput** (`XINPUT1_3.dll`), а DualSense — HID-устройство, XInput-слота у него нет
  (`XInputGetState` возвращает 1167 на всех слотах).
- Мод переопределяет `WolfPad.get_state` и читает DualSense напрямую через HID
  (Win32API: SetupAPI + hid.dll + kernel32), возвращая состояние в XInput-формате.
  Дальше работает всё родное: маппинг из игрового меню `[GamePad]`, PS-иконки
  (`GamePadUImode = PS`), индикатор геймпада на титуле, подсказки.
- Установка: папка мода в `ModScripts/_Mods/DualSenseMode/` + включение в `UserData/GameMods.ini`.

## Целевая игра

`D:\Games\LonaRPG` — LonaRPG `B.0.10.7.5.13` (RPG Maker VX Ace 1.02, RGSS301.dll, 32-бит).
