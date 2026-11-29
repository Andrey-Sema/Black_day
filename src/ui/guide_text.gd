class_name GuideText
extends RefCounted
## Pages of the field guide's "How it works" tab: [title, text]. English source strings,
## translated through data/i18n/ru.po like every other interface text.

const TOPICS: Array[Array] = [
	[
		"First steps",
		(
			"A campaign day has three parts. Morning: hire squads (Army), build towers, traps"
			+ " and keep buildings (Building) and post squads on the wall. Assault: the enemy"
			+ " attacks in waves; hold until the timer runs out. Night: repair and buy. Start"
			+ " with spearmen or halberdiers at the gate, archers on the wall next to it, an"
			+ " arrow tower over the gate and stakes in front of it."
		),
	],
	[
		"Controls",
		(
			"Left-click a soldier to select his squad, drag a box for several. Right-click the"
			+ " field to move there, right-click an enemy to attack it, drag with the right"
			+ " button to draw the line the squads form. Space pauses: during the pause you"
			+ " can still select squads and give orders (dashed arrows show them); they start"
			+ " when you resume. ×1 and ×2 set the speed, F1 opens this guide."
		),
	],
	[
		"Who beats whom",
		(
			"Pikes, spears and halberds set against charges: cavalry dies on them (pikeman"
			+ " ×2.5, guard pike ×2.9 against riders).\n"
			+ "Cavalry runs down shooters, mages and engine crews; gendarmes also crush"
			+ " light infantry (×1.4). Keep riders away from set pikes.\n"
			+ "Shooters behind the wall shred slow infantry and pikes before they climb."
			+ " Archers also hit flyers hard (×1.65).\n"
			+ "Crossbows, guns, halberds and curse magic pierce armour: send them against"
			+ " knights, armoured infantry and heavy horse.\n"
			+ "Greatswords cut through pike blocks (×1.55); swords and shields beat pikes and"
			+ " spears up close, and shields stop arrows.\n"
			+ "Witch hunters and the Warden destroy mages (×2) and the undead.\n"
			+ "Frost mages slow and punish cavalry; fire mages burn armoured crowds.\n"
			+ "The card beside every hire button lists what a squad is strong and weak"
			+ " against; the Troops tab of this guide shows it for every unit."
		),
	],
	[
		"Your army",
		(
			"Infantry holds the gate and the wall walk: your main line. Shooters stand on the"
			+ " wall and kill before the enemy climbs. Cavalry rides out of the gate to kill"
			+ " shooters, engine crews and fleeing enemies, and should come back inside."
			+ " Mages hit a small crowd or heal and unleash a triple volley every 37-49 s."
			+ " Support squads heal (medics), repair"
			+ " walls and countermine (sappers), steady neighbours (banner, drums) or burn"
			+ " engines (saboteurs). Heroes lead: see The leader."
		),
	],
	[
		"Winning a day",
		(
			"Hold the keep until the assault timer runs out. The enemy wins by destroying the"
			+ " castle (1700 health, more with its upgrades) or by holding it for 45 s with none of"
			+ " your soldiers beside it: keep a reserve in the courtyard. Every day you hire in the"
			+ " morning, fight the assault, then repair and buy at night. The castle upgrade (keep"
			+ " page) adds health, archers on its towers and swordsmen at the gate. A clean"
			+ " defence pays more:"
			+ " no squad lost gives Excellent (reward ×1.8), up to two lost gives Good (×1.4)."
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
			+ " sections with gold at night or with sappers during the fight. Attackers with"
			+ " nobody to fight hack at the wall with their own weapons (at 15% of their damage):"
			+ " a wall left unguarded still wears down. A paid repair also restores 30% of a"
			+ " tower's health."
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
			+ " miners dig under a section. Select squads and right-click an engine to attack"
			+ " it. Your garrison pushes landed ladders and towers off by itself and sappers"
			+ " countermine; towers fire at the most dangerous engine first. Stakes, moats and"
			+ " a catapult tower stop engines before they reach the wall."
		),
	],
	[
		"Gold and supplies",
		(
			"Gold comes every morning, for every repelled assault and for kills (more with"
			+ " a good rating). Prisoners are ransomed at dawn. Guns and cannon towers burn"
			+ " gunpowder: buy it in the keep. Buildings pay"
			+ " off over days: the market brings gold, barracks give squad slots."
		),
	],
	[
		"The leader",
		(
			"Heroes (Captain, Marshal, Warden) are leaders. A hero is three times as tough as"
			+ " a swordsman and hits harder than a greatsword. Every squad close to him"
			+ " (his own included) stands firmer (+12 resolve) and strikes 15% harder in"
			+ " melee. His ability (the button on the orders page) rallies fleeing"
			+ " squads at once (Captain), shields his men (Marshal) or smites mages and undead"
			+ " (Warden). He gains levels from battles: more damage, then Steady (his squad"
			+ " never wavers) or Inspiring (a stronger aura). Keep him behind the line he"
			+ " leads, not in front: a dead hero leads no one."
		),
	],
	[
		"Fleeing and rallying",
		(
			"A squad whose resolve breaks turns its back and runs. Out of danger it gathers"
			+ " and comes back (twice per battle at most), sooner near a hero, banner or drum;"
			+ " a squad that broke very badly runs for good. When every squad of a side flees"
			+ " for five seconds, that side has lost the battle."
		),
	],
	[
		"What to build first",
		(
			"Gold is short: put it where the enemy attacks. 1. Towers over the gate and the"
			+ " sections next to it (arrow towers are cheap, cannons smash engines, a watchtower"
			+ " makes towers around it hit harder). 2. Stakes or a moat in front of the gate:"
			+ " they slow rams and ladders under your fire. 3. Keep buildings pay off over"
			+ " days: the market first (gold every morning), tenements (gold per kill),"
			+ " barracks when you run out of squad slots, the smithy for armour."
		),
	],
	[
		"What to upgrade",
		(
			"Towers: Range is cheaper and adds reach and some damage, Power adds more damage;"
			+ " upgrade the towers that see the gate first. Heroes: buy the vest (armour) or"
			+ " the sword (damage), and pick Inspiring if many squads fight near him. Keep"
			+ " works (story map): Masonry for walls that break, Artillery for stronger towers,"
			+ " Garrison for more squads and armour. Elite squads cost more but survive longer:"
			+ " a squad that lives earns veterans."
		),
	],
	[
		"Traitors and saboteurs",
		(
			"Every few seconds of an assault traitors may throw the gate open (1.1% every 7 s,"
			+ " 2.5% every 6 s on Hard; every soldier of yours who falls adds 0.05%, at most 6%,"
			+ " half forgiven each morning). The gate then stays open for the rest of the"
			+ " campaign and its buttons are blocked: mend it between battles on the keep page"
			+ " for 600 gold, and keep spears behind it. Saboteurs (1.5% every 9 s, 2% on Hard)"
			+ " blow up a tower or the castle (400-490 damage), silence a tower for the day or"
			+ " stop a keep building (market, tenements, smithy, guild, infirmary) the next day."
		),
	],
	[
		"Hard",
		(
			"The Hard challenge and the Oathbound difficulty force Two fronts and Dread."
			+ " The enemy has 1200 extra gold on top of its normal budget, the"
			+ " keep holds 13 squads instead of 15 (before barracks), at most 6 towers stand on"
			+ " the wall and the field, and soldiers of tier 3 and up are still on their way on"
			+ " the first day: tier 3 arrives on day 2, the stronger ones on day 3 (in the story,"
			+ " every scene of the act counts as a day). The banner on the left says when."
		),
	],
]
