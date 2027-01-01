# Иллюстрации дорожных сцен

Игровая вставка, а не снимок карты: оригинальная живопись для сюжетной карточки. Рисунок
не показывает достоверный исход битвы, не заменяет точный текст и не вводит новых имён,
знамен или принадлежности мест. Сюжетные решения всё так же применяет игровой фасад.
На узком экране вставку можно скрывать, не теряя кнопок и смысловой информации.

| Текстура | Карточки | Мотив | Байты |
|---|---|---|---:|
| `assets/art/strategy/ui_story_fork.webp` | Развилка, сверка обоза | Две колеи расходятся от одной грязной дороги; за ними лес и открытый склон | 67 726 |
| `assets/art/strategy/ui_story_river.webp` | Речные события после боя | Пост, каменный переход над тихой водой и крытая дорожная телега | 70 628 |
| `assets/art/strategy/ui_story_quarry.webp` | События у каменоломен после боя | Выработанные ступени камня, ряд заготовок, деревянное подъёмное приспособление | 72 410 |

Палитра: холодный серый воздух, тёплая охра камня, оливковый лес, умбра
размокшей колеи и скромный свет. Оформление текста и рамок остаётся раздельным от изображения.

## Изготовление

Новый оригинальный мастер направления создан инструментом ImageGen без внешних исходников
и без пересборки стороннего изображения. Иллюстрация не является утверждением о точной
географии. Уменьшена из мастера 1774×887 в 768×384 фильтром Lanczos, экспорт RGB WebP
quality 84 / method 6; прозрачность не нужна. Значения для повторного экспорта хранятся
в `tools/art/strategy/ui_story_bake.py`.

```sh
python tools/art/strategy/ui_story_bake.py \
  --preview ./vignette-contact.png
```

