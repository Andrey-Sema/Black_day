# Проверка Windows-релиза: коммит, EXE, DLL и бой из ZIP

Проверка отвечает на один вопрос: собран ли этот ZIP из этого коммита и правда ли игра из
него считает бой на C++. Она ничего не публикует, не пушит и не меняет ветки.

- Сборка кандидата: [`tools/release/build_checked_windows.sh`](../../tools/release/build_checked_windows.sh)
- Проверка: [`tools/release/release_check.py`](../../tools/release/release_check.py)
  (только стандартная библиотека Python 3.10+, работает на Windows, Linux и в CI)
- Тесты: `python -m unittest discover -s tests/tools -p 'test_release*.py'`,
  `tools/run_tests.sh --filter=test_build_identity` и `--filter=test_sim_route`
- Workflow: [`windows-release-check.yml`](../../.github/workflows/windows-release-check.yml)
  (запуск вручную или push в ветку `qa/windows-release-check` / `release-check/**`)

## Как коммит попадает в файлы

| Файл | Где SHA | Кто пишет |
|---|---|---|
| `BlackDay.exe` | `data/build_stamp.json` во встроенном PCK: `{"blackday_build_commit": "<sha>"}` | `release_check.py stamp` перед экспортом; файл в `.gitignore` и живёт одну сборку |
| `libblackday.windows.template_release.x86_64.dll` | строка `blackday-build-commit:<sha>` и метод `NativeKernels.build_commit()` | `scons ... blackday_commit=<sha>` (без аргумента — пустая метка) |

Игра сама сообщает, что запущено: `BuildIdentity.commit()` (строка `commit=` в логе запуска,
`meta.build_commit` в отчёте стенда) и `BuildIdentity.native()` (`meta.native_library`:
путь и SHA-256 загруженной DLL, её метка и версии каждого класса — собранная и ожидаемая).
Разработческая сборка без метки сообщает `dev`, библиотеки из `bin/` — пустую метку.

## 1. Собрать кандидат (Linux или WSL)

Нужны Godot 4.7.2 с шаблоном `windows_release_x86_64.exe`, MinGW-w64 (posix), SCons, Go
1.26.8 и подмодуль `native/godot-cpp`.

```bash
git clone https://github.com/Andrey-Sema/Black_day.git && cd Black_day
git checkout <sha> && git submodule update --init native/godot-cpp
tools/release/build_checked_windows.sh "$(git rev-parse HEAD)" ../candidate
```

Скрипт отказывается работать на грязном checkout, не на этом SHA, с непустой папкой вывода
или с оставшейся меткой. Он собирает DLL из этих исходников с меткой (и проверяет флаги
детерминизма), экспортирует игру штатным `tools/release/build.sh windows`, сверяет, что в
сборку попала именно эта DLL, проверяет метки в EXE и DLL и пакует ZIP и
`windows-x64.json` штатным `windows_channel.py pack`. Результат:
`../candidate/release/BlackDay-<версия>-Windows-x64.zip`, `windows-x64.json`, `commit.txt`.
Единственный отслеживаемый файл, который меняется, — `bin/<Windows DLL>`: верните его
`git checkout bin/` или закоммитьте осознанно.

## 2. Проверить на Windows

Нужны Python 3.10+ и checkout того же коммита (оттуда берутся сценарий и сейв стенда
`tools/bench/`).

```powershell
python tools/release/release_check.py check `
  --zip ..\candidate\BlackDay-0.26.2-Windows-x64.zip `
  --manifest ..\candidate\windows-x64.json `
  --commit <sha> --out ..\release-check `
  --native defense --expect-cpp --old-dll ..\old.dll --dynamic-controls
```

Что делает:

1. ZIP: ровно три файла (`BlackDay.exe`, DLL, `BlackDayUpdater.exe`), без опасных путей;
   версия, размер и SHA-256 совпадают с манифестом.
