# Black Day 0.12.0

## Сборки

Для упаковки нужны Godot 4.7.2 и официальные шаблоны этой версии.

| Команда | Файл |
|---|---|
| `tools/release/build.sh windows` | `BlackDay.exe` и `libblackday.windows.template_release.x86_64.dll`, Windows x86-64 |
| `tools/release/build.sh linux` | `BlackDay.x86_64` и `libblackday.linux.template_release.x86_64.so`, Linux x86-64 |
| `tools/release/build.sh android-preview` | `BlackDay-preview.apk`, Android ARM64, отладочная сборка с отладочной подписью |
| `tools/release/build.sh android-apk` | `BlackDay.apk`, Android ARM64, релизная сборка для замеров на телефоне ([почему](../performance/ANDROID_RELEASE.md)) |
| `tools/release/build.sh android-store` | `BlackDay.aab`, Android ARM64 для магазина |

По умолчанию файлы и контрольные суммы пишутся в `export/0.12.0/`.
`GODOT` задаёт путь к редактору, `BLACK_DAY_OUTPUT` задаёт каталог.
Библиотека C++-ядер (`bin/`, `docs/CPP_MODULES.md`) лежит рядом с исполняемым файлом и
входит в сборку и в депо Steam: без неё игра работает, но медленнее. Перед сборкой
обновите библиотеки: `tools/build_native.sh` (Windows собирается из Linux через MinGW-w64)
или `native\build_windows.bat` на Windows. Для Windows экспорт пишет в `BlackDay.exe`
иконку проекта и сведения о программе (`application/modify_resources`), версия берётся из
`application/config/version`.
Проверка Windows-кандидата (коммит в EXE и DLL, бой из ZIP на отдельном профиле, тики
на C++): [WINDOWS_RELEASE_CHECK.md](WINDOWS_RELEASE_CHECK.md).
Для APK нужно настроить JDK, Android SDK и отладочный ключ в редакторе Godot.
Для AAB дополнительно нужны установленный Android build template и закрытый
ключ загрузки. Godot читает его путь, псевдоним и пароль из
`GODOT_ANDROID_KEYSTORE_RELEASE_PATH`,
`GODOT_ANDROID_KEYSTORE_RELEASE_USER` и
`GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`. Храните их в хранилище секретов
сборки. Android-версия рассчитана на разовую покупку, без покупки золота или
боеприпасов внутри игры.

## Проверка состава Windows-сборки

Если готовая DLL уже находится в чистом проверенном коммите, подготовьте
пакет в новом каталоге вне исходников:

```sh
BLACK_DAY_EXPECT_COMMIT="$(git rev-parse HEAD)" \
BLACK_DAY_REQUIRE_NATIVE=1 BLACK_DAY_OUTPUT=/tmp/BlackDay-verified \
  tools/release/build.sh windows
```

Скрипт сверяет SHA и чистоту исходников, не использует старые файлы в папке
вывода, требует Windows Release DLL и проверяет байты после экспорта.
`BlackDay.build.txt` сохраняет ревизию и версию движка. Опубликованный канал
использует свой отдельный путь: сначала пересобирает DLL из того же коммита,
а при экспорте требует совпадения с ней. Проверка состава не подтверждает,
что конкретная осада допустится в C++; для этого нужны игровые тесты и фактические
`cpp_ticks` в отчёте. Регрессии guard: `bash tests/tools/test_release_build.sh`.

## Steam и облако

[Черновик страницы магазина](STEAM.md) содержит русское и английское описание.
Создайте приложение Steamworks и загрузите отдельные Windows и Linux депо.
Для достижений установите совместимое с Godot 4.7 расширение GodotSteam и добавьте
в Steamworks восемь API ID из `data/achievements.json`. Игра использует необязательный
singleton `Steam` при запуске клиентом с `SteamAppId` или при экспорте с
признаком `steam`. До входа в Steam достижения хранятся в локальном профиле.

В Steam Auto-Cloud используйте Windows-корень `WinAppDataRoaming` с подкаталогом
`Godot/app_userdata/Black Day`. Для Linux настройте переопределение корня
`LinuxHome` с подкаталогом `.local/share/godot/app_userdata/Black Day`.
Создайте по правилу на `black-day-profile-*.json`, `siege-checkpoint.json`
и `achievements.json`. Отдельно проверьте создание профиля и достижения на
Windows, загрузку тех же данных на Linux и обратную синхронизацию. Журналы,
экспортированные повторы и баг-репорты остаются локальными.

## Выпуск и патчи

1. После приёмки соберите релиз из ветки `release/0.12` и пометьте утверждённый
   коммит тегом `v0.12.0`. Ручной workflow **Package PC builds** сохраняет PC-сборки
   как артефакты GitHub Actions.
2. В Steam загрузите их сначала в закрытую ветку. Проверьте первую осаду,
   открытие карты, язык, экспорт отчёта, достижение и переход профиля между ОС.
3. Перед обновлением прогоните тесты из `tests/sim/test_story.gd` и
   `tests/sim/test_campaign.gd`. Проверьте контрольные точки предыдущего выпуска
   вручную на обеих ОС. При изменении схемы добавляйте миграцию и тест чтения
   старого файла. Храните предыдущую сборку для отката закрытой ветки.
4. Обновляйте [журнал изменений](CHANGELOG.md) с каждым тегом.
   Публичная ветка Early Access переключается после проверки закрытой ветки.
   Режим штурма можно вынести в отдельное обновление после первого ПК-релиза.
5. До Android-публикации проверьте ARM64 APK на телефоне среднего класса.
   Пройдите осаду при масштабе 85% и 130%, выделите отряд, задайте строй,
   проверьте паузу и измерьте FPS во время массового боя. Для магазина
   используется подписанный AAB.

Для публичного выпуска нужны доступы к Steamworks и Google Play Console,
производственный ключ Android, плейтест и проверка устройств.
