# ECS-M02: кросс-сборка Release и статическая проверка ABI

Исходники: `0206505a9d4e326e52fb8fb1342155a428d77a30`
(`experiment/ecs-field-m02`).
Оба файла собраны из одного кода на Linux с целью `template_release`,
последовательно по два задания, со строгими `-ffp-contract=off` и
`-fno-fast-math`. В Git не добавлялись.

| Цель | Проверка формата и точки входа | Динамические зависимости |
| --- | --- | --- |
| Windows x64 | PE/COFF AMD64, флаг DLL, экспорт `black_day_library_init` | `KERNEL32.dll` и системные API UCRT; нет динамических библиотек MinGW/libstdc++/libc++ |
| Android ARM64 | ELF64 DYN, AArch64, глобальный экспорт `black_day_library_init`; четыре LOAD-сегмента выровнены по 16 КиБ | `libm.so`, `libdl.so`, `libc.so`; без `libc++_shared.so` |

В обоих файлах присутствуют строки регистрации новой версии фазы и её
истории (`field_motion_version`, `field_motion_history`). Хеши отличаются
от исходных бинарников, которые лежат в ветке до сборки.

- Windows x64, LLVM-MinGW UCRT (Clang 21.1.3), SHA256: `d02405b27995b12ff950a5d61eff225fb190223f6d5ac10e84fcaa3f505dc339`.
- Android ARM64, NDK r28b (28.1.13356709), SHA256: `2f08ea9725c75eb44bccf42d720a69a98cdfa8a880e10acace1ff022b6727c2c`.

Команды из корня исходников, с установленными SCons, LLVM-MinGW и NDK:

```sh
(cd native && scons platform=windows target=template_release \
  use_mingw=yes use_llvm=yes use_static_cpp=no blackday_llvm_mingw=yes \
  "mingw_prefix=$LLVM_MINGW_ROOT" verbose=yes -j2)
(cd native && scons platform=android target=template_release arch=arm64 \
  ndk_version=28.1.13356709 ANDROID_HOME= verbose=yes -j2)
"$LLVM_MINGW_ROOT/bin/llvm-readobj" --file-headers --coff-exports --coff-imports \
  bin/libblackday.windows.template_release.x86_64.dll
tools/check_android_native.sh bin/libblackday.android.template_release.arm64.so
```

Это проверка сборки, линковки и формы двоичных файлов, а не запуск на
другой ОС. Не проверены экспорт APK, загрузка DLL на Windows, вызовы в
реальном процессе Godot Windows/Android, повторяемость симуляции на
устройствах и производительность. Замеры сценариев относятся только к
[экспортированной Linux Release](ECS_FIELD_SETTLEMENT_RELEASE.md).
