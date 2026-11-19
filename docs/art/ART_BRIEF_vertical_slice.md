# Арт-бриф: пробный набор для вертикального среза

Документ для художника (Codex/ImageGen или человек). Промпты на английском, потому что генераторы изображений лучше понимают английский. Пояснения и критерии приёмки на русском.

---

## 0. Ключевые решения (одинаковы для всех объектов)

### Камера
**2D, вид сбоку с лёгким наклоном сверху (~25°).** Игрок видит фасад стены, ворот и башен и верх стены (боевой ход), где стоят бойцы. Поле боя — горизонтальная полоса с глубиной: юниты могут стоять ближе или дальше от камеры, поэтому возможны формации в несколько шеренг. Враг идёт справа налево, замок игрока слева.

Следствие для арта:
- **у юнитов только одно направление — вправо**, влево делаем отражением в движке;
- вид персонажа — **3/4 сбоку** (профиль, слегка развёрнутый к камере), стопы видны чуть сверху;
- постройки рисуются **фронтально** с видимой верхней плоскостью (крыша, зубцы, боевой ход).

### Масштаб (обязателен для всего набора)
- Базовое разрешение игры — 1920×1080. Арт рисуем **в 2× размере** (для приближения камеры), в игре он уменьшается.
- **Эталон роста: взрослый пехотинец = 128 px от стоп до макушки** (без шлема и оружия).
- Стена: высота от земли до боевого хода = **4 высоты человека = 512 px**.
- Ворота: высота проёма = **2.5 человека = 320 px**.
- Таран (крытый): длина ≈ 3.5 человека ≈ **450 px**.
- Пика стилизованно укорочена до **~2.3 роста человека** (~300 px), иначе не помещается на экран.

### Свет и цвет
- Свет **сверху-слева**, мягкая тень снизу-справа. Одинаковый на всех объектах.
- Палитра землистая и насыщенная: охра, умбра, холодный серый камень, тёмное дерево, сталь с бликами. Без кислотных цветов.
- Обводка: тёмная (не чёрная, а очень тёмный тон своего цвета), **2–3 px** при 2× размере.
- Затенение: 3–4 тона на материал (стилизованная ручная покраска), без фотореализма и без шума.

### Цвета команд (перекраска)
Каждый юнит и флаг рисуется с **нейтральными серыми зонами** там, где будет цвет команды, плюс отдельная **маска команды** того же размера:
- канал **R** (красный) = основной цвет команды (камзол, плащ, плюмаж, полосы на штанах);
- канал **G** (зелёный) = вторичный цвет (разрезы рукавов, кайма, ленты);
- всё остальное в маске чёрное.

Движок перекрашивает серые зоны в цвета геральдики игрока или врага шейдером. Зоны цвета команды должны занимать **не меньше 20% площади фигуры**, чтобы цвет читался на отдалении.

### Анимация юнитов: «вырезка» (cut-out), а не покадровая
Генераторы плохо держат одинаковую внешность персонажа в 40 кадрах подряд. Поэтому юниты делаем как **набор частей**, которые анимируются костями в Godot:
- голова (со шлемом), торс, таз, плечо, предплечье, кисть (×2: ближняя и дальняя рука), бедро, голень, стопа (×2), оружие отдельно;
- части нарисованы с **запасом на суставах** (круглые концы), чтобы при сгибании не было дыр;
- дальние рука и нога на 10–15% темнее ближних (глубина).

К каждому юниту: **референс в полный рост** (как он выглядит собранным) + **лист частей** + **JSON с точками вращения**.

### Формат файлов
- PNG, 32 бит, **прозрачный фон**, чистая альфа без белой или цветной каймы.
- Имена: `unit_pikeman_ref.png`, `unit_pikeman_parts.png`, `unit_pikeman_parts.json`, `unit_pikeman_teammask.png`, `bld_wall_segment_0.png` и т. д.
- Если возможно, также исходник со слоями (PSD/KRA/ASE).

---

## 1. Стилевой кадр (сделать ПЕРВЫМ, до всего остального)

Цель: утвердить стиль одной картинкой, прежде чем рисовать отдельные объекты.

