# Задача для Кодекса: город, наёмники и чистка старой графики (0.17.0)

Исполнитель — Кодекс (арт + подключение к коду). Работай по навыку
`.agents/skills/black-day-visual-production/SKILL.md` (этапы «силуэт → тон → аниматик →
чистовой арт → Godot», приёмка в игровом кадре) и по разделу «Арт» в `AGENTS.md`: файлы — в
`assets/art/<категория>/` с именами из этой задачи, источник и лицензия каждого — строкой в
`assets/CREDITS.md`, чужие ассеты не берём за образец, если лицензия это запрещает.

Общие правила рисунка — как в `docs/art/MODULAR_CITADEL.md` и
`docs/art/SETTLEMENT_AND_CAMP.md`: фронтальный фасад с видимой крышей, свет сверху-слева,
прозрачный фон (левый верхний пиксель прозрачный), рисовать в 2× от игровой ширины, PNG с
альфой. Эталон стиля — текущий игровой кадр двора (рынок, кузница, лазарет, казармы).

Каждый пункт сдаётся так: рисунок → подключение в коде → тест → снимок «до/после» с одинаковой
камерой (см. «Как проверять» в конце). Пока рисунка нет, игра показывает заглушку, поэтому
пункты независимы — их можно сдавать по одному.

## Что нашлось при разборе графики (30.11.2026)

| Что | Где в коде | Проблема |
|---|---|---|
| Таран: `siege_ram_0..3.png`, `siege_ram_crew.png`, `siege_ram_log.png`, `siege_ram_wheel.png` | `FortressArt.ram` | Самые старые плоские рисунки первого среза (2–7 КБ, заливки без фактуры) — рядом с живописными машинами `engines/` выглядят чужими |
| Лестница `prop_siege_ladder.png` (104×576, 1 КБ) | `SiegeView._ladder` | Плоская заливка; растягивается на всю высоту стены |
| Подкоп (`dig`), подрыв и подрыв ворот (`blast`, `gate_blast`) | `SiegeView._silhouette` | Нарисованы кружками и линиями прямо в коде |
| Разрушенная машина | `SiegeView._machine` | Тёмный кружок 7 px вместо обломков |
| Значки «Ворота» и «Стена» в интерфейсе | `UiIcons.GATE_ART`, `UiIcons.WALL_ART` | Берут старые `fortress/bld_gate_0.png`, `bld_wall_segment_0.png` первого среза, хотя в бою давно `fortress/stonewatch/` |
| Дом, каменоломня, ристалище, школа лука и пороха, Школа войны | `CitadelBuildings.BUILDINGS`, `UiIcons.BUILDING_ART` | Заглушки (доходный дом, кузница, казармы, гильдия, казармы) — бриф `SETTLEMENT_AND_CAMP.md` не выполнен |
| Шатры и постройки лагеря врага | `SiegeView._machine` (`camp`) | Один общий `camp.png` на всё |
| Уровни построек | `CitadelBuildings._building` | Дом (3 уровня), замок (2 ранга) и новый рынок 2-го ранга рисуются одной и той же картинкой |
| Уровни башен 2 и 3 | `TowerArt.scale_for` | Отличие только в масштабе (+5,2% за уровень); 14 видов башен делят 7 ячеек атласа `grounded/towers.png` (пушка = мортира = бомбарда = аркебуза, мороз = магическая, огонь = смола, ловчая = дозорная) |
| Летуны (гарпия, виверна, дракон) | `FlyerArt` | Рисуются из эталонных листов `units/unit_*_ref.png`, без маски цвета команды |
| Небо и горы открытого поля `terrain/far.png`, `near.png` (3840×1080, 25–41 КБ) | `BattleLandscape.paint` | Почти однотонные силуэты, на широком экране видно растяжение |
| Кладка под полем `terrain/masonry.png` (1024², 13 КБ) | `BattleLandscape.paint` | Мыльная плитка, повтор читается |
| Старые разборные атласы `units/unit_pikeman_parts*`, `unit_arquebusier_parts*` | `SliceRig` | Остались от первого среза; все пешие уже нарисованы целиком (`units/army/`) — проверить, нужен ли ещё `SliceRig`, и убрать хвосты вместе с тестом `test_slice_art.gd`, если нет |
| Жители двора и деревни | `TownsfolkArt` | Готово (0.24.0): 12 моделей × 5 раскрасок из Blender, см. п. 4 |
| Наёмники (9 видов) | `ArmySpriteCatalog.STAND_INS` | Временно носят атласы своих «аналогов» (рутьер — ополченца и т. д.) |

