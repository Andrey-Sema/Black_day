# Android: проверка GPU, плавности и нагрева

## Что оставляем по умолчанию

- **GL Compatibility на всех устройствах, поток Safe.** На Android `opengl3` означает
  нативный OpenGL ES, не настольный OpenGL 3.3. Переключение Compatibility → Mobile меняет
  рендерер на Vulkan, а не просто включает «более быстрый режим». Полный набор шейдеров,
  альфу, текстуры, память, загрузку, выход в фон и возврат надо проверять заново. Не делаем
  выбор по слову «Adreno» или «Mali»; откат движка при недоступном Vulkan не лечит сбой
  драйвера посреди боя. Источники: [Godot 4.7, рендереры][godot-renderers],
  [Android-драйвер 4.7.2][godot-android].
- **Детализация земли: 75% по умолчанию**, 100% и 50% доступны вручную. Это только слой земли,
  не разрешение бойцов и интерфейса. На 75% шейдер считает 56,25% пикселей, на 50% — 25%
  (без учёта композитинга и других проходов). Это геометрический расчёт, не выигрыш по FPS.
  Не трогаем MSAA и `scaling_3d`: в текущем 2D Compatibility они не решают эту нагрузку.
  См. [исходный замер земли](ANDROID_GROUND.md) и [настройки Godot][godot-settings].
- **Лимит «Как в системе» сохраняем.** 30/60/90 — верхняя граница `Engine.max_fps`,
  а не команда экрану сменить частоту и не гарантия ровного показа. 60 на активных 90 Гц
  может давать чередующиеся интервалы; тестировать на реально выбранной частоте. На
  4.7.2 текущий GLES-путь вызывает `eglSwapBuffers` из `GLSurfaceView`; настройка Swappy
  не включает его на этом пути. Значение VSync в старом блоке `display` здесь не доказывает
  настройку EGL: геттер Android GL возвращает `VSYNC_ENABLED`. См. [EGL swap][godot-swap],
  [VSync Android][godot-vsync], [Swappy в Vulkan][godot-swappy] и
  [Android Frame Rate API][android-rate].
- **Сжатие текстур не включаем вслепую.** В базе 0.41.2 все 1 451 импортов текстур в
  `assets/` имеют `compress/mode=0` (lossless, не VRAM compressed). Глобальный
  `import_etc2_astc=true` сам по себе не превращает эти текстуры в ETC2/ASTC.
  Отдельный эксперимент: непрозрачные текстуры земли, проверка качества на 0,49 и
  близком зуме, размера APK и резидентной памяти. Не сжимать без проверки маски команды,
  тонкие края спрайтов и атласы; для ASTC нужна проверка поддержки устройства и путь ETC2.
  См. [форматы текстур Android][android-textures].

## Какие телефоны нужны

| В первую очередь | Зачем |
|---|---|
| [Snapdragon 695 / Adreno 619][qcom-695] или близкий массовый Snapdragon | Нативный GLES на массовом Adreno, холодный и прогретый бой. |
| [Helio G99 / Mali-G57][mtk-g99] или [Dimensity 7300 / Mali-G615][mtk-7300] | Второй драйвер и более жёсткий предел по заливке/памяти. По возможности прогнать оба поколения. |
| [Snapdragon 8 Elite / Adreno][qcom-8] и [Dimensity 9400 / Immortalis-G925][mtk-9400] | Флагманы, 90/120 Гц, проверка дорогих эффектов и того, не перегревается ли телефон при высокой частоте. |

Записывать точную модель телефона, сборку Android, GPU/API, фактически выбранную
частоту/размер экрана, режим питания, зарядку и температуру окружения. Тип SoC — метка
теста, не основание автоматически снижать качество. План ниже не заменяют эмулятор,
экспорт APK, Windows, Linux headless, llvmpipe или чужой бенчмарк.

## Один прогон

1. Использовать релизный arm64 APK из точного коммита и тот же ключ для A/B,
   чтобы обновление не потребовало удаления сохранений. Свой тестовый профиль.
   Взять одинаковую осаду, сид, состояние, команды и скорость ×1. Сначала стоящая камера,
   отдельно одинаковые панорама/зум, затем большой бой со стенами, бойцами и осколками.
2. Снять F9/«Сохранить отчёт» после 30 с прогрева и снова через 10–15 мин. Не менять
   F9-настройки в середине окна. Для двух настроек или версий сравнить A/B/B/A, с
   охлаждением между прогонами и по возможности 3 повтора на устройство. Сравнивать
   приложение по FPS приложения, 1% low, p95/p99, тикам C++/held/dropped; отсутствие
   GPU-таймера не равно 0 мс. При смене ground detail между опытами не выдавать вывод
   строгого `compare_f9.py` за сравнение равных настроек.
3. **Отдельно проверить показ:** [Android Performance Analyzer][android-apa] /
   [Perfetto][perfetto] для потоков, частот, GPU-счётчиков и SurfaceFlinger. Метрики
   могут отсутствовать на конкретной модели. Документация FrameTimeline предупреждает
   об ограничении `SurfaceView`: убедиться, что трасса относится к слою игры, не к
   оболочке Activity. Если нужный слой не в трассе, для короткой выборки можно проверить
   `adb shell dumpsys SurfaceFlinger --list` и `--latency <точное имя слоя игры>`,
   если OEM предоставляет данные. Это короткий буфер, не всё измерительное окно.
   Использовать интервалы второй колонки (`actualPresentTime`) между валидными
   последовательными строками; 0 и `9223372036854775807` не измерения. Если нет валидных
   времён, отметить «физический показ не измерен», не подменять его F9.
   См. [FrameTimeline][frame-timeline], [формат AOSP][aosp-latency].
