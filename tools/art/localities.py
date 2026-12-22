"""The country round every castle of the campaign: planned here once, drawn as a map with a
legend and laid out by the game from the same data.

    python3 tools/art/localities.py            # data/localities.json and docs/art/localities/*.png
    python3 tools/art/localities.py raven_keep # one map only (the data is written whole)

Field px from the middle of the castle's court: x to the east (the enemy's side), y to the
south. The battle is fought between y -832 and 832; everything here stands north and south
of it, clear of the castles' swollen side walls (tools/art/castles/plan.py) and of the two village
rows, whose houses CountrysideVillage builds and grows. src/view/art/locality.gd reads it."""
import json
import random
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/art/castles"))
import plan  # noqa: E402

DATA = ROOT / "data/localities.json"
MAPS = ROOT / "docs/art/localities"
MOST_FIELDS = 32
SPAN = 832  # half the depth of the battlefield
WEST, EAST = -1200, 3664  # the ends of the battlefield
ROW = 1760  # the village's houses stand this far north and south
SETS = {
    "farmstead": "хутор", "mill_yard": "мельница", "orchard": "сад", "grazing": "выпас",
    "gallows": "виселица и могилы", "graves": "кладбище", "caravan": "стоянка купцов",
    "stones": "стоячие камни", "watchtower": "дозорная башня", "chapel": "часовня",
    "apiary": "пасека", "ruins": "пожарище", "charred": "горелый лес", "foundry": "литейня",
    "willows": "ивы у воды", "birches": "березняк", "pines": "сосняк", "grove": "дубрава",
    "reeds": "камыши", "camp": "лагерь"}
SEASON = {"summer": (134, 148, 84), "autumn": (160, 142, 84), "ash": (122, 116, 106)}
CROPS = {"wheat": (214, 184, 92), "stubble": (190, 164, 104), "furrows": (132, 98, 66),
         "greens": (108, 144, 70), "fallow": (156, 140, 98), "ash": (92, 86, 82)}
CROP_NAMES = {"wheat": "пшеница", "stubble": "жнивьё", "furrows": "пашня", "greens": "огороды",
              "fallow": "пар", "ash": "сожжённое поле"}


def scene(title, castle, season, crops, sets, woods, *, north=1130, south=1100, pond=None,
          seed=1):
    return dict(title=title, castle=castle, season=season, crops=crops, sets=sets, woods=woods,
                forest=[north, south], pond=pond, seed=seed)


