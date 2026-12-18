#!/usr/bin/env python3
"""Static Acts I–III QA matrix. No imports, game launches, networking or edits."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path
import re
import subprocess

PIN = "702c81ef85d9ce8907b3c5f1d34cb8fc724081c4"
DOCS = Path("docs/performance/siege_cpp")


def ready(root):
    def file(path):
        return (root / path).read_text()
    def spec(path):
        return json.loads(file(path))
    return file, spec


def block(text, name):
    result = re.search(rf"const {name}[^\n=]*[:=][^\n]*=\s*\[(.*?)\]", text, re.S)
    if not result:
        result = re.search(rf"const {name}\b[^=]*=\s*\[(.*?)\]", text, re.S)
    if not result:
        raise ValueError(name)
    return re.findall(r'"([a-z_]+)"', result.group(1))


def historical(file, spec):
    out = {}
    def add(row, path, scope, base):
        item = dict(source=str(DOCS / path), scope=scope, baseline_ref=base)
        for key in ("seed", "tick", "events", "status", "settled", "save_sha256"):
            if key in row:
                item[key] = row[key]
        out.setdefault(row["id"], []).append(item)
    for line in file(DOCS/"assault_starts.jsonl").splitlines():
        r = json.loads(line)
        if r.get("status") == "initial":
            add(r, "assault_starts.jsonl", "t0..t2; no orders", "ASSAULT_STARTS.md")
    for line in file(DOCS/"contact_matrix.jsonl").splitlines():
        r = json.loads(line)
        if r.get("settled") and r.get("status")=="matched":
            add(r, "contact_matrix.jsonl", "historical complete first battle, no orders", "CONTACT_TRIALS.md")
    refs = {
        "ash":"ASH_CITADEL_ACCEPTANCE.md", "bell":"BELLFOUNDRY_ACCEPTANCE.md",
        "double":"DOUBLE_FRONT_ACCEPTANCE.md", "iron":"IRON_PASS_ACCEPTANCE.md",
        "marrow":"MARROW_GATE_ACCEPTANCE.md", "needle":"NEEDLE_FORT_ACCEPTANCE.md",
        "oath":"DUAL_OFFICER_ACCEPTANCE.md", "pale":"PALE_BRIDGE_ACCEPTANCE.md",
        "salt":"CONTACT_TRIALS.md", "white":"CONTACT_TRIALS.md",
    }
    for short, report in refs.items():
        path=f"contact_matrix_{short}_delta.json"
        d=spec(DOCS/path)
        rows=d.get("without_orders", d)
        for r in rows if isinstance(rows,list) else [rows]:
            if r.get("settled") and r.get("status")=="matched":
                add(r,path,"historical complete first battle, no orders",report)
    r=spec(DOCS/"bracken_rise_validation.json")["sim_runner"]
    add(r,"bracken_rise_validation.json","historical live first battle with evacuation; saved replay", "BRACKEN_RISE_ACCEPTANCE.md")
    return out


def scenarios(catalog):
    groups = [
        ("fresh_starts", "30 standard authored profiles; use only one --node per invocation, never all automatically",
         ["raven_keep","ridge_pass","sable_ford","twin_mills","orchard_camp","hollow_bank"],
         ["t0..t2", "current exact binary/owner", "default without flag", "first refusal"],
         "probe baseline; keep remaining pending independently"),
        ("native_first_battle_one", "One full baseline only: Raven gate + scripted initial contact",
         ["raven_keep"], ["every tick and 16 event fields", "live owner", "campaign settlement", "duplicate refusal"],
         "probe --full only with shared CPU slot; nothing else is a full battle in opening batch"),
        ("defense_officer_commands", "One action per legal target; also two orders at one tick and regular fractional/queued/group moves",
         ["raven_keep","iron_pass"], ["gate/grate", "single mount", "single fire mode", "group move", "hero ability"],
         "probe --check=group or hero; enumerate every other command via SiegeLiveOrders, not the shape of the scenario"),
        ("town_economy", "One valid purchase per ID, isolated by clone of a genuine preparation state; house first for tenement, upgrades separate",
         ["raven_keep","white_mill","bracken_rise"], catalog["defense_town_buildings"],
         "CampaignState.build; prove actual site/price/refusal, then morning income, casualties and in-battle modifiers in representative groups"),
        ("fortification", "One purchase per type; use representative free legal site of each surface and shape",
         ["raven_keep","pale_bridge","iron_pass"], [*catalog["defense_towers"],*catalog["defense_traps"],"field wall along/across","wall-platform tower","built-in ring","repair/rebuild","power/range upgrade","catapult aim"],
         "CampaignFort.change and SiegeCommand; test legal placement, folded state, effects and signed carry; wall agent owns implementation"),
        ("defense_roster", "One genuine hire per offer on an affordable preparation with its actual requirement",
         ["white_mill","bellfoundry","iron_pass"], list(catalog["defense_hires"]),
         "CampaignState.hire. Group by movement/combat/stat ABI; clerical cap, flyer, caster, mercenary expiry, level/gear remain separate positive or negative controls"),
        ("assault_roster", "One quote/paid hire per viable offer, don't copy the defensively gated offer list",
         ["ridge_pass","iron_chapel","sable_ford"], catalog["assault_hires"],
         "Test morning hire and in-battle AssaultPlayerCommand.HIRE separately; allowlisted native quote is not the same as legal morning squad"),
        ("assault_orders_logistics", "One assault cluster per legal action/category; optional prepared works do not act like in-battle purchases",
         ["ridge_pass","glass_marsh","twin_mills"], [*catalog["assault_camp_buildings"],*catalog["assault_engines"],"build before and during battle","integer and fractional legal sites","line/column/square/wedge","queued attack","hold engine","buy engine"],
         "ExpeditionPlan.buy, AssaultPlayerCommand, BattleOrders; mark unsupported commands instead of changing coordinates/inputs"),
        ("doctrine_branches", "Reach one rank for each newly active effect family; one valid rank-1 purchase per branch on fresh mana, no direct rank injection",
         ["raven_keep","linden_gate","silver_march","daybreak"], list(catalog["decorated_doctrine_branches"]),
         "Doctrine.buy, real crystal costs, group passive economy/army stats/keep geometry/enemy/hero; hard-only ranks need an earned signed save"),
        ("story_unlocks_and_carry", "Each research branch once on genuine route, separately specializations, unlocked relics and KeepWorks",
         ["salt_road","linden_gate","pale_bridge","iron_pass"], [*catalog["story_research"],"specialties","named relic from won node","carry funds, gear, XP and army"],
         "StoryProfile.research, equip, upgrade_keep, prepare after actual VICTORY. Do not present synthetic completed ancestry as earned campaign continuity"),
        ("heroes", "Baseline hero actions through real UI action; separate gear, mastery paths and legendary range",
         ["raven_keep","iron_pass","ridge_pass"], ["rally","guard","smite","vest/sword/seal","Veteran steady/inspiring","Legend lvl5"],
         "HeroCommand, HeroProgress.equip/choose_mastery; require real route/XP for later thresholds, no edited save"),
        ("night_and_dawn", "Distinct real boundaries, not every type against every day",
         ["raven_keep","salt_road","bellfoundry","brass_gate","ridge_pass"],
         ["Raven oath raid when due","even-night ordinary raid","no raid on last day","defense day2 carry","Salt escort final day","assault same day t0 and day2..5","budget/death/lazarus aftermath","checkpoint resume"],
         "CampaignBattle.settle/advance/begin, signed StoryCodec; do not synthesize days. Later full fights only after representative has passed and CPU authorized"),
        ("act3_faction_contracts", "One per different mode/objective/water contract, not a name-based water test",
         ["bracken_rise","iron_pass","sable_ford","twin_mills","orchard_camp","hollow_bank"],
         ["evacuation","sortie with siege","expedition authored ford vs w.water","boss","water","weather"],
         "Keep production allowlist on; collect exact first guard and actual w.front/w.water, never shadow success as admission"),
    ]
    return [
        dict(id=id, design=design, candidate_nodes=nodes, covered_features=features,
             procedure=procedure, status="unverified")
        for id,design,nodes,features,procedure in groups
    ]


def build(root, observed):
    file, spec = ready(root)
    head = subprocess.check_output(["git","-C",str(root),"rev-parse","HEAD"],text=True).strip()
    delta = subprocess.check_output(
        ["git","-C",str(root),"diff","--name-only",PIN,"--"],text=True
    ).splitlines()
    if any(not path.startswith("tools/qa/acts_i_iii/") for path in delta):
        raise ValueError(f"expected production tree {PIN}, got {head} plus related changes; rebaseline first")
    source = file("src/core/siege_live.gd")
    gate = source.split("func _defense_day",1)[1].split("or not w.db.story.nodes",1)[0]
    allow = set(re.findall(r'"([a-z_]+)"', gate))
    assert "stonework" not in allow and {"raven_keep","bracken_rise","iron_pass"}<=allow
    assert "DataConvert.to_int(at[1]) == 2" in file("src/sim/story/story_catalog.gd")
    assert "state.seed_value + state.day * 137 + int(raid) * 71" in file("src/sim/campaign/campaign_battle.gd")
    story=spec("data/story.json")
    units=csv.DictReader(l for l in file("data/units.csv").splitlines() if l and not l.startswith("#"))
    rules=spec("data/rules.json")
    siege=spec("data/siege.json")
    defense_hires={}
    assault_hires=[]
    hero_candidates={}
    for u in units:
        tags=set(u["tags"].split("|"))
        key=u["id"]
        if "hero" in tags and "enemy_only" not in tags:
            hero_candidates[key]=sorted(t for t in tags if t.startswith("hero"))
        if int(u["cost_gold"])<=0 or tags & {"enemy_only","hero"} or ("order" in tags and not rules["orders"]["open"]):
            continue
        tier=int(u["tier"])
        requirements = {3:"barracks",4:"war_school",5:"castle>=2"}
        req="working mercenary_camp and daily cap" if "mercenary" in tags else requirements.get(tier,"none")
        defense_hires[key]=dict(tier=tier, branch=u["branch"], gold=int(u["cost_gold"]), ordinary_requirement=req,
                               cap=rules["orders"]["field_caps"].get(key))
        if not tags & {"flyer","mercenary"} and not u["role"]=="flyer":
            assault_hires.append(key)
    catalog=dict(
        defense_town_buildings=block(file("src/sim/campaign/campaign_state.gd"),"BUILDINGS"),
        ranked_town_buildings=block(file("src/sim/campaign/campaign_state.gd"),"LEVELED"),
        defense_towers=[k for k,v in siege["towers"].items() if v.get("cost",0)>0],
        defense_traps=[k for k,v in siege["traps"].items() if v.get("cost",0)>0],
        defense_hires=defense_hires, assault_hires=assault_hires, hero_candidate_types=hero_candidates,
        assault_engines=block(file("src/sim/story/story_assault.gd"),"KIT"),
        assault_camp_buildings=block(file("src/sim/story/story_field_camp.gd"),"BUILDINGS"),
        decorated_doctrine_branches={b["id"]:[r["effects"] for r in b["ranks"]] for b in spec("data/doctrine.json")["branches"]},
        story_research={r["id"]:dict(requires_route_depth=r["at"],effect=r["effect"]) for g in story["research"] for r in g},
        story_relics=story["relics"], story_specialties=story["specialties"],
        catalog_qualification="List of rules allows candidates, not proof of affordability/site/reachable XP at every authored start. Check condition using real preparation API."
    )
    prior=historical(file,spec)
    rows=[]
    for e in story["entries"]:
        if not 1<=e["act"]<=3:
            continue
        mode="assault" if e["at"][1]==2 else "defense"
        member=e["id"] in allow if mode=="defense" else None
        block_at = "src/core/siege_live.gd:_defense_day:state.story_id not in live-defense allowlist" if member is False else None
        row={
            "id":e["id"],"name":e["name"],"act":e["act"],"lane":e["at"][1],"mode":mode,
            "story_seed":e["seed"],"day1_battle_seed":e["seed"]+137,
            "authored_oaths":e["oaths"],"day1_replay_oaths_difficulty_only":e["oaths"] | (5 if e["difficulty"]==2 else 0),
            "difficulty":e["difficulty"],"max_days":e["days"],"map_seconds_data":e["seconds"],
            "map_opening_annotation":e.get("opening"),"feature_annotations":{k:e[k] for k in ("faction","terrain","weather","layout","objective","boss","boss_id") if k in e},
            "mode_flag":f"--experimental-native-{mode}", "defense_allowlist_member":member,
            "stock_no_flag_owner":"gdscript", "native_status":"static_blocked" if block_at else "unverified",
            "native_admission":"static_blocked" if block_at else "unverified",
            "first_refusal":block_at,"historical_evidence":prior.get(e["id"],[]),"current_runtime_evidence":[]
        }
        rows.append(row)
    assert Counter(r["act"] for r in rows)=={1:12,2:12,3:6}
    assert Counter(r["mode"] for r in rows)=={"defense":18,"assault":12}
    by_id={r["id"]:r for r in rows}
    for supplied in observed:
        for line in supplied.read_text().splitlines():
            if not line.startswith("ACTS_QA "):
                continue
            proof=json.loads(line.removeprefix("ACTS_QA "))
            if proof.get("code_commit")!=PIN or not re.fullmatch(r"[0-9a-f]{64}",proof.get("native_binary_sha256","")):
                raise ValueError("proof from wrong code or binary hash missing")
            target=by_id[proof["id"]]
            target["current_runtime_evidence"].append(proof)
            if not proof.get("preparation") and proof["status"] in {"matched_t2","matched_full","command_refused"}:
                target["native_admission"]="observed_admitted"
            if not proof.get("preparation") and proof.get("check")=="baseline" and proof["status"]=="runtime_refused":
                target["native_admission"]="observed_refused"
            if proof.get("check")=="baseline" and not proof.get("preparation") and proof.get("status") in {"matched_t2","runtime_refused","diverged"}:
                target["native_status"]=proof["status"]
                target["first_refusal"]=proof.get("first_refusal")
    return dict(schema=1,commit=PIN,scope="Acts I–III authored nodes only",mode_rule="StoryCatalog.is_assault: at[1] == 2",
         oath_bits={"double_front":1,"night_raids":2,"dread":4},seed_formula="story_seed + 137*day + 71*raid",
         proof_rule="Historical evidence has a different code/binary. Only exact commit+fingerprint tagged smoke can change runtime status. Static allowlist is not observed admission; t0..t2 is not whole-battle proof.",
         nodes=rows,catalog=catalog,planned_scenarios=scenarios(catalog),
         priority_blockers=spec("tools/qa/acts_i_iii/blockers.json"))


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--root",type=Path,default=Path.cwd())
    cli.add_argument("--evidence",type=Path,action="append",default=[])
    args=cli.parse_args()
    print(json.dumps(build(args.root,args.evidence),ensure_ascii=False,indent=2,sort_keys=True))
