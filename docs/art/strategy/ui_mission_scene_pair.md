# Иллюстрации северного и южного дорожных боёв

Контекстные вставки для реального широкого экрана выбора / подготовки дорожной миссии
в экспериментальной главе. Не изображают уже состоявшийся исход боя и не определяют
геометрию тактической сцены. Не вводят названий, канонических гербов или новых персонажей.
На узком экране интерфейс вправе скрыть вставку, сохранив подготовку, цены и кнопки.

Визуальный мотив северной дороги — закрытый лес, сырой путь, безымянные дальние силуэты,
которые преграждают его. Южный маршрут — открытые осенние поля, две крытые телеги и
безымянные сопровождающие на пути к укрытию. Это не точный инвентарный учёт и не
подтверждение прибытия обоза; он остаётся в игровом состоянии. Основа — существующие
описания `road_bandits` и `road_escort` в `data/strategy_expanded.json`.

Все изображения RGB WebP 768×384, 2:1, оригинальная живопись ImageGen без внешних
исходников, тематика землисто-оливковая и умбровая с общей картой и сюжетными вставками.

| Ассет | Миссия | Файл WebP, Б | Нормализованный PNG .source, Б |
|---|---|---:|---:|
| `ui_mission_scene_bandits.webp` | `road_bandits` | 68,430 | 557,303 |
| `ui_mission_scene_escort.webp` | `road_escort` | 53,540 | 514,374 |


## Пересборка

Полный созданный мастер PNG 1774×887 уменьшен Lanczos до 768×384. Редактируемые
нормализованные RGB PNG под `tools/art/strategy/ui_mission_scene_*.png.source` не
импортируются как дополнительные текстуры и исключены из runtime-экспортов средствами
действующего `tools/*` фильтра. WebP quality 84 / method 6.

```sh
python tools/art/strategy/ui_mission_scene_pair_bake.py
python tools/art/strategy/ui_mission_scene_pair_bake.py --preview /tmp/mission-pair.png
```

Результат: 2/2 итоговых WebP побайтно воспроизведены из нормализованных source.
В Godot 4.7.2 в изолированном проекте 2/2 загрузились как Texture2D, ошибок импорта нет.
Контакт-лист: полный размер и технический центральный crop 460×150, не игровой кадр.
Отдельное реальное отображение в GL/Windows не измерялось.

## Контрольные суммы

| Ключ | Полный ImageGen PNG | PNG .source | WebP |
|---|---|---|---|
| bandits | `31e724874a8b3a3c936f88968dd00f2cfc91516a16520e825d2dcf784e496342` | `49d0bb3b7da04643f5041e26ec7bb2e5b3187147127ec8b0ff8a6d6546159034` | `2fa428ab4be2f3aa34b3e034d5a958e6dcb3002d21bfdafd38ee1c1af22486f3` |
| escort | `ef1482075caf0052c1164c478719a8401ba7a6b34e84a84f5c73691568899e02` | `8d00c4b6ffbd25d6ebdd39e2602eac98d35801c379899cb516d876f0a4a3d402` | `2e63fec370c44a2e0c31069f326284c2a811e6655290565910c2e58ceb8d6351` |

### Запрос ImageGen: bandits

Original scene illustration for a grounded 16th-century low-fantasy medieval-themed strategy game, a muted painterly Black Day look consistent with a previously painted autumnal road world: layered coarse oil/gouache brushwork, subdued wet umber, mossy olive, weathered limestone gray, gray-blue sky and dark oak, believable historical human proportions and clothing, tactful soft overcast late-day light. Wide 2:1 landscape, to be displayed as a narrow atmospheric strip. Condense the key silhouettes and visual anchor within the middle third vertically, with foreground/sky expendable. The artwork is contextual ambience BEFORE the battle and must not reveal an outcome or claim its tactical map. No text, signage, typography, UI, labels, overlays, watermark, heraldry, banners, named characters, supernatural imagery, no modern equipment, not a photograph, not a game screenshot. An isolated northern dirt track winding through a close hillside beech and pine forest, path damp with ruts and dark ochre leaves. Eye-level or only gently elevated, view from the column's distant approach. On the track in the mid-distance are a few anonymous rough-clothed medieval highwaymen, tiny human silhouettes against a clearing, standing and blocking passage without combat, visible enough to read in a thumbnail, deliberately not identified characters, no weapons detail, no heroic pose, no threatening foreground face. Narrow opening in the woods at mid-depth is the main focal point; dark masses on left and right suggest uncertainty and danger while soft gray light falls through branches. A few toppled small branches and hoofprints, not a barricade that would change game geometry. Paint a still uneasy encounter, no action or outcome.

### Запрос ImageGen: escort

Original scene illustration for a grounded 16th-century low-fantasy medieval-themed strategy game, a muted painterly Black Day look consistent with a previously painted autumnal road world: layered coarse oil/gouache brushwork, subdued wet umber, mossy olive, weathered limestone gray, gray-blue sky and dark oak, believable historical human proportions and clothing, tactful soft overcast late-day light. Wide 2:1 landscape, to be displayed as a narrow atmospheric strip. Condense the key silhouettes and visual anchor within the middle third vertically, with foreground/sky expendable. The artwork is contextual ambience BEFORE the battle and must not reveal an outcome or claim its tactical map. No text, signage, typography, UI, labels, overlays, watermark, heraldry, banners, named characters, supernatural imagery, no modern equipment, not a photograph, not a game screenshot. A small southern route convoy travels the wet open lowland lane beyond the trees. Slightly elevated view from the meadow verge, two compact authentic timber carts with bowed faded canvas hoods, one or two anonymous retinue soldiers walking alongside in modest dark gray-green cloaks over dull cloth/metal with no insignia and no weapon detail; cart drivers only if tiny, naturally proportioned. The group remains in the middle third of the composition, a small unmarked low stone-and-timber shelter farther off to suggest destination but not a claim of arrival. Reedy grasses, weak autumn sunlight on open slopes, patches of wet ground and trees in the distance; warm-gray light gently illuminates the canvas roofs and creates a cohesive open-air atmosphere. Quiet companionship and urgency rather than heroism or combat, no battle outcome, no visible cargo contents, no modern roads or vehicles.