4. **Уточнение причины:** на Adreno — [Snapdragon Profiler][qcom-profiler], на
   Mali/Immortalis — [Arm Frame Advisor][arm-frame] (если устройство поддерживается).
   Системный захват без подмены драйвера — для времени и нагрева, один GPU-кадр —
   для причин: дорогой фрагментный шейдер, избыточные выборки, запись/чтение промежуточного
   буфера, перекрытия спрайтов. AGI захватывает GLES-кадр через ANGLE; это не время
   исходного нативного драйвера. Ссылка: [AGI Frame Profiler][agi-frame].
5. Проверить 3 возврата после Home/блокировки, перезапуск с сохранением и новую осаду
   после старой. Записать отсутствие/наличие ANR, EGL-ошибок, пропажи слоёв и
   неожиданных отказов C++, подобрать читаемый режим без долгих скачков/снижения качества.
   `adb shell dumpsys meminfo com.blackday.siege` — системный снимок памяти, не
   выделенная видеопамять. Трассу и снимок памяти снимать отдельно, не в чистом F9-окне.

### Разбор результата

- При стабильных тиках и меньшем p95 показа на 50% **после снятия потолка** проверяем
  фрагментный шейдер земли и цену отдельного прохода. Если FPS упёрся в лимит, смотреть
  время GPU или нагрев: отсутствие прироста FPS не доказывает упор в CPU.
- Если растут held/dropped и время тика, а GPU не растёт, разбираем тики и
  планирование потоков, не ухудшаем картинку. При равных тиках и GPU, но неровном
  показе сверяем частоты, системный Game Mode и поведение очереди SurfaceFlinger.
- На слабом устройстве начать сравнение «75%, как в системе» против только 50%;
  затем отдельно 30 и 60 на совместимых режимах экрана. На сильном сначала сравнить
  75% и 100% при одном лимите. Смена двух ручек разом не показывает причину.
- Тепловой автомат, если понадобится, только отдельным экспериментом: [ADPF Thermal
  API][android-thermal], проверка доступности, отсутствие данных не означает низкий
  нагрев, опрос headroom не чаще 1 раза в 10 с, ручной выбор не стирать.
  При падении качества менять один визуальный параметр без изменения хода боя;
  повышать с задержкой. Для частоты — сначала валидировать системный
  `Surface.setFrameRate` на устройстве; это подсказка ОС, не принуждение экрана.

В `performance.android` F9 записываются действующие **имя рендерера, имя драйвера
Godot, vendor и строка API от GPU** и версия движка, а также выбранный пользователем
(`configured_frame_ceiling`) и действующий потолок движка (`frame_ceiling`). `0` =
нет дополнительного лимита движка. Пустая строка GPU или `display_hz: null` означает
недоступные данные. API-строка может включать версию GLES-драйвера, а не обязана:
`OS.get_video_adapter_driver_info()` на Android не поддерживается
([Godot RenderingServer][godot-report], [Godot OS][godot-os]). Никакой диагностики на
каждом кадре, новых разрешений или автоматических отправок нет.

[godot-renderers]: https://docs.godotengine.org/en/4.7/tutorials/rendering/renderers.html
[godot-android]: https://github.com/godotengine/godot/blob/4.7.2-stable/platform/android/display_server_android.cpp#L637-L665
[godot-settings]: https://docs.godotengine.org/en/4.7/classes/class_projectsettings.html#class-projectsettings-property-rendering-anti-aliasing-quality-msaa-2d
[godot-swap]: https://github.com/godotengine/godot/blob/4.7.2-stable/platform/android/java/lib/src/main/java/org/godotengine/godot/gl/GLSurfaceView.java#L1136-L1141
[godot-vsync]: https://github.com/godotengine/godot/blob/4.7.2-stable/platform/android/display_server_android.cpp#L901-L915
[godot-swappy]: https://github.com/godotengine/godot/blob/4.7.2-stable/drivers/vulkan/rendering_device_driver_vulkan.cpp#L3506-L3526
[android-rate]: https://developer.android.com/media/optimize/performance/frame-rate
[android-textures]: https://developer.android.com/guide/playcore/asset-delivery/texture-compression
[qcom-695]: https://www.qualcomm.com/smartphones/products/6-series/snapdragon-695-5g-mobile-platform
[qcom-8]: https://www.qualcomm.com/smartphones/products/8-series/snapdragon-8-elite-mobile-platform
[mtk-g99]: https://www.mediatek.com/products/smartphones/mediatek-helio-g99
[mtk-7300]: https://www.mediatek.com/products/smartphones/mediatek-dimensity-7300
[mtk-9400]: https://www.mediatek.com/products/smartphones/mediatek-dimensity-9400
[android-apa]: https://developer.android.com/android-performance-analyzer/run
[perfetto]: https://perfetto.dev/docs/getting-started/system-tracing
[frame-timeline]: https://perfetto.dev/docs/data-sources/frametimeline
[aosp-latency]: https://android.googlesource.com/platform/frameworks/native/+/refs/heads/main/services/surfaceflinger/Layer.cpp
[qcom-profiler]: https://www.qualcomm.com/developer/software/snapdragon-profiler
[arm-frame]: https://developer.arm.com/Tools%20and%20Software/Frame%20Advisor
[agi-frame]: https://developer.android.com/agi/frame-trace/frame-profiler
[android-thermal]: https://developer.android.com/games/optimize/adpf/thermal
[godot-report]: https://docs.godotengine.org/en/4.7/classes/class_renderingserver.html#class-renderingserver-method-get-video-adapter-api-version
[godot-os]: https://docs.godotengine.org/en/4.7/classes/class_os.html#class-os-method-get-video-adapter-driver-info