Репозиторный редактируемый мастер в точном игровом кадрировании: `tools/art/strategy/ui_story_fork.png.source`, RGB PNG 768×384 без потерь (всего 557191 Б); SHA-256:
`92911edd037278a36c0b998452169f22b750906a7ce9406fde5fc19cb62bde80`. Расширение .source не даёт Godot импортировать этот файл как ещё одну текстуру. Экспортные пресеты исключают tools/*. Повторное получение из этого мастера даёт WebP байт-в-байт.

Имя полного мастера ImageGen: `ui_story_fork_source.png`. Контрольная сумма SHA-256 мастера:
`b77fb60956b975cd2fdbec4ce68b8bd18513ecec3f4e4746bcd2fc605e221cc3`.
Контрольная сумма SHA-256 текстуры:
`660353187dacdb79539c2388b5bd439262460ba1d650a4a4c5031685114932ec`.

### Запрос к ImageGen: развилка

Original 16th-century low fantasy historical strategy game environment painting, subdued Black Day palette of weathered umber, olive/sage greens, pale limestone, dark oak, slate blue, warm gray light, tactile layered oil/gouache brush marks, restrained aged canvas, no modern objects, no idealized fantasy, no glowing magic, no photo look. The art will be a wide 2:1 768x384 dialog vignette: aim for a wide landscape, keep the coherent main subject inside the central 70% width and 58% height so a 2:1 center crop works and silhouettes remain legible at 350px wide. Do not add frame, typography, signage, heraldry, UI, graphics, watermarks or readable words. Original generic ambience only, no named characters, no implication of a battle outcome. Scene: the west fork after the evacuation, a quiet and anxious decision point. A damp cart track begins in the foreground and splits into two obviously distinct rutted lanes around a low patch of grass and stones at mid-depth, one bends into low dark-olive woodland, the other crests a muted open slope. Low-angle view from the road, wet hoofprints and cartwheel traces, ragged ferns and a few tawny beech leaves, pale cold overcast light catching the two lanes. Calm landscape with no people, no visible castle destruction, no signpost, no cart, no silhouettes of armies. Dominant visual read the Y-shaped roads and moody shadows; crop-safe fork center. Do not draw a map, make it an atmospheric painting from ground level.



### Запрос к ImageGen: речная застава

Original 16th-century low fantasy historical strategy game environment painting, subdued Black Day palette of weathered umber, olive/sage greens, pale limestone, dark oak, slate blue, warm gray light, tactile layered oil/gouache brush marks, restrained aged canvas, no modern objects, no idealized fantasy, no glowing magic, no photo look. The art will be a wide 2:1 768x384 dialog vignette: aim for a wide landscape, keep the coherent main subject inside the central 70% width and 58% height so a 2:1 center crop works and silhouettes remain legible at 350px wide. Do not add frame, typography, signage, heraldry, UI, graphics, watermarks or readable words. Original generic ambience only, no named characters, no implication of a battle outcome. Scene: a quiet unnamed river post and a passing cart. Elevated side view: blue-green shallow river sweeps diagonally through the frame beneath a humble low weathered stone crossing, one small timber-and-canvas supply wagon on the far approach, reeds, gentle ripples, minor stone watch post with small timber eaves guarding the near bank. Lead with river reflection and crossing; keep the small post and cart visually distinct and adjacent rather than far apart. Veiled late-afternoon light, reeds lit soft amber, cool shadow behind the limestone. No armies, weapons, battle, fire, bodies, named emblems, displayed gold or supplies, no identified characters. Not a monumental castle or steep bridge; ordinary frontier transport scale.


### Запрос к ImageGen: каменоломня

Original 16th-century low fantasy historical strategy game environment painting, subdued Black Day palette of weathered umber, olive/sage greens, pale limestone, dark oak, slate blue, warm gray light, tactile layered oil/gouache brush marks, restrained aged canvas, no modern objects, no idealized fantasy, no glowing magic, no photo look. The art will be a wide 2:1 768x384 dialog vignette: aim for a wide landscape, keep the coherent main subject inside the central 70% width and 58% height so a 2:1 center crop works and silhouettes remain legible at 350px wide. Do not add frame, typography, signage, heraldry, UI, graphics, watermarks or readable words. Original generic ambience only, no named characters, no implication of a battle outcome. Scene: the unnamed quarry outpost, a sheltered stone-cutting yard under gray ochre layered rock. Elevated view from inside a rocky bend, main ledges pictured diagonally left-to-right uphill; stacked chipped blocks and one humble hand-operated weathered timber lifting frame near foreground, sparse pine and grasses, shadowy low retaining wall farther back. Muted reddish limestone fissures and worn ropes, overcast shafts of natural light, air feels heavy and still. No giant industrial machinery, no battle damage, no fire, no carts or visible people, no flags or invented palace. Main visual read the pale cut faces and compact rough timber frame, strongly different rhythm from the two open landscape vignettes.


### Контрольные суммы трёх вставок

| Ассет | Оригинал ImageGen, SHA-256 | PNG .source, SHA-256 | WebP, SHA-256 |
|---|---|---|---|
| fork | `b77fb60956b975cd2fdbec4ce68b8bd18513ecec3f4e4746bcd2fc605e221cc3` | `92911edd037278a36c0b998452169f22b750906a7ce9406fde5fc19cb62bde80` | `660353187dacdb79539c2388b5bd439262460ba1d650a4a4c5031685114932ec` |
| river | `218f6a49245691c5bb1217417b24baba43b81238b4bf9d331de96093c339ad7b` | `70bc95e9bcf93581e47fe81fff583479dd5cb063874270927cba5d568608d463` | `0b25cca2208417846e4f8c1447e6f32f403cf97feb10c5e795838f0bffc198b7` |
| quarry | `4d4dde91399c725d4b45030253caf9d00aa2051fe7da36b72bb78f38c8909754` | `9f7bf59cbbcac41cffb98390b517bea18daef7f17587faacdb37ad92f874c728` | `79c7e91aaace53b6a795047d3ff96e2dc2158567c11cb6770f3445c875cc634c` |

Повторное запекание всех трёх WebP из репозиторных PNG: совпали 3/3 байт-в-байт. Изолированная загрузка Texture2D в Godot 4.7.2: 3/3, ошибок импорта нет. Технический контакт-лист и import-check не являются скриншотами игры.
