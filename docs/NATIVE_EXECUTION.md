# Нативные режимы Black Day: локальный пилот

## Что меняется

- Android `arm64-v8a`: существующие C++-ядра и отрисовка, debug/release из одного дерева,
  NDK 28.1.13356709 и тот же godot-cpp, что на ПК. Обязательная проверка ELF перед экспортом.
- `TargetMirror`: один кэш на мир. C++ SoA хранит X/Y, радиус, высоту, команду, ID, флаги и
  индекс ячейки. Изменения жизненного цикла передаются пачкой перед следующим запросом;
  обычный шаг уже зарегистрированного бойца обновляет только позицию. Игровой мир
  остаётся владельцем данных, рендер в зеркало не мигрирует.
- `NativeTargets`: только существующий поиск по пространственной сетке. Сохранены момент
  поиска, расстояние между телами, приоритет диверсанта и развязка по ID. Поиск по отряду
  и проверка осадной геометрии остаются в GDScript: если лучший геометрический кандидат
  непригоден из-за стены/высоты, иные кандидаты проверяет исходный алгоритм.
- SIMD: четыре квадрата расстояния через SSE2 или NEON для заполненных ячеек; точный
  итоговый выбор остаётся скалярным. Нет приближённого sqrt и FMA.
- Опциональный второй вычислитель для расталкивания: по одному выходу на тело, порядок
  соседей и арифметика те же. Адаптивный режим смотрит на численность и плотность, не
  меняет механику и не даёт подсказки Android Thermal API. Малые/разреженные бои остаются
  последовательными. Не используется логика общей очереди WorkerThreadPool.
- NativeSprites и NativeBridge проверяют контракты; на ошибке используется эталон.
  Специализированные тесты Linux требуют загрузки нужных C++-классов.

Поиск, SIMD и дополнительный поток по умолчанию выключены. Пробное включение при запуске
из CLI: `-- --native-targets`, `-- --native-target-simd` или `-- --native-workers=auto`.
Стандартные нативные расталкивание и рендер не выключены, в том числе в Android.

## Как собрать и проверить

```sh
git submodule update --init --recursive
tools/build_native.sh linux
tools/lint.sh
tools/run_tests.sh --require-native --filter=test_native
tools/run_tests.sh --require-native
# Android: Android SDK с NDK 28.1.13356709 либо ANDROID_NDK_ROOT на отдельный NDK
tools/build_native.sh android
tools/check_android_native.sh
tools/release/build.sh android-preview
# После установки и запуска на телефоне: проверить adb logcat, класс/версию,
# затем сопоставить повторы и длительную производительность с GDScript.
```

Windows x86-64: актуальные debug/release DLL собираются через `native/build_windows.bat`
или через `tools/build_native.sh windows` из Linux с MinGW. Для самостоятельного
LLVM-MinGW (UCRT) указать `LLVM_MINGW_ROOT=/путь/к/llvm-mingw`. Windows CI проверяет
как приложенную DLL, так и свежую сборку Visual Studio с `--require-native`.

```sh
godot --headless -s tools/profile_native_execution.gd -- --units=1200 --mode=reference
godot --headless -s tools/profile_native_execution.gd -- --units=1200 --mode=native
godot --headless -s tools/profile_native_execution.gd -- --units=1200 --mode=simd
godot --headless -s tools/profile_native_execution.gd -- --units=1200 --mode=auto
```

Сравнивать checksum и p95/p99 всего тика, а не только цикл внутри C++. На телефоне
повторить на холодном аппарате и после 15–20 минут, при одинаковых FPS и настройках.