# sets: kind, x, y. woods: kind, x, y, half width, half depth.
SCENES = dict(
    raven_keep=scene(
        "Воронья крепость: сенокосы и старая дубрава", "crown", "summer",
        ["wheat", "stubble", "furrows", "wheat", "greens"],
        [("orchard", -1330, -1560), ("farmstead", 980, -1420), ("grazing", 1420, -2140),
         ("apiary", -1240, 1500), ("gallows", 1160, 1420), ("farmstead", 1900, 1480),
         ("watchtower", 2650, -1420), ("stones", 2480, 1720)],
        [("oak", 1960, -1540, 270, 170), ("oak", 3080, 1500, 330, 190),
         ("oak", -1720, 2180, 300, 160)], seed=11),
    salt_road=scene(
        "Соляной тракт: стоянки купцов и осенние перелоги", "star", "autumn",
        ["stubble", "fallow", "stubble", "furrows"],
        [("caravan", 960, -1400), ("caravan", 1300, 1430), ("farmstead", 1840, 1500),
         ("stones", 2300, -1500), ("grazing", -1300, 1540), ("graves", -1330, -1500),
         ("watchtower", 2900, -1430), ("grazing", 2500, 2000)],
        [("birch", 1600, -1700, 260, 190), ("birch", 3020, 1560, 300, 190),
         ("oak", -1750, -2160, 300, 170)], seed=12),
    white_mill=scene(
        "Белая мельница: хлеба до самого леса", "wards", "summer",
        ["wheat", "wheat", "stubble", "wheat", "furrows"],
        [("mill_yard", 1020, -1460), ("mill_yard", 1860, 1470), ("farmstead", 1080, 1450),
         ("orchard", -1330, 1540), ("grazing", -1290, -1500), ("apiary", 2450, 1480),
         ("farmstead", 2700, -1430), ("willows", 1560, -1330)],
        [("beech", 3150, -1600, 260, 170), ("beech", 3120, 1700, 300, 180)],
        pond=(1660, -1620), seed=13),
    linden_gate=scene(
        "Липовые ворота: сады, пасеки и речные ивы", "river", "summer",
        ["greens", "wheat", "greens", "furrows"],
        [("orchard", 980, -1430), ("orchard", 1420, -1700), ("orchard", 1060, 1440),
         ("apiary", 1900, -1450), ("apiary", 1540, 1440), ("farmstead", 2020, 1470),
         ("orchard", -1330, -1540), ("willows", 2480, -1360), ("chapel", -1290, 1500),
         ("grazing", 2700, 1900)],
        [("linden", 3100, -1580, 300, 190), ("linden", 3060, 1480, 290, 170),
         ("linden", -1740, 2150, 300, 170)], pond=(2580, -1650), seed=14),
    cinder_yard=scene(
        "Пепельный двор: выжженная округа", "forge", "ash",
        ["ash", "fallow", "ash", "stubble"],
        [("ruins", 980, -1420), ("ruins", 1500, 1440), ("charred", 1560, -1440),
         ("charred", 2320, 1460), ("graves", 1020, 1430), ("foundry", -1300, -1540),
         ("ruins", 2600, -1450), ("charred", -1320, 1540), ("camp", 2080, -1840)],
        [("dead", 3140, -1520, 280, 170), ("dead", 3000, 1650, 320, 190),
         ("dead", -1740, -2150, 280, 160)], seed=15),
    pale_bridge=scene(
        "Бледный мост: заливные луга и ивняк", "bridge", "summer",
        ["wheat", "furrows", "greens", "stubble"],
        [("farmstead", 1040, 1440), ("mill_yard", 1000, -1440), ("willows", 1480, -1340),
         ("willows", 2140, -1360), ("grazing", 1760, 1500), ("reeds", 2000, -1700),
         ("farmstead", 2700, -1440), ("orchard", -1330, 1530), ("grazing", -1300, -1520),
         ("graves", 2460, 1430)],
        [("willow", 3160, -1640, 260, 180), ("oak", 3080, 1540, 300, 190)],
        pond=(1790, -1600), seed=16),
    bellfoundry=scene(
        "Колокольный двор: литейни, угольные ямы, осенний лес", "bells", "autumn",
        ["stubble", "fallow", "furrows", "stubble"],
        [("foundry", 1000, -1430), ("caravan", 1080, 1420), ("chapel", -1300, -1520),
         ("farmstead", 1880, -1450), ("foundry", 1740, 1450), ("orchard", -1330, 1540),
         ("grazing", 2360, -1900), ("graves", 2380, 1440), ("watchtower", 2780, -1420)],
        [("beech", 1460, -1760, 240, 170), ("beech", 3060, 1540, 310, 190),
         ("beech", 3160, -1650, 260, 170), ("oak", -1740, 2160, 300, 170)], seed=17))

REACH = {"farmstead": (-140, -120, 250, 120), "mill_yard": (-150, -140, 240, 120),
         "orchard": (-215, -150, 235, 160), "grazing": (-150, -90, 200, 90),
         "foundry": (-190, -150, 210, 130), "caravan": (-200, -110, 200, 110)}


def box_of(kind, x, y):
    a, b, c, d = REACH.get(kind, (-150, -110, 150, 110))
    return (x + a, y + b, x + c, y + d)


def hits(a, b, room=0):
    return (a[0] - room < b[2] and b[0] - room < a[2] and a[1] - room < b[3]
            and b[1] - room < a[3])