## 1. Новые постройки двора

Файлы — `assets/art/fortress/citadel/`. Места по умолчанию — третий ряд за домами
(`CitadelBuildings.TOWN_ROW`, `CampaignBuildings.DEFAULT_PLOTS`): собор, оружейная, лагерь. Ширина в игре 108 px (казармы 136), рисовать в 2×.

| Файл | Что | Промпт (англ.) | Приёмка |
|---|---|---|---|
| `cathedral.png` | Собор (новая постройка, 150 золотых: мораль, защита от нежити, налоги) | `small stone cathedral of a frontier keep, tall gothic gable with a rose window, a squat bell tower with a bell, buttresses, slate roof, front elevation, hand-painted, transparent background` | самая высокая постройка двора после замка, читается колокольня; не путается с гильдией магов (никаких рун и свечения) |
| `armory.png` | Оружейная | `stone armory with a heavy oak door, racks of spears and crossbows under a lean-to, stacked shields and a barrel of arrows, front elevation, hand-painted, transparent background` | отличается от кузницы: без горна и дыма, оружие на стойках видно издалека |
| `mercenary_camp.png` | Лагерь наёмников | `mercenary camp inside a castle yard: two patched tents with foreign banners, a pay table with a coin chest, a weapon rack, front elevation, hand-painted, transparent background` | беднее и пестрее построек замка; не путается с лагерем врага (`camp.png`): знамёна свои, сундук с монетами |
| `market_2.png` | Рынок 2-го ранга (с лавкой редких товаров) | тот же рынок, что `market.png`, плюс `a covered stall with books, powder kegs and rolled mason's plans` | силуэт и опорная точка совпадают с `market.png`, добавлена лавка справа |

**Подключение.**
- `CitadelBuildings.BUILDINGS`: `"cathedral"`, `"armory"`, `"mercenary_camp"` сейчас стоят
  заглушками (гильдия, кузница, казармы) — заменить на свои файлы.
- Рынок 2-го ранга: в `CitadelBuildings._building` выбирать `market_2.png`, когда
  рынок улучшен. Уровень постройки в бою (`SiegeBuilding`) не хранится, но во двор уже
  приходит словарь построек кампании: параметр `_buildings` у `CitadelBuildings.courtyard`
  (сейчас не используется) — это `CampaignState.buildings` со счётчиками уровней
  (`"market": 2`, `"house": 1..3`, `"castle": 1..2`). Значение бывает `true` у старых
  сохранений — читай через `DataConvert.to_int` (`true` → 1).
- `UiIcons.BUILDING_ART`: значки тех же трёх построек.
- Тест: в `tests/unit/test_citadel_view.gd` — у каждой постройки из `CampaignState.BUILDINGS`
  своя картинка (никаких общих файлов, кроме сознательно общих: замок).

## 2. Уровни построек (визуал 2-го и 3-го уровня)

| Файл | Что | Приёмка |
|---|---|---|
| `house.png`, `house_2.png`, `house_3.png` | Дом поселенцев 1–3 (бриф дома — `SETTLEMENT_AND_CAMP.md`) | каждый следующий выше и шире на этаж/пристройку; опорная точка общая |
| `keep_rank_1.png`, `keep_rank_2.png` (`fortress/grounded/`) | Улучшения замка | накладки поверх `keep.png` (флаги и машикули на 1-м, вторая башенка и знамя на 2-м) с той же опорной точкой, рисуются после замка в `StonewatchStructures.keep_at` |
| `quarry.png`, `tiltyard.png`, `school.png`, `war_school.png` | Постройки 0.16.0 | бриф `SETTLEMENT_AND_CAMP.md`; Школа войны — `stone hall with a sand table, banners of past campaigns and a training yard with pells` |
| `towers_level_2.png`, `towers_level_3.png` (`fortress/grounded/`) | Надстройки башен | атлас в той же сетке, что `towers.png` (`TowerArt.CELL` 360×492, опора `FOOT`): на 2-м — окованные зубцы и вымпел, на 3-м — ещё и навес, прапор, огни; рисуются поверх башни по уровню (`entry.level`) |