**Промпт:**
```
Original 2D game style frame for a 16th-century castle siege strategy game. Side view with slight top-down tilt (about 25 degrees), camera looking at a castle wall from the front. Left third: grey stone curtain wall with crenellations and a visible wooden wall-walk on top, a square stone archer tower with a slate roof, a heavy oak gate with iron bands in the middle of the wall. Small soldiers on the wall-walk: arquebusiers in blue-and-white slashed doublets and morion helmets, firing with puffs of white smoke. In front of the wall on muddy grass: a block of pikemen in the same blue-and-white colors holding long pikes. Right two thirds: enemy army in red-and-yellow colors approaching from the right, a covered battering ram with a wooden roof and wheels, enemy pikemen and arquebusiers. Background: rolling green hills, distant forest, overcast sky with soft warm light from upper left. Stylized hand-painted look, clean dark outlines, 3-4 tone cel shading, earthy saturated palette, crisp readable silhouettes, soldiers about 1/8 of the wall height. No text, no UI, no logos, no watermark.
```

**Критерии приёмки:**
- [ ] Видно, что это XVI век: пики, аркебузы, морионы, разрезные камзолы. Не рыцари XIII века и не фэнтези.
- [ ] Свои и враги различаются за 1 секунду по цвету даже на уменьшенной до 50% картинке.
- [ ] Бойцы на стене не теряются на фоне камня (контраст по яркости, а не только по цвету).
- [ ] Пропорции соответствуют масштабу из раздела 0 (человек ≈ 1/4 высоты стены до боевого хода).
- [ ] Стиль нравится тебе. Если нет, правим промпт стиля, и только потом идём дальше.

---

## 2. Бесшовная текстура земли

**Промпт:**
```
Seamless tileable 2D game texture, 1024x1024, trampled muddy grass battlefield seen from slightly above. Patches of short green-olive grass, brown mud, small stones, a few wheel ruts. Stylized hand-painted look matching a cel-shaded 2D strategy game, 3-4 tone shading, soft light from upper left, low contrast so units stand out on it. No objects, no text, perfectly tileable on all four edges.
```

**Критерии приёмки:**
- [ ] 1024×1024, при повторе 3×3 **швов не видно**.
- [ ] Нет повторяющихся заметных деталей (один яркий камень, повторённый 9 раз, бросается в глаза).
- [ ] Текстура **темнее и менее насыщенна**, чем юниты: она фон, а не главный объект.
- [ ] Вариант 2: та же текстура, но взрытая и истоптанная (для места перед воротами), с тем же тоном, чтобы смешивались.

---

## 3. Бесшовная текстура каменной кладки

**Промпт:**
```
Seamless tileable 2D game texture, 1024x1024, front view of a medieval castle wall masonry: large roughly cut grey limestone blocks in irregular courses, dark mortar lines, slight moss in lower joints, subtle chips and cracks. Stylized hand-painted look, cel shading with 3-4 tones, light from upper left so each block has a lit top-left edge and darker bottom-right edge. Medium-low contrast. No windows, no crenellations, no text, perfectly tileable on all four edges.
```

**Критерии приёмки:**
- [ ] 1024×1024, бесшовная по горизонтали и вертикали.
- [ ] Блоки крупные: на высоту стены (512 px) приходится 5–7 рядов кладки.
- [ ] Свет совпадает с остальными объектами (верх-лево светлее).
- [ ] Серый камень **не совпадает по тону** с серой зоной цвета команды на юнитах, иначе бойцы сольются со стеной.

---

## 4. Каменная стена (модульный сегмент)

**Промпт:**
```
2D game sprite, transparent background. Modular segment of a 16th-century stone castle curtain wall, front view with slight top-down tilt so the top wall-walk is visible. Grey limestone masonry, crenellated parapet on top, wooden plank wall-walk behind the parapet, slight wider stone base (talus) at the bottom. The segment must tile horizontally: left and right edges cut cleanly so identical copies join seamlessly. Stylized hand-painted look, dark outlines, cel shading, light from upper left. No text, no background, no ground.
```

**Состояния (отдельные PNG того же размера):**
1. `bld_wall_segment_0.png` — целая;
2. `_1` — трещины, сбиты 1–2 зубца;
3. `_2` — сильные повреждения, выбитые блоки, торчат балки боевого хода;
4. `_3` — пролом: дыра до земли, груда щебня перед ней (через пролом пройдут враги).

Плюс: `bld_wall_endcap_left.png` и `bld_wall_endcap_right.png` (торцы стены) и **лестница-штурмовая** отдельным спрайтом `prop_siege_ladder.png` (деревянная, прислоняется к стене, высота = стене).

**Технические требования:**
- Размер сегмента: **256 × 640 px** (512 px стена + парапет и боевой ход сверху).
- **Линия боевого хода** (где стоят ступни бойцов на стене) — на одной высоте во всех состояниях. Указать её Y-координату в файле `bld_wall.json`.
- Точка привязки: низ по центру.

