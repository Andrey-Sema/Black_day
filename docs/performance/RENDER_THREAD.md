# Отдельный поток рендера: проверка, а не настройка по умолчанию

**Решение:** оставить Safe на Windows и Android. Windows можно тестировать на одной карте;
оснований включить Separate всем пока нет. Для Android GL сначала нужен подтверждённый
перенос EGL-контекста. В этой ветке нет изменений игры или настроек. Стенд собирается отдельно.

## Что именно проверяем

База: [f0cb2af](https://github.com/Andrey-Sema/Black_day/commit/f0cb2af0923af09c4ca5c84fc22927b9360b4fdf),
уже с [кэшем крепости](FORTRESS_CACHE.md). [Прежняя трасса](https://github.com/Andrey-Sema/Black_day/blob/f75aa8ae0e1cbcee83ef43db0b45ab6dd4910ca7/docs/performance/FRAME_TRACE.md)
снята на **другой** базе e86ed85d. У обычного кадра было 4,26 мс, из них 1,70 мс от
pre до post; GPU около 0,96 мс. Главный поток ≈100%, второй 78–86%, не опознан:
нельзя записывать его в рендер или в симуляцию по одному проценту.

2,56 мс = max(4,26 − 1,70; 1,70) — оптимистическая оценка **интервала выдачи обычных
кадров**, если весь отрезок переносим, идеально перекрывается и ничего не стоит очередь.
Это не прогноз среднего FPS, задержки ввода или времени тикового кадра.
GDScript, сборка команд CanvasItem и вызовы методов игры остаются на главном.
Проверяем, сколько полезной работы кадра N+1 проходит одновременно с рендером N.

## Контракт Godot 4.7.2

- [Параметры запуска и главный цикл](https://github.com/godotengine/godot/blob/4.7.2-stable/main/main.cpp#L1570-L1596):
  `--render-thread safe|separate` **до** `--`. В строках 2775–2786 редактор, менеджер
  проектов и сборки без потоков принудительно выбирают Safe. Строки 3517–3521 прямо
  предупреждают об экспериментальном режиме и риске сбоев. После physics, process и
  обработки отложенных вызовов, перед следующим draw, есть [обязательный sync](https://github.com/godotengine/godot/blob/4.7.2-stable/main/main.cpp#L5059-L5095).
- [RenderingServerDefault](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/rendering_server_default.cpp#L435-L453):
  `frame_pre_draw` испускает главный поток **до** постановки _draw в очередь.
  В Separate сервер работает в задаче WorkerThreadPool. По завершении части работы
  [post ставится через call_deferred](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/rendering_server_default.cpp#L129-L135)
  и обрабатывается на главном, иногда уже после начала следующего _process. Ни pre,
  ни post не являются меткой фактического показа. Sync может ждать очередь, даже если
  симуляция уже закончилась.
- **Windows GL Compatibility:** [код Windows](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/windows/display_server_windows.cpp#L2033-L2045)
  освобождает контекст (строки 4533–4543) и делает его текущим на рабочем потоке:
  [WGL](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/windows/gl_manager_windows_native.cpp#L470-L502)
  или [EGL](https://github.com/godotengine/godot/blob/4.7.2-stable/drivers/egl/egl_manager.cpp#L345-L386)
  для [ANGLE поверх D3D11](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/windows/gl_manager_windows_angle.cpp#L47-L48).
  Это путь в коде, а не доказательство стабильности драйвера. ANGLE нужен в шаблоне.
  При отказе возможен [откат на GL](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/windows/display_server_windows.cpp#L8237-L8254);
  сверить реальную строку API/GPU и журнал, не только запрошенное имя.
- **Android GL Compatibility:** [DisplayServerAndroid](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/android/display_server_android.cpp#L996-L1006)
  выставляет флаг обмена буферов. Для передачи GL-контекста не переопределяет
  [базовые функции](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/display/display_server.cpp#L1241-L1243)
  (warning при release, пустой make_current на строке 632).
  [GLSurfaceView](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/android/java/lib/src/main/java/org/godotengine/godot/gl/GLSurfaceView.java#L1595-L1628)
  владеет EGL, вызывает GodotLib.step через GodotRenderer и затем swap. Не считать
  десктопный Separate поддержанным для этого пути, не переносить Windows-настройку.
  Дальнейшая проверка только на телефоне: пауза/возврат, пересоздание поверхности,
  температура и стабильность. Не обобщать на Vulkan.

## Главное препятствие: замер сам ждёт рендер

В `battle_sandbox.gd:267–276` в начале **каждого** видимого кадра до проверки
`runner.is_ready()` вызывается `FrameHistory.observe_render()`. Два чтения CPU/GPU,
при активном SubViewport земли ещё два. В [обёртке](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/rendering/rendering_server_default.h#L802-L803)
это [FUNC1RC → push_and_ret](https://github.com/godotengine/godot/blob/4.7.2-stable/servers/server_wrap_mt_common.h#L153-L164).
Главный может сразу ждать предыдущий рендер и потерять перекрытие. Это ожидание
очереди CPU, не обязательно GPU fence. Нельзя считать, что каждый getter стоит по 1,7 мс.

Контроль на Linux, Godot 4.7.2 ed1daf0bf **headless с dummy, без измерения игры**:
ручной force_draw(false), затем в следующем process call_on_render_thread с искусственной
паузой 10 мс, сразу за ним чтение viewport CPU. Safe: callback и оба сигнала на ID 1,
чтение после уже завершившегося callback заняло 16 мкс. Separate: callback ID 5,
оба сигнала ID 1, post после старта следующего process; от отметки после постановки
до возврата getter 10 174 мкс. После `-- --render-thread separate` callback снова ID 1.
Это проверка механизма, не стоимость рендера Black Day. Номера потоков внутренние.

## Аудит игры

| Место | Что сохраняем / проверяем |
|---|---|
| BattleSession._on_frame_pre_draw → SimRunner.start_due | Оставить в main. При активной задаче start_due сразу выходит. Копить backlog, не запускать второй job. Не переносить на отложенный post. |
| SimRunner._run → live.advance/present → SoldierArt.prepare | Worker работает с миром и буферами; _gather(worker=true) не создаёт узлы при новом атласе. collect → take_display и regroup на главном. Не читать world из callback рендера. Контроль конкуренции за пул: held, очередь, dropped, порядок команд и событий. |
| _hold_frame | По коду камера, миникарта, glide, feedback, HUD и планирование тиков на прежнем снимке. _in_battle читает фазу кампании; _measure_frame(true) не вызывает history.scene. Проверить при искусственно занятом worker, в том числе ×3: мир не читать, alpha не откатывается. |
| SoldierArt:243, SoldierArtNative:169, MarchFortress:481 | Заполнение MultiMesh и pennon canvas_item_add_triangle_array оставить на главном. FUNC2 и FUNC9 ставят команды в очередь; не давать worker доступ к узлам или уже опубликованным изменяемым данным. Проверить стоимость copy-on-write на повторной записи, порядок visible_instance_count, цвет и форму флага. |
| StonewatchGround | При detail < 1 создаёт SubViewport, UPDATE_ALWAYS/UPDATE_DISABLED по видимости, при возврате на 1 queue_free. Размер и canvas_transform на главном. Проверить переключения при прокрутке и выходе; не хранить RID удалённого viewport в отложенных запросах. |
| F9 и чтение изображений | Основной F9 собирает состояние/счётчики, не читает картинку каждого кадра. BattleHud.maybe_screenshot делает get_image и PNG; атласы, UI и долина тоже имеют чтения. Не добавлять их в измерительное окно. Скриншот для сверки отдельно на остановленной сцене после подтверждённого кадра, с номером тика. |
| FrameHistory, BenchRun, [#259](https://github.com/Andrey-Sema/Black_day/pull/259) | Старая проверка «ровно два сигнала между process» теряет или ошибочно связывает строки. В #259 (1eff436) getter переехал в observe, синхронность осталась. Не смешивать старую трассу с этим черновиком. Для постоянной телеметрии — номер кадра/поколения, метка источника и возраст последней доступной пробы, отдельно пропуски. Собирать после естественного sync в pre с низкой частотой или через буфер без ожидания; не ждать post в main. |

## Воспроизведение на Windows Release

Оригинальный `perf/frame-trace` добавляет `-ExtraB` **после** разделителя — так Godot
не увидит ни driver, ни render-thread. Ещё `-NativeDefenseB` изменяет только B, а
`BenchRun._begin` принудительно выключает VSync. Ни одна из этих сравнительных серий
не должна подменять C++ на GDScript. Подготовщик создаёт **новый detached worktree**
на актуальной базе 1b5953c, точечно берёт стенд f75aa8a без старого ландшафта, добавляет измерительные
хуки и правит только временный run.ps1. В нём `-ExtraB` — пара аргументов движка;
драйвер общий для обоих; C++ включён в обоих. Старый `--require-matched` предназначен
для включения C++ только в B, поэтому здесь проверка режима в отдельном launcher.
Копия намеренно dirty, не распространять и не сливать её.
Проверить генератор: `python tests/test_render_thread_stand.py` после получения обеих веток.

**Историческая проверка первоначальной версии на f0cb2af.** Два теста генератора на временной локальной Git-фикстуре,
создание detached worktree, импорт подготовленной копии и два запуска самой игры
с `--headless --bench-qa-headless` (флаг стенда после разделителя), сценарий still.
Linux debug, Safe и Separate: каждый завершён, C++ 900/900, 8 команд seed 1026,
одинаковый digest журнала `9e027479a951f6284262fdd83d6679a761906a3e467fc5696af245f8aeb3dc66`.
Это **не** сравнение контрольных сумм мира, сигналов оконной игры, FPS или качества картинки:
headless запускает тики иначе. В Windows PowerShell стенд пока не запускался.
На чистой базе lint 818 файлов прошёл; quick на четырёх процессах прерван (Killed),
полный набор не подтверждён. Временная трасса проходит gdformat на четырёх проверенных
скриптах, standalone gdlint сообщает о длине/порядке объявлений в инструментированной
копии. Это не изменения исходников игры в данной ветке.

PowerShell, чистая папка вне репозитория, Git, Python 3, Godot 4.7.2 и шаблон Release:

```powershell
$ErrorActionPreference = 'Stop'
git fetch origin main perf/frame-trace
$lab = Join-Path $env:TEMP ('BlackDay-RT-' + [guid]::NewGuid())
$src = Join-Path $lab src
$bin = Join-Path $lab release
py -3 tools/bench/prepare_render_thread.py $src
if ($LASTEXITCODE) { throw 'Preparation failed' }
& "$src/tools/bench/windows/build.ps1" -Checkout $src -Out $bin
function Pair($camera,$driver,$thread,$runs,$tag,[switch]$sync,[string]$probe='Off') {
    $scene = "$src/tools/bench/scenarios/trace_raven_contact_$camera.json"
    $out = Join-Path $lab "$tag-$camera-$driver-$thread"
    & "$src/tools/bench/windows/run.ps1" -BuildA $bin -Scenario $scene -Out $out `
        -RenderDriver $driver -ExtraB @('--render-thread',$thread) -Runs $runs `
        -TimeoutMinutes 4 -SyncDisplay:$sync -ViewportProbe $probe
    if (!$?) { throw 'Rejected benchmark' }
}
Pair still opengl3 safe 1 aa
Pair still opengl3 separate 1 smoke
# Continue only after checking output, logs and correct driver.
foreach ($camera in 'still','scroll') {
    foreach ($driver in 'opengl3','opengl3_angle') {
        Pair $camera $driver separate 3 primary
    }
}
# Diagnostic pairs separate timestamp capture from synchronous readback.
Pair scroll opengl3 separate 1 capture-only -probe CaptureOnly
Pair scroll opengl3 separate 1 full-telemetry -probe Full
# Displayed cadence with VSync: repeat for the winning driver.
Pair scroll opengl3 separate 3 display -sync
```

Одинаковые EXE, DLL и PCK; 2560×1440 без рамки на основном мониторе при 200 Гц,
проверить видимость и фокус. Выключить внешние ограничители; для серии VSync убрать
VRR, проверить режим показа и частоту. Seed 1026, 8 приказов, ×1, зум 0,72,
камера стоит или ±700 px/2 с по часам, прогрев до 400, окно 400–1300. Пары AB BA AB
дают **24 основных запуска** (2 камеры × 2 драйвера × 2 режима × 3), смена драйвера
сравнивается отдельно. Не считать провал ANGLE результатом GL. Проверить journal digest,
checksum начала и конца, метаданные, 900/900 C++ и ноль dropped. Анимации, события,
команды, контрольные точки и паузы проверять отдельно от FPS.

## Приёмка

Для одной камеры и одного драйвера: `py -3 tools/bench/summarize_render_thread.py RESULT_AB --noise RESULT_AA`.
A/A — Safe против Safe на той же сборке и сцене, с тем же драйвером и VSync; один smoke
не заменяет оценку разброса. Скрипт сверяет manifest, фактический GPU/GL, окно 400–1300,
контрольные суммы, 900 C++ тиков и количество сырых кадров. Показывает каждый парный
результат, медиану прироста FPS и проверку порога выше шума. Это экран по FPS,
не автоматическое решение о слиянии: хвосты, изображение и показ проверяются отдельно.

Обязательна запись по каждому запуску, не только общая средняя. В JSON/frames.csv
временного стенда интервал **pre → pre** (подача), не post → post. Вычислить FPS по
числу интервалов / времени, 1% low по среднему самых длинных 1% интервалов, p95/p99
nearest-rank. По trace.csv отдельно: frame_us (process → process), _process как сумма
непересекающихся стадий, to_pre (включает sync), draw_span **только Safe**; в Separate
недоступный интервал −1, не ноль и не выигрыш. probe_* нет без полных слоёв старой ветки.
Считать >33,0 мс по сырым интервалам: штатное поле считает >33,33 мс.
Разделить обычные кадры, кадры с job_ticks и held. `Off` отключает viewport-метки
и чтение геттеров; `CaptureOnly` оставляет метки без чтения; `Full` — диагностический
режим с чтением. Несопоставимые аппаратные счётчики Separate остаются `-1`.
Это не основание удалять F9. Протокол и [30 первичных материалов](RENDER_THREAD_EVIDENCE_30.md).

| Драйвер / режим | Still: FPS, low, p95/p99 | Scroll: FPS, low, p95/p99 | >33 мс / потоки / проверки |
|---|---|---|---|
| GL safe | не снято | не снято | — |
| GL separate | не снято | не снято | — |
| ANGLE safe | не снято | не снято | — |
| ANGLE separate | не снято | не снято | — |

- **Физические ядра**: в отдельной короткой трассе WPR/WPA CPU Usage (Precise)
  по PID, TID, стекам, Running/Ready и номеру логического CPU определить main, рендер,
  симуляцию, драйвер. Сопоставить с GetLogicalProcessorInformationEx(RelationProcessorCore).
  Нужны пересекающиеся интервалы Running на разных физических ядрах; соседние номера
  CPU, второй по загрузке поток и ID Godot этого не доказывают. Не закреплять affinity.
- **Показ**: PresentMon только для PID игры, отрезок unix_start..unix_end с привязкой
  к системному времени. При VSync 200 Гц считать по подтверждённым сменам изображения
  сумму max(0, round(Δdisplay / 5 мс) − 1), отдельно discarded presents. Если данные
  о показе отсутствуют, VRR активен или сменился режим композиции — результат недоступен.
  Ни pre → pre, ни очередь, ни счётчик >5 мс такты показа не доказывают.
- **Визуально**: оба направления прокрутки и приближение, отсутствие отката tick+alpha
  и шлейфов, пауза и ×3 (циклы флагов и огня идут по часам рендера), F9, сворачивание,
  переключение земли и выход. Сверить события без потерь/повторов, не только checksum.
  При зависании, ошибках потока, графических артефактах либо неверном режиме остановиться.
- **Порог заранее**: медиана парного прироста ≥5% и выше разброса A/A, хотя бы две из трёх
  пар в плюс для каждой камеры. p95/p99 и 1% low не хуже за пределами шума; проверить
  >33 мс и реальные пропуски обновлений. Пограничный результат перепроверить в обратном
  порядке. Перед включением только на Windows: полная проверка, lint, актуальный main,
  п. 10 AGENTS.md. Для Android отдельное решение.
