#!/usr/bin/env python3
"""Gives every raid loot item its role tags for the Reserves role filter.

Reads the items (method_2026-12-19.txt) and each item's main stats
(conquestcapped_stats_2026-12-20.txt), applies the rules below, then the
hand corrections in tag_overrides.tsv, and writes tags.tsv.

Tags: t Tank, m Melee DPS, r Ranged DPS, c Caster, h Healer.
Caster means Balance Druid, Mage, Warlock, Shadow Priest, Elemental Shaman.
No tag = shown under every role (tier tokens, quest items, recipes, and
items the stats pages don't list).

Run from the repo root:  python3 tools/loot/tag.py   (then build.py)
"""
import os, re

HERE = os.path.dirname(os.path.abspath(__file__))
ORDER = "tmrch"
WEAPON = ("one-hand", "two-hand", "main hand", "off hand", "polearm", "staff", "sword", "axe", "mace", "fist", "dagger")
RANGED = ("bow", "gun", "crossbow")


def rule(stats, kind):
    s, k = stats.lower(), kind.lower()
    has = lambda *w: any(x in s for x in w)
    strength, agi, ap = has("strength"), has("agility"), has("attack power")
    defense = has("defense", "block", "parry", "dodge", "more threat") or (has("armor") and not has("intellect"))
    school = bool(re.search(r"(fire|frost|shadow|arcane|nature) spell damage", s))
    spell = has("spell damage", "spell penetration", "spell hit", "spell crit", "harmful spells", "proc for spell power")
    heal_only = "healing" in s.replace("spell damage and healing", "").replace("healing received", "")
    both = "spell damage and healing" in s
    hitpen = has("hit", "spell penetration")
    physical_stat = strength or agi or ap
    plate, cloth = "plate" in k, "cloth" in k
    weapon = any(w in k for w in WEAPON)
    tags = set()
    if defense:
        return "t"                                   # a tank piece, whatever else is on it
    if physical_stat:
        tags.add("m")
        # Hunters: Agility or attack power, never plate or cloth. A melee
        # weapon only counts for them with Agility on it.
        if not plate and not cloth and (agi or (ap and not weapon and "thrown" not in k)):
            tags.add("r")
        if spell and not strength and not agi:       # attack power and spell damage on one piece
            tags.add("c")
        return "".join(t for t in ORDER if t in tags)
    if any(w in k for w in RANGED):
        return "r"
    if spell or both:
        if not plate:
            tags.add("c")
        # Spell hit and penetration do nothing for a healer; one school's damage neither.
        if (both and not hitpen and not school) or heal_only or plate:
            tags.add("h")
    elif heal_only or has("mana regeneration"):
        tags.add("h")
        if has("mana regeneration") and not heal_only:
            tags.add("c")
    elif has("hit", "crit", "expertise", "stealth") and not has("intellect", "spirit"):
        tags.add("m")
        if not plate and not cloth and not weapon:
            tags.add("r")
    elif weapon and has("chance on hit", "proc", "strike"):
        tags.add("m")
    elif has("intellect", "spirit"):
        tags.update("ch")
    return "".join(t for t in ORDER if t in tags)


def main():
    kinds, order = {}, []
    for line in open(os.path.join(HERE, "method_2026-12-19.txt"), encoding="utf-8"):
        line = line.rstrip("\n")
        if "|" in line and not line.startswith(("SOURCE", "UPDATED", "#")):
            name, kind = line.split("|", 1)
            if name not in kinds:
                order.append(name)
            kinds[name] = kinds.get(name) or kind
    stats = {}
    for line in open(os.path.join(HERE, "conquestcapped_stats_2026-12-20.txt"), encoding="utf-8"):
        line = line.rstrip("\n")
        if "|" in line and not line.startswith(("SOURCE", "#")):
            name, text = line.split("|", 1)
            stats[name] = text
    over = {}
    path = os.path.join(HERE, "tag_overrides.tsv")
    if os.path.exists(path):
        for line in open(path, encoding="utf-8"):
            line = line.rstrip("\n")
            if line and not line.startswith("#"):
                name, tags, why = (line.split("\t") + ["", ""])[:3]
                over[name] = (tags, why)
    unknown = [n for n in stats if n not in kinds] + [n for n in over if n not in kinds]
    count = {t: 0 for t in ORDER}
    none = 0
    with open(os.path.join(HERE, "tags.tsv"), "w", encoding="utf-8") as f:
        f.write("# item\ttags\tfrom\tmain stats\n")
        for name in order:
            if name in over:
                tags, src = over[name][0], "by hand: " + over[name][1]
            elif name in stats:
                tags, src = rule(stats[name], kinds[name]), "rule"
            else:
                tags, src = "", "no stats listed"
            for t in tags:
                count[t] += 1
            none += not tags
            f.write("%s\t%s\t%s\t%s\n" % (name, tags or "-", src, stats.get(name, "")))
    print("tagged %d items: %s; shown under every role: %d" % (len(order), ", ".join("%s %d" % (t, count[t]) for t in ORDER), none))
    if unknown:
        print("not on the loot list:", ", ".join(sorted(set(unknown))))


if __name__ == "__main__":
    main()