**Критерии приёмки:**
- [ ] 5 сегментов подряд выглядят как одна стена, без шва и без повторяющегося «рисунка».
- [ ] Все 4 состояния совпадают по контуру и позиции (можно переключать без прыжка).
- [ ] Боец (128 px) на линии боевого хода стоит **за парапетом** и виден по пояс.
- [ ] Пролом в состоянии `_3` достаточно широкий, чтобы в него прошли 2 бойца рядом.

---

## 5. Деревянные ворота (в каменном привратном блоке)

**Промпт:**
```
2D game sprite, transparent background. A 16th-century castle gatehouse section, front view with slight top-down tilt: thick stone arch matching grey limestone wall masonry, heavy double-leaf oak gate with dark iron bands and large rivets, raised iron portcullis visible in the top of the arch, small crenellated parapet with wooden wall-walk on top. Stylized hand-painted look, dark outlines, cel shading, light from upper left. No text, no background.
```

**Состояния:**
1. закрыты, целые;
2. повреждены: щепки, погнутые полосы, трещина в створке;
3. сильно повреждены: створка проломлена, видна дыра;
4. разбиты: створки сорваны, проход открыт, обломки на земле;
5. **открыты** (для вылазки своих войск): створки распахнуты внутрь, видны торцы;
6. опущенная решётка, отдельным слоем `bld_gate_portcullis.png` (накладывается поверх, анимируется движком).

**Технические требования:**
- Размер: **384 × 640 px**, проём 320 px высотой и ~200 px шириной.
- Края слева и справа стыкуются с сегментом стены из п. 4 (та же кладка, тот же боевой ход на той же высоте).
- Точка привязки: низ по центру.

**Критерии приёмки:**
- [ ] Стыкуется со стеной без видимого шва.
- [ ] Все состояния совпадают по контуру, переключаются без «прыжка».
- [ ] Повреждения читаются даже при уменьшении до 25%: игрок должен **сразу** видеть, что ворота вот-вот падут.
- [ ] Через открытые или разбитые ворота могут пройти 3 бойца в ряд.

---

## 6. Стрелковая башня

**Промпт:**
```
2D game sprite, transparent background. A square 16th-century stone artillery-and-archer tower built into a castle wall, front view with slight top-down tilt. Grey limestone masonry matching the wall, two narrow arrow slits and one wider gun port, a covered top platform with a pointed slate roof on wooden posts, small pennant on the roof spike. The tower is taller than the wall by about one third. Stylized hand-painted look, dark outlines, cel shading, light from upper left. No text, no background.
```

**Состояния и уровни:**
1. уровень 1, целая;
2. уровень 1, повреждена;
3. уровень 1, разрушена (руины до уровня стены, обломки крыши);
4. **уровень 2** (улучшенная): каменные машикули, больше бойниц, крыша с металлическим шпилем. Тот же силуэт основания, чтобы улучшение выглядело как достройка;
5. флажок на шпиле отдельным спрайтом с маской команды (анимируется движком).

**Технические требования:**
- Размер: **320 × 900 px**.
- Отметить в `bld_tower.json`: точки бойниц (откуда вылетают стрелы и пули) и точку, где стоит стрелок на верхней площадке.
- Основание стыкуется со стеной так же, как ворота.

**Критерии приёмки:**
- [ ] Силуэт башни узнаётся при уменьшении до 25% и отличается от ворот.
- [ ] Уровень 2 явно «лучше» уровня 1 с первого взгляда.
- [ ] Разрушенное состояние не перекрывает соседние сегменты стены.

---

## 7. Крытый таран (вражеская осадная машина)

**Промпт:**
```
2D game sprite, transparent background, facing left (toward the castle). A 16th-century covered battering ram: a long wooden shed on four solid wooden wheels, sloped plank roof covered with wet rawhide and rope lashings, a heavy log ram with an iron head hanging on chains inside, the iron head sticking out of the front. Legs and feet of the crew visible under the shed. Stylized hand-painted look, dark outlines, cel shading, light from upper left. No text, no background.
```

> Примечание: таран — единственный объект, нарисованный **лицом влево**, потому что он всегда едет к замку.

**Части для анимации (отдельные PNG):**
- корпус-навес (с прорезью, через которую ходит бревно);
- бревно-таран с железной головой (движок качает его вперёд-назад);
- колесо (×1, движок вращает и копирует на 4 места);
- ноги экипажа: лист из 8 кадров ходьбы, 4 пары ног в ряд.

**Состояния корпуса:** целый, повреждён (дыры в кровле, торчащие доски), горит (обугленные края + отдельный спрайт пламени), разрушен (обломки на земле).

