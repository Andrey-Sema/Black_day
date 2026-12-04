# Арт-бриф: поселение замка и лагерь врага (0.16.0)

Для Codex. Общие правила (камера, свет, обводка, масштаб) — как в `MODULAR_CITADEL.md`:
фронтальный фасад с видимой крышей, прозрачный фон, свет сверху-слева, ширина постройки
в игре 108 px (рисовать в 2×, PNG с альфой, левый верхний пиксель прозрачный).

В мире и интерфейсе у ристалища и школы есть свои спрайты. Для дома и каменоломни
остаются заглушки (`CitadelBuildings.BUILDINGS`, `UiIcons.BUILDING_ART`): доходный дом
под сланцем и кузница соответственно. `camp.png` служит общим рисунком лагерных построек
и целым шатром баронов. У шатров баронов и Империи есть три визуальных состояния.

## Постройки замка — `assets/art/fortress/citadel/`

| Файл | Что | Промпт (англ.) | Приёмка |
|---|---|---|---|
| `house.png` | Дом поселенцев | `small two-storey timber-framed townhouse with a tiled roof, washing line and a bench at the door, medieval keep courtyard, front elevation, hand-painted, transparent background` | отличается от доходного дома: ниже, беднее, дымок из трубы |
| `quarry.png` | Каменоломня | `small stone quarry yard with a wooden crane, cut blocks stacked on pallets, a cart and chisels, front elevation, hand-painted, transparent background` | читается как «камень и подъёмник», без кузнечного горна |
| `tiltyard.png` | Ристалище | `jousting tiltyard with a wooden barrier, striped lance rack, small spectator stand with banners, front elevation, hand-painted, transparent background` | длинная низкая постройка, полосатые копья, флажки цвета команды (серые зоны) |
| `school.png` | Школа лука и пороха | `archery and musketry school, wooden shed with straw targets, a rack of bows and arquebuses, a small powder barrel, front elevation, hand-painted, transparent background` | мишени видны, бочонок пороха маленький и не похож на склад |

## Лагерь врага — `assets/art/fortress/camp/`

У баронов широкий полосатый полог с ритмом кольев, у Империи узкий высокий шатёр
с треугольным входом на светлых растяжках. После потери трети прочности контур
частично обрушивается. В руинах у обоих остаются обрывки характерной ткани и опоры.

| Файл | Что | Промпт (англ.) | Приёмка |
|---|---|---|---|
| `tent_swords.png` … `tent_monsters.png` | Шатры шести ветвей (мечи, древковые, стрелки, конница, маги, чудовища) | `large canvas war pavilion with a pennant, weapon rack in front showing {swords / pikes / bows / lances / staves / bones and clubs}, siege camp, front elevation, hand-painted, transparent background` | один силуэт шатра, ветвь читается по стойке с оружием и цвету вымпела; ширина в игре 112 px |
| `tent_level_2.png`, `tent_level_3.png` | Надстройки улучшенного шатра | `extra banner pole and a reinforced canopy layer for a war pavilion, transparent background` | накладываются поверх шатра, не меняя его опорную точку |
| `camp_works.png` | Постройка лагеря (кузня, лазарет, склад и т. д. — одна общая) | `rough field workshop: canvas lean-to over crates, barrels and a portable anvil, siege camp, front elevation, hand-painted, transparent background` | беднее и временнее построек замка |
| `stakes.png` | Частокол лагеря | `short row of sharpened wooden stakes driven into the ground at an angle, transparent background` | около 60 px в игре, вдвое скромнее кольев замка |