def roads(s):
    """The village streets, and the farm roads that leave them for the enemy's end."""
    out = []
    for side in (-1, 1):
        y = side * ROW + 24
        out.append([[-1000, y], [820, y], [1500, side * 1850], [2300, side * 1810],
                    [3560, side * 1870]])
    return out


def fields(s):
    """Closes between the roads and the woods; whatever the map already holds stays."""
    dice = random.Random(s["seed"])
    taken = [box_of(k, x, y) for k, x, y in s["sets"]]
    taken += [(x - w, y - d, x + w, y + d) for _, x, y, w, d in s["woods"]]
    taken.append((-960, -2020, 960, 2020))  # the castle and the village
    if s["pond"]:
        x, y = s["pond"]
        taken.append((x - 330, y - 200, x + 330, y + 200))
    for road in roads(s):
        for (x0, y0), (x1, y1) in zip(road, road[1:]):
            for k in range(8):
                x, y = x0 + (x1 - x0) * k / 7, y0 + (y1 - y0) * k / 7
                taken.append((x - 60, y - 38, x + 60, y + 38))
    out = []
    for side in (-1, 1):
        half = []
        for low, high in ((1160, 1420), (1440, 1680), (1930, 2160), (2180, 2410)):
            x = -1900 + dice.uniform(0, 160)
            while x < 3500:
                w, d = dice.uniform(300, 460), dice.uniform(.84, 1) * (high - low)
                y = side * (low + high) / 2
                spot = (x, y - d / 2, x + w, y + d / 2)
                if any(hits(spot, t, 14) for t in taken) or dice.random() < .12:
                    x += 60
                    continue
                half.append(dict(crop=dice.choice(s["crops"]), at=[round(x + w / 2), round(y)],
                                 size=[round(w), round(d)]))
                x += w + dice.uniform(18, 40)
        # The ground shader holds 56 parcels, the villages' gardens among them.
        dice.shuffle(half)
        out += half[:MOST_FIELDS // 2]
    return sorted(out, key=lambda f: (f["at"][1], f["at"][0]))


def data():
    out = {"_doc": "The country round each castle (tools/art/localities.py draws and writes it; "
                   "Locality lays it out). Field px from the middle of the court, y to the south."}
    for name, s in SCENES.items():
        out[name] = dict(
            title=s["title"], forest=s["forest"], pond=list(s["pond"] or []), roads=roads(s),
            sets=[dict(kind=k, at=[x, y]) for k, x, y in s["sets"]],
            woods=[dict(kind=k, at=[x, y], size=[w, d]) for k, x, y, w, d in s["woods"]],
            fields=fields(s))
    return out


def dump(rows):
    lines = []
    for key, row in rows.items():
        if key == "_doc":
            lines.append(f'  "_doc": {json.dumps(row, ensure_ascii=False)}')
            continue
        inner = []
        for part, value in row.items():
            if part in ("sets", "woods", "fields"):
                items = ",\n".join("      " + json.dumps(v) for v in value)
                inner.append(f'    "{part}": [\n{items}\n    ]')
            else:
                inner.append(f'    "{part}": {json.dumps(value, ensure_ascii=False)}')
        lines.append(f'  "{key}": {{\n' + ",\n".join(inner) + "\n  }")
    DATA.write_text("{\n" + ",\n".join(lines) + "\n}\n", encoding="utf-8")


# ------------------------------------------------------------------------- the map
SCALE = .3
LEFT, TOP = -2150, -2750
PAPER = (1810, 1650)
SIDE = 470


def at(x, y):
    return ((x - LEFT) * SCALE, (y - TOP) * SCALE)


def font(size):
    for path in ("/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf",
                 "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"):
        if Path(path).exists():
            return ImageFont.truetype(path, size)
    return ImageFont.load_default(size)


def trees(draw, dice, box, count, tone):
    for _ in range(count):
        x, y = dice.uniform(box[0], box[2]), dice.uniform(box[1], box[3])
        r = dice.uniform(5, 9)
        shade = dice.randint(-12, 12)
        draw.ellipse((x - r + 2, y - r + 3, x + r + 2, y + r + 3), fill=(40, 46, 34))
        draw.ellipse((x - r, y - r, x + r, y + r), fill=tuple(c + shade for c in tone))


def draw_map(name, s, row):
    ground = SEASON[s["season"]]
    tone = {"summer": (66, 92, 48), "autumn": (150, 98, 44), "ash": (74, 66, 60)}[s["season"]]
    dice = random.Random(s["seed"])
    sheet = Image.new("RGB", (PAPER[0] + SIDE, PAPER[1]), (226, 212, 180))
    img = Image.new("RGB", PAPER, ground)
    draw = ImageDraw.Draw(img)
    for _ in range(2600):
        x, y = dice.uniform(0, PAPER[0]), dice.uniform(0, PAPER[1])
        c = dice.randint(-9, 9)
        draw.line((x, y, x + 3, y - 2), fill=tuple(v + c for v in ground))
    draw.rectangle((*at(WEST, -SPAN), *at(EAST, SPAN)), fill=tuple(v + 14 for v in ground),
                   outline=(120, 70, 50), width=2)
    north, south = (SPAN + v / .66 for v in row["forest"])
    trees(draw, dice, (*at(LEFT, TOP), *at(3900, -north)), 900, tone)
    trees(draw, dice, (*at(LEFT, south), *at(3900, 2760)), 900, tone)
    trees(draw, dice, (*at(LEFT, -1000), *at(WEST - 60, 1000)), 420, tone)
    for f in row["fields"]:
        (x, y), (w, d) = f["at"], f["size"]
        color = CROPS[f["crop"]]
        draw.rectangle((*at(x - w / 2, y - d / 2), *at(x + w / 2, y + d / 2)), fill=color,
                       outline=(92, 98, 58), width=2)
        for k in range(1, int(d / 26)):
            yy = y - d / 2 + k * 26
            draw.line((*at(x - w / 2 + 8, yy), *at(x + w / 2 - 8, yy)),
                      fill=tuple(v - 12 for v in color))
    if s["pond"]:
        x, y = s["pond"]
        draw.ellipse((*at(x - 210, y - 120), *at(x + 210, y + 120)), fill=(92, 126, 138),
                     outline=(60, 84, 92), width=2)
    road = (190, 164, 118)
    for line in row["roads"]:
        draw.line([at(*p) for p in line], fill=road, width=9, joint="curve")
    for y in (-1, 1):
        draw.line([at(0, y * 900), at(0, y * ROW)], fill=road, width=9)
    gates = [(k + .5) * plan.MODULE - plan.MIDDLE for k in plan.GATES]
    for y in gates:
        draw.line([at(WEST - 900, y), at(EAST, y)], fill=road, width=9)
    for w in row["woods"]:
        (x, y), (hw, hd) = w["at"], w["size"]
        trees(draw, dice, (*at(x - hw, y - hd), *at(x + hw, y + hd)), 46, tone)
    # The castle as it stands: walls and towers from its plan.
    castle = plan.PLANS[s["castle"]]()
    shade = lambda p: [at(x - plan.AXIS, y - plan.MIDDLE) for x, y in p]  # noqa: E731
    for mass, _, _ in castle.masses:
        for part in getattr(mass, "geoms", [mass]):
            draw.polygon(shade(part.exterior.coords), fill=(150, 142, 130), outline=(60, 54, 48))
            for hole in part.interiors:
                draw.polygon(shade(hole.coords), fill=(176, 160, 124), outline=(60, 54, 48))
    for x, y, lies in castle.inner:
        w, h = (60, 32) if lies else (32, 60)
        draw.rectangle((*shade([(x - w, y - h)])[0], *shade([(x + w, y + h)])[0]),
                       fill=(150, 142, 130), outline=(60, 54, 48))
    for t in castle.towers:
        x, y = at(t["x"] - plan.AXIS, t["y"] - plan.MIDDLE)
        r = max(3, t["r"] * SCALE)
        draw.ellipse((x - r, y - r, x + r, y + r), fill=(120, 66, 50), outline=(50, 40, 36))
    for side in (-1, 1):
        for k in range(-4, 5):
            x, y = at(k * 160, side * ROW)
            draw.rectangle((x - 9, y - 9, x + 9, y + 5), fill=(156, 92, 58), outline=(60, 40, 30))
    mark = font(17)
    kinds = list(dict.fromkeys(k for k, _, _ in s["sets"]))
    for k, x, y in s["sets"]:
        cx, cy = at(x, y)
        draw.ellipse((cx - 14, cy - 14, cx + 14, cy + 14), fill=(244, 232, 200),
                     outline=(70, 44, 30), width=2)
        draw.text((cx, cy), str(kinds.index(k) + 1), font=mark, fill=(60, 34, 24), anchor="mm")
    sheet.paste(img, (0, 0))
    draw = ImageDraw.Draw(sheet)
    x, y = PAPER[0] + 24, 26
    words = s["title"].split(": ")
    draw.text((x, y), words[0], font=font(27), fill=(70, 40, 28))
    y += 44
    line = ""
    for word in words[1].split() + [None]:
        if word is None or draw.textlength(line + " " + word, font=font(18)) > SIDE - 50:
            draw.text((x, y), line, font=font(18), fill=(70, 40, 28))
            y, line = y + 26, word or ""
        else:
            line = (line + " " + word).strip()
    y += 20
    draw.text((x, y), "Легенда", font=font(22), fill=(70, 40, 28))
    y += 40

    def entry(paint, text):
        nonlocal y
        paint(x, y)
        draw.text((x + 48, y + 11), text, font=font(17), fill=(60, 40, 30), anchor="lm")
        y += 33

    for i, k in enumerate(kinds):
        def number(a, b, i=i):
            draw.ellipse((a + 4, b - 2, a + 30, b + 24), fill=(244, 232, 200),
                         outline=(70, 44, 30), width=2)
            draw.text((a + 17, b + 11), str(i + 1), font=mark, fill=(60, 34, 24), anchor="mm")
        entry(number, SETS[k])
    y += 8
    for crop in dict.fromkeys(f["crop"] for f in row["fields"]):
        entry(lambda a, b, c=crop: draw.rectangle((a, b, a + 34, b + 22), fill=CROPS[c],
                                                  outline=(92, 98, 58), width=2), CROP_NAMES[crop])
    entry(lambda a, b: draw.rectangle((a + 8, b + 3, a + 28, b + 19), fill=(156, 92, 58),
                                      outline=(60, 40, 30)), "дома селян (растут с посёлком)")
    entry(lambda a, b: trees(draw, dice, (a + 4, b + 4, a + 30, b + 18), 6, tone), "лес и рощи")
    entry(lambda a, b: draw.line((a, b + 11, a + 34, b + 11), fill=road, width=9), "дорога")
    if s["pond"]:
        entry(lambda a, b: draw.ellipse((a, b, a + 34, b + 22), fill=(92, 126, 138)), "пруд")
    entry(lambda a, b: draw.rectangle((a, b, a + 34, b + 22), fill=(150, 142, 130),
                                      outline=(60, 54, 48), width=2), "стены замка")
    entry(lambda a, b: draw.rectangle((a, b, a + 34, b + 22), fill=tuple(v + 14 for v in ground),
                                      outline=(120, 70, 50), width=2), "поле боя: без построек")
    y += 14
    draw.text((x, y), "Север вверху, враг идёт с востока", font=font(16), fill=(90, 60, 44))
    draw.text((x, y + 24), "и с запада.", font=font(16), fill=(90, 60, 44))
    MAPS.mkdir(parents=True, exist_ok=True)
    sheet.convert("P", palette=Image.Palette.ADAPTIVE, colors=128).save(
        MAPS / f"{name}.png", optimize=True)


def main():
    rows = data()
    dump(rows)
    for name in sys.argv[1:] or SCENES:
        draw_map(name, SCENES[name], rows[name])


main()