**Технические требования:**
- Размер корпуса: **480 × 300 px**.
- В `siege_ram.json`: ось подвеса бревна, центры 4 колёс, точка удара (передний край головы бревна).

**Критерии приёмки:**
- [ ] Собранный в Godot таран выглядит цельным: бревно не «висит в воздухе», колёса стоят на земле.
- [ ] Видно, что стрелы его плохо берут (крыша из шкур выглядит надёжной): это подсказка игроку применять огонь и пушки.
- [ ] Горящее состояние сразу читается.
- [ ] Цвет команды: вымпел или раскрашенный щит на передней стенке навеса (маска R).

---

## 8. Пикинёр

**Промпт (референс в полный рост):**
```
2D game character, transparent background, full body, facing right, 3/4 side view with slight top-down tilt. A 16th-century landsknecht-style pikeman: steel morion helmet with a feather plume, steel breastplate over a puffed slashed doublet with contrasting inner fabric, puffed slashed breeches, hose, flat leather shoes, short sword at the hip. Holds a long ash-wood pike upright with a leaf-shaped steel head. Neutral grey cloth where team colors will go (doublet, breeches, plume). Confident stance. Stylized hand-painted look, semi-realistic proportions (head is 1/6 of body height), dark outlines, cel shading, light from upper left. No text, no background.
```

**Лист частей (промпт):**
```
Same pikeman as reference, separated into cut-out animation parts laid out on a transparent sheet with spacing between parts: head with helmet, torso with breastplate, pelvis with breeches top, near upper arm, near forearm, near hand, far upper arm, far forearm, far hand, near thigh, near shin, near foot, far thigh, far shin, far foot, pike as a separate straight object, sword with scabbard. Joints drawn with rounded overlapping ends. Far limbs 10-15 percent darker. Identical style, colors and line weight as the reference.
```

**Анимации, которые соберём из частей в Godot:**
`idle` (дыхание, пика вверх), `walk`, `brace` (пика опущена вперёд, упор, для каре против конницы), `thrust` (удар вперёд из опущенной позиции), `hit` (вздрагивает), `death` (падает назад, пика выпадает).

**Технические требования:**
- Рост 128 px; холст референса **320 × 384 px** (с запасом под пику).
- `unit_pikeman_parts.json`: для каждой части её прямоугольник на листе + точка вращения (сустав) + родительская часть.
- Маска команды для референса и для листа частей.

**Критерии приёмки:**
- [ ] **Тест силуэта:** залитый чёрным и уменьшенный до 32 px пикинёр всё ещё отличается от аркебузира (пика и шлем).
- [ ] Собранные части полностью совпадают с референсом (разница не больше 2 px).
- [ ] В позе `brace` на сгибах нет дыр и разрывов.
- [ ] После перекраски маской в синий/белый и в красный/жёлтый оба варианта выглядят естественно, без грязных краёв.
- [ ] Рост ровно 128 px.

---

## 9. Аркебузир

**Промпт (референс в полный рост):**
```
2D game character, transparent background, full body, facing right, 3/4 side view with slight top-down tilt. A 16th-century arquebusier: open steel morion or soft slouch hat with a feather, padded slashed doublet with contrasting inner fabric, bandolier with wooden powder flasks ("apostles") across the chest, powder horn, puffed breeches, hose, leather shoes. Holds a matchlock arquebus with a smoking slow-match cord at the lock, a forked musket rest in the other hand. Neutral grey cloth where team colors will go (doublet, breeches, hat feather). Stylized hand-painted look, semi-realistic proportions (head is 1/6 of body height), dark outlines, cel shading, light from upper left. No text, no background.
```

**Лист частей:** как у пикинёра, плюс аркебуза отдельно, сошка отдельно, шомпол отдельно.

**Эффекты (отдельный лист, покадрово, это делать кадрами можно):**
```
2D game VFX sprite sheet, transparent background, 8 frames in a row, 128x128 each: muzzle flash and black-powder smoke from a matchlock arquebus fired to the right. Frame 1-2 bright yellow-orange flash, frames 3-8 a puff of thick white-grey smoke expanding and fading. Stylized hand-painted look matching a cel-shaded 2D strategy game. No text.
```

**Анимации в Godot:** `idle`, `walk`, `aim` (кладёт ствол на сошку), `fire` (отдача), `reload` (длинная: шомпол, порох из «апостола»), `hit`, `death`.

**Технические требования:** как у пикинёра; холст **320 × 256 px**. В JSON: точка дула (оттуда вылетают пуля и дым).

