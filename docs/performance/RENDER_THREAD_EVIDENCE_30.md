# Отдельный поток рендера: 30 источников и готовность стенда

Цель: доказать, растёт ли обычный FPS в бою Black Day под Windows, а не только
скорость C++-тика. Основа стенда: `main 1b5953c` с новым кэшем крепости; из
`perf/frame-trace f75aa8a` берутся лишь сценарии и измерительные файлы.
Стенд готовит отдельный рабочий каталог. Игровой `main`, режим по умолчанию,
путь симуляции, настройки Windows и профили игрока не меняются.

## Что изменили перед A/B

- Параметры `--rendering-driver` и `--render-thread` идут в секцию движка
  до `--`. Обе стороны используют ту же Release-сборку и одну C++ библиотеку
  и ставятся на основной экран в неэксклюзивный полноэкранный режим.
- Сравнение требует фактический режим выполнения, лог GL-драйвера (в том
  числе ANGLE), реальный адаптер, один и тот же DLL hash, 900/900 C++-тиков,
  одинаковые начальный и конечный checksum, один сценарий и 0 пропущенных
  тиков. Если код пытается тихо перейти на WGL, GDScript или software, серия
  непригодна. GPU поля движка на ANGLE могут быть недоступны.
- Часы обоих вариантов: `frame_pre_draw` → `frame_pre_draw` внутри окна,
  без первого интервала от соседнего этапа. Это частота **подачи**, не показ.
  Deferred `post_draw` не трактуется как время кадра Separate.
- `-ViewportProbe Off` (по умолчанию) выключает и чтение, и сбор меток
  root/ground-viewport. `CaptureOnly` оставляет метки без чтения; `Full`
  возвращает горячие геттеры только для диагностики. Неатомарные счётчики
  рендера в Separate на main не читаются; пропуск не изображается нулём.
  Подробные вложенные замеры — отдельный `-DeepProbes`, выключенный
  для измерения обычного FPS. GPU/driver/startup свойства читаются вне окна.
- Снимки и порядок игровых событий не трогаем. Главный поток не ждёт работника
  симуляции на кадре без мира. Native bench режим обеих сторон обязателен.

## Протокол приёмки на Windows

1. Один быстрый контроль Safe/Safe и один Safe/Separate с `Off`, Radeon,
   2560×1440, V-Sync off. Те же Raven Keep seed 1026, 8 UI-команд, тики
   400→1300, темп ×1, настоящий C++ с обеих сторон.
2. Если контроль проходит, три чередующихся пары (AB/BA) для неподвижной
   камеры и прокрутки, отдельно WGL и ANGLE. Сравнить p50/p95/p99,
   FPS/1% low и кадры длиннее 33/100 мс, а также C++-тики, held/backlog
   и расхождения событий. Сравнить прежде всего с разбросом A/A:
   целиться в устойчивый выигрыш от 5% сверх шума без ухудшения хвостов
   и игровой картинки. Не складывать проценты из разных прогонов.
3. Только отдельными диагностическими сериями: `Off`/CaptureOnly/Full,
   WPR CPU Precise + GPU Activity, PresentMon. По ETW сопоставить интервалы
   исполнения main/render/sim по OS TID и топологии физических ядер
   (не Godot thread ID). Различать Running, Ready и Wait и
   реальное перекрытие на разных физических ядрах, отдельно SMT. Affinity
   не задавать в основной серии. Не менять V-Sync/VRR/оверлеи внутри серии.
4. Отдельная пара на подтверждённых 200 Гц, фиксированный режим дисплея.
   По PresentMon сравнить подачу и реально показанные кадры, без выкидывания
   dropped строк. Проверить паузу, ×3, прокрутку, бойцов и F9 в отдельном
   коротком проходе (не во время первичных замеров). Предварительный успех
   Linux headless — не совпадение пикселей и не FPS Windows.

## Аннотированные источники (30)

Первичные источники: 12 файлов исходников Godot 4.7.2, 10 материалов Windows
и 8 чужих реализаций для сравнения архитектуры. Их результаты не считаются
замерами Black Day.