Подключение: `CitadelBuildings._building` (дом по `buildings["house"]`), `TowerArt` (накладка по
`entry.level`, тени не трогать), `StonewatchStructures.keep_at` (ранг замка). Тест: картинка по
уровню выбирается и существует.

Отдельной строкой — **свои ячейки башням, которые сейчас делят атлас**: мортира, бомбарда,
аркебуза, морозная, огненная, ловчая (по одной новой ячейке в `towers.png` или по своему
файлу, как `TowerArt.OWN` у катапульты и баллисты).

## 3. Наёмники (9 видов, новые юниты 0.17.0)

Атласы в формате армии (`docs/art/LIVING_ARMY.md`, `CAVALRY.md`): клетка 192×144, опора
(64, 121), 6 кадров в ряд; пешие — 7 рядов (IDLE, WALK, READY, ATTACK, RELOAD, HIT, DEATH),
конница — 8 (ещё галоп). К каждому — маска цвета команды `unit_<id>_mask.png` того же размера.
Файлы: `assets/art/units/army/unit_<id>_atlas.png` и `unit_<id>_mask.png`.

Общая примета наёмников: пёстрая, разномастная одежда, своя (не наша и не вражеская) гамма в
серых зонах маски, у каждого — кошель или монеты на поясе.

| id | Кто | Ветвь, ранг (аналог) | Промпт (англ.) |
|---|---|---|---|
| `routier` | Рутьер | мечи, 1 (ополченец) | `ragged free-company soldier with a falchion and a dented kettle hat, patched gambeson` |
| `hobelar` | Хобелар | конница, 1 (конный разведчик) | `light horseman on a small sturdy pony, padded jack, short spear and round shield` |
| `longbowman` | Длиннолучник | стрелки, 2 (лучник) | `longbowman with a bow taller than himself, arrows stuck in the ground before him, brigandine` |
| `gallowglass` | Галлоглас | древковые, 2 (биллист) | `tall axe-man with a long two-handed sparth axe, mail shirt to the knees, conical helmet` |
| `arbalester` | Арбалетчик-генуэзец | стрелки, 3 (арбалетчик) | `crossbowman in a quilted coat with a big steel crossbow and a pavise strapped on his back` |
| `stradiot` | Страдиот | конница, 3 (рейтар), метает дротики | `balkan light cavalryman with javelins and a long lance, tall felt hat, sabre at his side` |
| `landsknecht` | Ландскнехт | мечи, 4 (двуручник) | `landsknecht with a huge two-handed sword, slashed puffed sleeves, feathered beret` |
| `janissary` | Янычар | стрелки, 4 (аркебузир) | `musketeer of an eastern guard corps with a long matchlock and a tall white felt cap` |
| `cuirassier` | Кирасир | конница, 5 (жандарм) | `heavy cavalryman in blackened three-quarter armour, closed helmet, long pistols and a broadsword` |

**Подключение.** В `src/view/art/army_sprite_catalog.gd` убрать вид из `STAND_INS` и добавить
в `KINDS` (конницу — ещё и в `CAVALRY`). Тест `test_each_unit_definition_has_its_own_rendered_sprite`
сам потребует атлас у вида без заглушки; `test_ground_units_have_complete_imported_atlases`
проверит размер и маску. Значок найма (`UiIcons.unit`) появится сам.

## 4. Жители двора и деревни — готово (0.24.0)

Жители ходят по двору (`src/view/art/townsfolk_layer.gd`) и по деревне (`village_life.gd`):
торгуются, носят воду, мешки и корзины, болтают, молятся, работают; при штурме прячутся.
Рисует их `TownsfolkArt` по листам, запечённым в Blender (`tools/art/bake_townsfolk.py`).

**Двенадцать людей** (номер модели — порядок в листе): ремесленник с молотом (0), торговка с
метлой (1), крестьянин в соломенной шляпе с мотыгой (2), монах с лопатой (3), каменотёс с
киркой (4), старик с посохом (5), бюргер с доской для письма (6), девушка с серпом (7), пекарь
с лопатой для хлеба (8), старуха с выбивалкой (9), мальчишка с палкой (10), лесоруб с топором
(11). У каждого **пять раскрасок** (крашеная шерсть и лён, разные волосы и кожа).