**Критерии приёмки:**
- [ ] Тест силуэта на 32 px: отличается от пикинёра (горизонтальное ружьё, шляпа или морион без пики).
- [ ] Дым при выстреле крупный и заметный (это главный «вкус» эпохи), но не закрывает соседей больше чем на 1 секунду.
- [ ] Перезарядка читается как перезарядка (игрок должен понимать, почему аркебузир сейчас не стреляет).
- [ ] Остальное — как у пикинёра.

---

## 10. Фон (параллакс)

**Промпт:**
```
2D game background layers for a side-view castle siege game, 3840x1080 each, horizontally tileable. Layer 1: overcast sky with soft warm light from upper left. Layer 2: distant blue-grey rolling hills with a tiny far village and church spire. Layer 3: nearer green hills with clumps of trees and a winding road, transparent above the hills. Stylized hand-painted look, low contrast and desaturated compared to gameplay objects, so units and buildings stand out. No text.
```

**Критерии приёмки:**
- [ ] Три отдельных PNG; слои 2 и 3 с прозрачным верхом.
- [ ] Бесшовные по горизонтали.
- [ ] Фон заметно **бледнее и менее контрастен**, чем стена и юниты.

---

## 11. Общий чек-лист приёмки всего набора

Прогоняем в Godot на тестовой сцене (её сделаю я, когда арт будет готов):

1. **Свет:** у всех объектов тень с одной стороны.
2. **Масштаб:** пикинёр рядом с воротами, стеной, тараном выглядит правдоподобно по размерам.
3. **Читаемость на отдалении:** камера на минимальном зуме (≈0.4×), 100 своих и 100 вражеских юнитов: стороны различаются мгновенно.
4. **Цвета команд:** 4 разные геральдики (синяя/белая, красная/жёлтая, зелёная/чёрная, фиолетовая/серебряная) выглядят аккуратно на всех юнитах.
5. **Альфа:** на чёрном и на ярко-розовом фоне нет каймы ни у одного спрайта.
6. **Стыки:** стена + ворота + башня + стена собираются без швов.
7. **Нет текста, логотипов, водяных знаков**, нет копирования стиля или объектов из чужих игр.

---

## Порядок работы

1. Стилевой кадр (п. 1). Утверждаем стиль или правим промпт.
2. Пикинёр (п. 8): проверяем подход с частями на одном юните.
3. Если части собираются нормально, делаем аркебузира, стену, ворота, башню, таран, текстуры, фон.
4. Если вырезка не получается (части не совпадают), переходим на покадровые листы: 8 кадров `walk`, 6 `attack`, 6 `death`, 4 `idle` на юнита, каждый кадр на холсте одного размера, ступни на одной линии.

---

## Итерация 1 стилевого кадра — разбор (2026-11-19)

**Вердикт: стиль принят как основа.** XVI век читается сразу (морионы, разрезные камзолы,
пики, аркебузы с дымом), стороны различаются мгновенно (сине-белые против красно-жёлтых),
фон спокойный и не спорит с юнитами, масштаб человек/стена/ворота совпадает с брифом.

**Исправить во второй итерации:**
1. **Бойцы на стене стоят на зубцах в полный рост.** Нужно: виден деревянный боевой ход за
   парапетом, бойцы стоят на нём и видны по пояс. Для этого стене нужен лёгкий наклон
   сверху (сейчас она нарисована строго фронтально, а земля — под углом).
2. **Одна пика на целую шеренгу.** У каждого пикинёра должна быть своя пика (типичный
   артефакт генерации). Для спрайтов это критично.
3. **Таран похож на рыночную повозку с тентом.** Нужно: дощатая крыша, покрытая мокрыми
   шкурами и обвязанная верёвками, видно бревно на цепях внутри, видны ноги экипажа.
   Цвет команды — вымпел или раскрашенный щит, а не весь тент.
4. Нет флажка на шпиле башни (место для цвета команды).

**Не трогать:** палитру, свет, фон, детализацию камня, цвета команд и форму ворот.

**Промпт-добавка для итерации 2:**
```
Slight top-down tilt also applies to the castle wall: the wooden wall-walk behind the
crenellated parapet is visible, and the arquebusiers stand on the wall-walk behind the
parapet, visible from the waist up. Every pikeman holds his own separate pike. The
battering ram is a wooden shed on wheels with a sloped plank roof covered with wet rawhide
and rope lashings, a heavy log ram with iron head hanging on chains inside, crew legs
visible under the shed, a small red-and-yellow pennant on the front. A small team-colored
pennant flies on the tower roof spike.
```
