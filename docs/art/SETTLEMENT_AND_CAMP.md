# Арт-бриф: поселение замка и лагерь врага (0.16.0)

Для Codex. Общие правила (камера, свет, обводка, масштаб) — как в `MODULAR_CITADEL.md`:
фронтальный фасад с видимой крышей, прозрачный фон, свет сверху-слева, ширина постройки
в игре 108 px (рисовать в 2×, PNG с альфой, левый верхний пиксель прозрачный).

У описанных построек двора есть собственные рисунки в `CitadelBuildings.BUILDINGS` и
`UiIcons.BUILDING_ART`. Шатры, постройки и заграждения лагеря использует `EnemyCampArt`.

## Постройки замка — `assets/art/fortress/citadel/`

| Файл | Что | Промпт (англ.) | Приёмка |
|---|---|---|---|
| `house.png` | Дом поселенцев | `small two-storey timber-framed townhouse with a tiled roof, washing line and a bench at the door, medieval keep courtyard, front elevation, hand-painted, transparent background` | отличается от доходного дома: ниже, беднее, дымок из трубы |
| `quarry.png` | Каменоломня | `small stone quarry yard with a wooden crane, cut blocks stacked on pallets, a cart and chisels, front elevation, hand-painted, transparent background` | читается как «камень и подъёмник», без кузнечного горна |
| `tiltyard.png` | Ристалище | `jousting tiltyard with a wooden barrier, striped lance rack, small spectator stand with banners, front elevation, hand-painted, transparent background` | длинная низкая постройка, полосатые копья, флажки цвета команды (серые зоны) |
| `school.png` | Школа лука и пороха | `archery and musketry school, wooden shed with straw targets, a rack of bows and arquebuses, a small powder barrel, front elevation, hand-painted, transparent background` | мишени видны, бочонок пороха маленький и не похож на склад |

## Лагерь врага — `assets/art/fortress/camp/`

| Файл | Что | Промпт (англ.) | Приёмка |
|---|---|---|---|
| `tent_swords.png` … `tent_monsters.png` | Шатры шести ветвей (мечи, древковые, стрелки, конница, маги, чудовища) | `large canvas war pavilion with a pennant, weapon rack in front showing {swords / pikes / bows / lances / staves / bones and clubs}, siege camp, front elevation, hand-painted, transparent background` | один силуэт шатра, ветвь читается по стойке с оружием и цвету вымпела; ширина в игре 112 px |
| `tent_level_2.png`, `tent_level_3.png` | Надстройки улучшенного шатра | `extra banner pole and a reinforced canopy layer for a war pavilion, transparent background` | накладываются поверх шатра, не меняя его опорную точку |
| `camp_works.png` | Полевая кузня | Низкий навес с переносной наковальней | читается рядом с казармой на дальнем зуме |
| `works_barracks.png`, `works_infirmary.png`, `works_market.png` | Казарма, лазарет и рынок | Щиты и стойка оружия, открытые койки, полосатый навес с корзинами | различимы по силуэту и содержимому даже в сером |
| `works_guild.png`, `works_warehouse.png` | Гильдия и склад | Высокий шатёр с телескопом, двухколёсный крытый склад | читаются как разные постройки при одинаковой ширине |
| `workshop_ruins.png` | Разваленная постройка | Сломанные стойки и ткань на земле | высота силуэта меньше любой рабочей постройки той же ширины |
| `stakes_*.png` | Заграждения пяти фракций | Перекрёстные колья с вымпелом, ровный частокол со щитом, клинья с кожей, костяные дуги, заросший завал | 60 px на поле, по центру основания над точкой, где действуют колья |

Ширина каждой постройки и шатра на поле 112 px. Нижняя центральная точка спрайта служит
опорой, повреждённые постройки темнеют при половине здоровья, разрушенные становятся
низкими развалинами. Позиции целей и заграждений берутся из `CampWorks.pitch`.
Контрольный кадр — «Воронья крепость», тик 0, сид 1026, камера над лагерем, зум 1,05 и 0,65.
Приёмка включает сравнение с исходным игровым кадром, дальний зум в сером и ночную сцену
в Godot GL Compatibility. Арт-пакет относится к задаче [#51](https://github.com/Andrey-Sema/Black_day/issues/51).

## Проверка пакета лагерей

Сняты цветные кадры 1600×900 до и после, дальние кадры в сером и ночные кадры всех пяти
фракций. В проверочной расстановке стоит пять заграждений перед шатрами. Рынок повреждён,
склад разрушен. Заграждения различаются профилем, включая перекрёстные колья баронов,
ровную гребёнку империи и заросший завал зверей. В ночи мелкие детали темнее,
но сохраняется крупная форма заграждений.

Счётчики Godot 4.7.2 на Mesa llvmpipe на одном кадре показывают 262 → 287 вызовов отрисовки
днём и 307 → 332 ночью. Разница памяти текстур 2,61 МиБ. Это сравнение кадров на программном
рендерере. Оценка по шкале #51 и частота кадров на целевых видеокартах ещё не подтверждены.