1. [Godot: запуск и кадр](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/main/main.cpp) — Параметры движка идут до `--`; `_process` и обязательная синхронизация рендера — разные этапы. Проверить не только строку запуска.
2. [Godot: реализация RenderingServerDefault](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/rendering_server_default.cpp) — `frame_pre_draw` вызывается перед передачей работы, `post_draw` может прийти отложенно. Не использовать `post_draw` как часы кадров в A/B.
3. [Godot: маршрутизация RenderingServerDefault](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/rendering_server_default.h) — Отличает очередь записи от синхронных геттеров. `is_on_render_thread()` даёт признак реального разделения, не номер физического ядра.
4. [Godot: обёртки серверных вызовов](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/server_wrap_mt_common.h) — `FUNC1RC` вызывает `push_and_ret`; стоимость геттера включает ожидание очереди, не только чтение числа.
5. [Godot: CommandQueueMT](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/core/templates/command_queue_mt.h) — Очередь команд ставит барьер и ждёт сигнал. Длительность CPU-ожидания не равна времени GPU.
6. [Godot: WorkerThreadPool](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/core/object/worker_thread_pool.cpp) — Render pump держит обслуживающий поток; это не распараллеливает пользовательский боевой тик и не гарантирует привязку к ядру.
7. [Godot: Windows DisplayServer](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/platform/windows/display_server_windows.cpp) — Ветки WGL и ANGLE отдельные, возможен возврат к другому драйверу. Нужны фактические строки старта GL.
8. [Godot: WGL](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/platform/windows/gl_manager_windows_native.cpp) — Передачу OpenGL-контекста делает движок. Не запускать ручные GL-вызовы из рабочего потока игры.
9. [Godot: ANGLE](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/platform/windows/gl_manager_windows_angle.cpp) — На Windows создаётся ANGLE поверх D3D11; это другой драйвер того же Compatibility, не Vulkan.
10. [Godot: EGL](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/egl/egl_manager.cpp) — Создание/current/release/swap контекста — отдельные от CPU-симуляции операции. Держать параметры окна одинаковыми.
11. [Godot: измерение viewport](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/servers/rendering/renderer_viewport.cpp) — CPU/GPU метки viewport — не время всего кадра и не момент показа. Агрегаты рендера нельзя читать одновременно с записью без гарантии движка.
12. [Godot: метки GLES3](https://github.com/godotengine/godot/blob/ed1daf0bf001b61586d9930840f2f1394092c079/drivers/gles3/storage/utilities.cpp) — Получение GPU timestamp отложено и зависит от backend; в ANGLE данные могут отсутствовать. Пропуск — не ноль.
13. [Microsoft: CPU Analysis](https://learn.microsoft.com/en-us/windows-hardware/test/wpt/cpu-analysis) — В ETW различать Running, Ready и Wait. Следить, какой поток или стек будит заблокированный главный поток.
14. [Microsoft: командная строка WPR](https://learn.microsoft.com/en-us/windows-hardware/test/wpt/wpr-command-line-options) — Проверять установленные имена профилей и собирать короткую отдельную трассу, не включать её в основной замер FPS без контроля.
15. [Microsoft: встроенные профили WPR](https://learn.microsoft.com/en-us/windows-hardware/test/wpt/built-in-recording-profiles) — CPU и GPU Activity отвечают на разные вопросы; не выводить работу GPU из одного счётчика загруженности.
16. [Microsoft: GPU Hardware Queue](https://learn.microsoft.com/en-us/windows-hardware/drivers/display/gpu-hardware-queue) — Отличать подачу работы в контекст от исполнения пакета GPU и ожиданий презентации.
17. [PresentMon: формат консольного отчёта](https://github.com/GameTechDev/PresentMon/blob/main/README-ConsoleApplication.md) — Раздельно анализировать `MsBetweenPresents` и `MsBetweenDisplayChange`, привязка к PID и одному swap chain.
18. [PresentMon: ограничения OpenGL](https://github.com/GameTechDev/PresentMon#analyzing-opengl-and-vulkan-applications) — Runtime Other недоинструментирован; нулевой stall не доказывает отсутствие ожидания.
19. [Microsoft: топология CPU](https://learn.microsoft.com/en-us/windows/win32/api/sysinfoapi/nf-sysinfoapi-getlogicalprocessorinformationex) — `RelationProcessorCore` задаёт SMT-группы. Соседние номера логических CPU нельзя автоматически считать разными ядрами.
20. [Microsoft: affinity одного потока](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-setthreadaffinitymask) — Не закреплять ядра по умолчанию. Отдельный эксперимент с affinity оправдан только после ETW.
21. [Microsoft: wglMakeCurrent](https://learn.microsoft.com/en-us/windows/win32/api/wingdi/nf-wingdi-wglmakecurrent) — Контекст current только в одном потоке; разделение конвейера не делает общий WGL-контекст многопоточным.
22. [Microsoft: DXGI Present](https://learn.microsoft.com/en-us/windows/win32/api/dxgi/nf-dxgi-idxgiswapchain-present) — При ANGLE смотреть возможное ожидание message pump/очереди, но не переносить это как доказанную причину на WGL.
23. [Epic: Threaded Rendering](https://dev.epicgames.com/documentation/unreal-engine/threaded-rendering-in-unreal-engine) — Владение ресурсами, передача копий данных и проверка fence вместо ожидания из горячего пути. Для Godot применим принцип, не API.
24. [Epic: Parallel Rendering](https://dev.epicgames.com/documentation/en-us/unreal-engine/parallel-rendering-overview-for-unreal-engine) — Различать game/render/RHI и ограничивать отставание очереди, иначе FPS может вырасти за счёт задержки ввода.
25. [Epic: Low-Latency Frame Syncing](https://dev.epicgames.com/documentation/unreal-engine/low-latency-frame-syncing-in-unreal-engine) — Отдельно проверить режим 200 Гц; частота подачи и задержка показа могут двигаться в противоположных направлениях.
26. [Unity: Native Graphics Jobs](https://docs.unity3d.com/cn/6000.0/ScriptReference/Rendering.RenderingThreadingMode.NativeGraphicsJobs.html) — Фактический режим зависит от возможностей платформы. Доказывать режим запуска, а не полагаться на выбранную настройку.
27. [Google Filament: контракт Engine](https://github.com/google/filament/blob/main/filament/include/filament/Engine.h) — Thread ownership и жизненный цикл ресурсов нужно определять явно; callback передаёт готовые данные, а не трогает сцену.
28. [Khronos Vulkan Samples: параллельная запись](https://docs.vulkan.org/samples/latest/samples/performance/command_buffer_usage/README.html) — Слишком мелкие пакеты и слишком много задач обходятся дорого. Пример для CPU-подготовки, не рецепт вторичных буферов для GL.
29. [Microsoft: пример D3D12 multithreading](https://learn.microsoft.com/en-us/samples/microsoft/directx-graphics-samples/d3d12-multithreading-sample-win32/) — Различать время формирования команд CPU и исполнение GPU. Не ожидать такой же модели очередей от ANGLE/D3D11.
30. [Flecs: Systems и staging](https://www.flecs.dev/flecs/Systems.html) — Параллельные данные и упорядоченное применение изменений после барьера — следующий возможный шаг симуляции после доказанного узкого места.
