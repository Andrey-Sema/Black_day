class_name GuideText
extends RefCounted
## Pages of the field guide's "How it works" tab: [title, text]. English source strings,
## translated through data/i18n/ru.po like every other interface text.

const TOPICS: Array[Array] = [
	[
		"Winning a day",
		(
			"Hold the keep until the assault timer runs out. The enemy wins by taking the keep"
			+ " or breaking enough of the wall to pour in. Every day you hire in the morning,"
			+ " fight the assault, then repair and buy at night. A clean defence pays more:"
			+ " no squad lost gives Excellent (reward ×1.8), up to two lost gives Good (×1.4)."
		),
	],
	[
		"Counters",
		(
			"Pikes and halberds set against charges and stop cavalry. Cavalry runs down"
			+ " shooters and light foot. Shooters behind the wall shred slow infantry and"
			+ " pikes. Swords and shields beat pikes up close. The unit card names what a"
			+ " squad is strong and weak against: hire the answer to the coming wave."
		),
	],
	[
		"Armour and piercing",
		(
			"Armour takes a fixed amount off every hit, so it shrugs off many weak blows"
			+ " (arrows, militia) and barely slows heavy ones. Piercing ignores a share of"
			+ " the armour: crossbows, guns and halberds are made for armoured targets."
		),
	],
	[
		"Critical hits",
		(
			"Every weapon has a crit chance and multiplier (see the unit card). The chance"
			+ " grows when the blow comes from the flank (+6) or the rear (+14), when the"
			+ " victim fights someone else (+5) or runs or limps away (+12), and for a"
			+ " shooter who stood still before the shot (+4). Far shots halve it, every"
			+ " armour point takes 0.5 off, elites and heroes take 4 off. A crit slips past"
			+ " half the armour and shakes the squad. Shields stop crits from the front;"
			+ " charges, spells and grenades never crit."
		),
	],
	[
		"Morale",
		(
			"A squad's resolve drops with losses, wounds, enemies on its flank, fear and"
			+ " shock (a volley of two or more shooters shocks its target), and rises near"
			+ " heroes, banners and drums. At the bottom it breaks and"
			+ " runs. Wounded soldiers leave the line and return the next day. Keep"
			+ " squads together and protect their flanks."
		),
	],
	[
		"Walls and gate",
		(
			"Each wall section has its own health. A breached section lets the enemy"
			+ " through and its towers fall silent. Infantry can man the wall walk:"
			+ " right-click a section in the morning or use the walls page. Repair damaged"
			+ " sections with gold at night or with sappers during the fight."
		),
	],
	[
		"Towers and traps",
		(
			"Click a spot on the wall to build a tower there (towers need 80 px between"
			+ " them). Each tower grows to level 3 along Power or Range. Traps go in front"
			+ " of a section: stakes and caltrops wound, tar slows and burns when lit, mines"
			+ " blow up once, wards blunt enemy magic. Fortify as before (keep page) buys"
			+ " back the last battle's towers, upgrades and traps in one click."
		),
	],
	[
		"Siege engines",
		(
			"Ladders and siege towers put attackers on the wall, rams batter the gate,"
			+ " miners dig under a section. Pick an engine on its page: attack it with"
			+ " squads, push ladders off, burn wooden engines, countermine with sappers."
			+ " Towers fire at the most dangerous engine first."
		),
	],
	[
		"Gold and supplies",
		(
			"Gold comes every morning, for every repelled assault and for kills (more with"
			+ " a good rating). Prisoners are ransomed at dawn. Guns and cannon towers burn"
			+ " gunpowder, mages spend one mana a spell: buy both in the keep. Buildings pay"
			+ " off over days: the market brings gold, barracks give squad slots."
		),
	],
	[
		"Heroes",
		(
			"Heroes lead: squads near them stand firmer. They gain levels from battles, wear"
			+ " gear bought on the army page and, as veterans, pick a path: Steady (their own"
			+ " squad never wavers) or Inspiring (nearby squads stand firmer)."
		),
	],
]