2. Распаковывает ZIP и читает SHA из EXE и DLL: оба должны быть ровно `<sha>`.
3. Контроли, которые обязаны быть отклонены: та же DLL с меткой другого коммита, DLL без
   метки, EXE с меткой другого коммита и `--old-dll` (DLL из старых исходников, например
   из истории `bin/`).
4. Короткий штатный бой из распакованной папки: стенд `--bench` с копией сценария
   `raven_keep_day1.json` (окно 640×360, переход к тику 300, замер 15 с, выход сразу после
   окна боя). Профиль новый: `APPDATA`, `LOCALAPPDATA` и `XDG_*` указывают в
   `<out>/runs/profiles/release`, папка игрока не трогается (проверяется).
5. Отчёт игры должен подтвердить: release-сборка нужной версии, `commit` = `<sha>`, DLL
   загружена из папки с EXE, её SHA-256 совпадает с файлом из ZIP, метка = `<sha>`, версии
   всех классов (`NativeKernels`, `NativeTargets`, `NativeBattle`, `NativeSprites`,
   `NativeSiegeSession`) равны ожидаемым, ошибок скриптов в логе нет.
6. С `--dynamic-controls` тот же бой запускается ещё с чужой DLL и со старой: игра сама
   должна сообщить чужую метку или несовпадение версий.

`--native defense` включает C++-ядро обороны (`--experimental-native-defense`),
`assault` — штурма, `none` — без ядра. С `--expect-cpp` проверка падает, если хоть один
тик окна прошёл не на C++. Код выхода: 0 — всё прошло, 1 — есть провал, 2 — ошибка запуска
(например, непустая `--out`).

## Отчёт

`<out>/report.md` (и `report.json`; в GitHub — ещё Summary запуска):

- SHA коммита, SHA-256 и метки EXE и DLL, версии нативных классов (собрано / ожидается).
- **Тики на C++**: из счётчиков самого мира (`SimPathProbe`), а не из флага запуска:
  сколько тиков окна посчитано C++-ядром, путь (`cpp`, `mixed`, `gdscript`) и модули.
- **Откат**: пусто, если все тики на C++. Иначе причина — от игры (`SimRoute`: «not
  requested», «native library not loaded», «native owner version 21, the game expects 22»,
  «resumed at tick …», остановка ядра с его собственной причиной) или из фактов отчёта.
- Рендерер, GPU, FPS и время тика — для справки, без порогов.
- Таблица проверок с причиной каждого провала.

Логи и сырые отчёты стенда — в `<out>/runs/logs` и `<out>/runs/raw`.

## В GitHub Actions

`windows-release-check.yml`: задача на Ubuntu собирает кандидат этим же скриптом из коммита
запуска и берёт старую DLL из истории (до `SiegeSession.VERSION = 22`), задача на
`windows-latest` запускает проверку выше и выкладывает отчёт артефактом
`windows-release-check-report`. Права только на чтение; релиз и ветка `release/windows`
не трогаются.

## Ограничения

- Публикующий `windows-release.yml` пока собирает DLL без `blackday_commit`: такой ZIP
  проверка честно отклонит («без метки»). Чтобы проверять опубликованные сборки, этот
  workflow нужно перевести на `build_checked_windows.sh` (отдельное изменение; см. также
  черновой PR #281 с проверками в `build.sh`).
- Метка доказывает, из какого коммита собраны файлы, но не подпись: подделать её можно.
  Подделанную старую DLL ловит сравнение версий классов в работающей игре.
- Бой короткий (по умолчанию 15 с после тика 300), это проверка пути и связки файлов,
  а не замер производительности: для него — `docs/performance/WINDOWS_BENCH.md`.
- `tools/release/zip_check.ps1` ([ZIP_CHECK.md](ZIP_CHECK.md)) остаётся проверкой
  сохранения и загрузки; коммит он передаёт только как подпись.
