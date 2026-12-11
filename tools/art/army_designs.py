"""Art direction for the Black Day ground-unit atlases."""

from dataclasses import dataclass


@dataclass(frozen=True)
class Design:
    id: str
    weapon: str
    head: str
    armor: str
    palette: str
    detail: str = ""
    mount: str = ""
    stature: float = 1.0
    girth: float = 1.0
    motion: str = ""
    kit: str = ""
    # Command badge on the back (enemy captains): pennant (drill), trophy (war), banner (shield).
    badge: str = ""


DESIGNS = (
    Design("pikeman", "pike", "sallet", "plate", "steel", kit="polearm"),
    Design("arquebusier", "musket", "morion", "jerkin", "steel", "bandolier", kit="gun"),
    Design("militia", "club", "hood", "jerkin", "ochre", "pouch", stature=.91, kit="close"),
    Design("swordsman", "sword", "sallet", "plate", "steel", "scabbard"),
    Design("halberdier", "halberd", "morion", "plate", "steel", "sash", stature=1.05, kit="polearm"),
    Design("archer", "bow", "hood", "jerkin", "leather", "quiver", stature=.96),
    Design("crossbowman", "crossbow", "kettle", "brigandine", "steel", "quiver", girth=1.13, kit="crossbow"),
    Design("scout_rider", "sabre", "hood", "jerkin", "leather", "scabbard", "bay"),
    Design("gendarme", "lance", "visor", "plate", "steel", "sash", "black", girth=1.10),
    Design("rondashier", "sword", "sallet", "brigandine", "ochre", "round", girth=1.15, kit="shield"),
    Design("sapper", "hammer", "kettle", "apron", "leather", "tools", girth=1.12, kit="close"),
    Design("pavise", "sword", "kettle", "brigandine", "steel", "pavise", girth=1.12, kit="shield"),
    Design("medic", "salve", "hood", "robe", "ivory", "satchel", stature=.94, kit="medic"),
    Design("standard", "banner", "morion", "brigandine", "ochre", "sash", stature=1.04, kit="flag"),
    Design("drummer", "drum", "feather_hat", "jerkin", "oxblood", "sash", stature=.92, kit="drum"),
    Design("captain", "sabre", "feather_hat", "plate", "oxblood", "cape", stature=1.05, kit="close"),
    Design("fire_mage", "flame_staff", "pointed_hood", "robe", "oxblood", "cape", motion="cast"),
    Design("frost_mage", "frost_staff", "fur", "robe", "glacier", "cape", girth=1.08, motion="cast"),
    Design("life_mage", "life_staff", "hood", "robe", "moss", "satchel", stature=.96, motion="cast"),
    Design("curse_mage", "curse_staff", "veil", "robe", "plum", "cape", stature=1.04, motion="cast"),
    Design("musketeer", "musket", "feather_hat", "jerkin", "steel", "bandolier", stature=1.07, kit="gun"),
    Design("winged_hussar", "lance", "lobster", "plate", "ivory", "wings", "grey", stature=1.06),
    Design("grenadier", "bomb", "cap", "jerkin", "oxblood", "bandolier", girth=1.11, motion="throw"),
    Design("witch_hunter", "crossbow", "wide_hat", "longcoat", "ink", "quiver", stature=1.09, kit="crossbow"),
    Design("imperial_guard", "pike", "lobster", "plate", "gold", "sash", stature=1.08, girth=1.09, kit="polearm"),
    Design("orc_raider", "cleaver", "orc", "scrap", "orc", "round", stature=1.10, girth=1.23, kit="shield"),
    Design("goblin_sapper", "bomb", "goblin", "apron", "moss", "satchel", stature=.70, girth=.85, motion="thrust"),
    Design("tunneler", "pick", "tunneler", "wrap", "clay", "tools", stature=.83, girth=1.25, motion="hew"),
    Design("bone_guard", "sword", "skull", "bones", "bone", "round", stature=1.02, kit="shield"),
    Design("necromancer", "curse_staff", "skull_crown", "longcoat", "plum", "cape", stature=1.09, kit="ritual"),
    Design("troll", "club", "troll", "hide", "troll", "rocks", stature=1.29, girth=1.48, motion="hew"),
    Design("hill_giant", "boulder", "giant", "hide", "stone", "rocks", stature=1.46, girth=1.61, motion="hew"),
    Design("wight", "mace", "wight", "scrap", "sepulcher", "rags", stature=1.10, girth=1.17, kit="close"),
    Design("saboteur", "hatchet", "veil", "longcoat", "smoke", "charges", stature=.87, kit="close"),
    Design("greatsword", "greatblade", "morion", "plate", "ivory", "sash", stature=1.10, kit="close"),
    Design("swordmaster", "estoc", "plumed", "plate", "gold", "half_cape", stature=1.07, motion="thrust"),
    Design("spearman", "spear", "cap", "jerkin", "leather", "pouch", stature=.95, kit="polearm"),
    Design("billman", "bill", "kettle", "brigandine", "smoke", "tools", stature=1.03, kit="polearm"),
    Design("guard_pike", "pike", "plumed", "plate", "silver", "gorget", stature=1.08, motion="thrust"),
    Design("slinger", "sling", "coif", "jerkin", "ochre", "stones", stature=.87, motion="sling"),
    Design("dragoon", "carbine", "morion", "jerkin", "ochre", "bandolier", "chestnut", kit="gun"),
    Design("reiter", "pistol", "visor", "plate", "blackened", "holsters", "dun", kit="gun"),
    Design("marshal", "mace", "plumed", "plate", "silver", "mantle", stature=1.10, girth=1.17, motion="hew"),
    Design("warden", "wardenblade", "fur", "longcoat", "forest", "half_cape", stature=1.07, motion="thrust"),
    Design("baron_general", "waraxe", "baron", "plate", "oxblood", "mantle", stature=1.15, girth=1.24, motion="hew"),
    Design("imperial_marshal", "baton", "imperial", "plate", "gold", "gorget", stature=1.15, girth=1.20, motion="thrust"),
    Design("grave_pike", "spear", "skull", "bones", "bone", "rags", stature=1.04, girth=.90, motion="thrust"),
    Design("grave_lord", "grave_mace", "skull_crown", "bones", "sepulcher", "mantle", stature=1.19, girth=1.25, motion="hew"),
    Design("risen", "unarmed", "risen", "wrap", "ashen", "rags", stature=.96, girth=.86, motion="shamble"),
    Design("refugees", "bundle", "coif", "robe", "homespun", "pack", stature=.88, motion="carry"),
    # The holy orders (0.26.0): stand-in busts from tools/art/derive_orders.py.
    Design("faith_sword", "greatblade", "plumed", "plate", "gold", "mantle", stature=1.1, girth=1.12, kit="close"),
    Design("badh_rodakh", "crossbow", "kettle", "brigandine", "gold", "quiver", stature=1.04, girth=1.15, kit="crossbow"),
    Design("patriarch", "flame_staff", "hood", "robe", "ivory", "mantle", stature=1.12, girth=1.1, motion="cast"),
    # Enemy captains (0.15.0): three kinds, five faction looks each (barons, empire, horde,
    # undead, beasts). The badge on the back tells a captain from his men at any zoom.
    Design("drill_captain", "sabre", "feather_hat", "plate", "oxblood", "sash", stature=1.07, kit="close", badge="pennant"),
    Design("drill_captain_empire", "estoc", "lobster", "plate", "gold", "gorget", stature=1.08, motion="thrust", badge="pennant"),
    Design("drill_captain_horde", "cleaver", "orc", "scrap", "orc", "rags", stature=1.13, girth=1.24, kit="close", badge="pennant"),
    Design("drill_captain_undead", "sword", "skull", "bones", "sepulcher", "half_cape", stature=1.06, kit="close", badge="pennant"),
    Design("drill_captain_beasts", "club", "troll", "hide", "troll", "rocks", stature=1.27, girth=1.42, motion="hew", badge="pennant"),
    Design("war_captain", "waraxe", "visor", "plate", "blackened", "mantle", stature=1.12, girth=1.18, motion="hew", badge="trophy"),
    Design("war_captain_empire", "greatblade", "plumed", "plate", "silver", "sash", stature=1.11, kit="close", badge="trophy"),
    Design("war_captain_horde", "waraxe", "orc", "scrap", "clay", "rags", stature=1.17, girth=1.32, motion="hew", badge="trophy"),
    Design("war_captain_undead", "grave_mace", "wight", "scrap", "sepulcher", "rags", stature=1.14, girth=1.2, motion="hew", badge="trophy"),
    Design("war_captain_beasts", "club", "giant", "hide", "stone", "rocks", stature=1.28, girth=1.5, motion="hew", badge="trophy"),
    Design("shield_captain", "sword", "sallet", "brigandine", "ochre", "pavise", stature=1.06, girth=1.16, kit="shield", badge="banner"),
    Design("shield_captain_empire", "sword", "lobster", "plate", "gold", "pavise", stature=1.09, girth=1.14, kit="shield", badge="banner"),
    Design("shield_captain_horde", "cleaver", "orc", "scrap", "moss", "round", stature=1.14, girth=1.28, kit="shield", badge="banner"),
    Design("shield_captain_undead", "sword", "skull_crown", "bones", "bone", "round", stature=1.08, kit="shield", badge="banner"),
    Design("shield_captain_beasts", "club", "tunneler", "hide", "troll", "round", stature=1.2, girth=1.38, kit="shield", badge="banner"),
)