| Файл | Что |
|---|---|
| `assets/art/units/townsfolk/townsfolk_MM_C.png` | модель `MM` (00–11), раскраска `C` (0–4) |
| `assets/art/units/townsfolk/townsfolk_loads.png` | ноши: мешок, ведро, корзина (3 клетки) |

Формат листа: клетка 132×162 (плотность 3, в игре 44×54), опора (66, 144), 8 кадров в ряд,
6 рядов по `TownsfolkArt.Pose`: STAND, WALK, RUN, TALK, WORK (удар своим инструментом), PRAY.
Фигура смотрит на восток и на треть к камере; на запад её отражает код. Вариант жителя —
`модель × 5 + раскраска`; `TownsfolkArt.pick` выбирает рабочих (каменоломня) из `WORKERS`,
остальных — по весам `MEETS` (монах встречается реже). `TOP` — высота макушки (где корзина,
как висит мешок), замерена по листам; поменяли модель — перемерьте.

Пересборка: `blender -b -t 4 -P tools/art/bake_townsfolk.py -- --model=N --colour=C`
(`-- --loads` — ноши), лист для обзора — `python3 tools/art/bake_townsfolk.py --contact=PATH`,
как их рисует игра — `tools/townsfolk_shot.gd`. Тест: `tests/unit/test_townsfolk_art.gd`.

## 5. Прочие правки графики

1. **Таран и лестница** — перерисовать в живописи `engines/`: таран с навесом, бревно,
   колёса и расчёт (`FortressArt.ram` читает 4 состояния повреждения), лестница —
   деревянная, с перекладинами и крюками, не растягивающаяся по фактуре (тайлить по высоте).
2. **Подкоп и подрыв** — спрайты вместо кружков в `SiegeView._silhouette`:
   `engines/mine_cart.png` (тачка с землёй и опорами), `engines/powder_keg.png` (бочонок с
   фитилём, для ворот — связка бочонков).
3. **Обломки машин** — `engines/wreck_small.png`, `engines/wreck_large.png` вместо кружка.
4. **Значки ворот и стены** в `UiIcons` — с `fortress/stonewatch/`, старые `fortress/bld_*`
   первого среза после этого удалить, если на них больше ничего не ссылается.
5. **Лагерь врага** — бриф `SETTLEMENT_AND_CAMP.md` (шатры 6 ветвей, надстройки уровней,
   постройка лагеря, частокол).
6. **Открытое поле** — `terrain/far.png`, `near.png`: дальний и ближний планы с деталями
   (леса, холмы, дым деревень), без видимого растяжения на 21:9; `masonry.png` — кладка с
   читаемыми швами без явного повтора.
7. **Летуны** — свои атласы и маски вместо эталонных листов `units/unit_*_ref.png`.

## Как проверять

```bash
godot --headless --path . --import
tools/lint.sh && tools/run_tests.sh
# двор утром, крупно, без интерфейса:
xvfb-run -a godot --path . --rendering-driver opengl3 -- --screenshot=/tmp/court.png \
    --screenshot-view=-420,-120,1.6 --screenshot-clean
```

Снимок «до» и «после» с одинаковыми `--screenshot-view` приложи к коммиту (или в описание
ветки). Отдельно — снимок двора с 24 жителями и рынком 2-го ранга (кампания, утро 2-го дня).


## Набор улучшенных построек · 4 декабря 2026

Дом получает пристройку на 3–4 уровнях и высокий фронтон на 5–6 уровнях. У рынка второго
ранга справа появляется лавка с синим навесом, книгами и припасами. Точка опоры основного
фасада и игровые участки сохраняются. Значки крепости, ворот и стены используют ресурсы
замка и атласов, которые рисуют укрепления в бою.

Критерий проверки — форма дома и лавка видны на зумах 1,05 и 0,65, при дневном и ночном
освещении. Контрольная сцена — двор Вороньей крепости, сид 1026, тик 0, окно 1600×900.
Положение двора и камеры одинаково при сравнении уровней в Godot 4.7.2 GL Compatibility.
В контрольном кадре на Mesa llvmpipe на зуме 1,05 счётчик показал 227 вызовов отрисовки
днём и 272 ночью в обеих версиях. На зуме 0,65 получены 229 и 274. Результат относится
к контрольному кадру, частота кадров на целевом оборудовании отдельно не замерялась.
