#!/usr/bin/env python3
"""Build Modules/BiSData.lua from tools/bis/dec/*.txt (rows copied from Wowhead's WoW Forever class guides).

One file per spec, named CLASS_Spec.txt. First line AUTHOR=<name>|UPDATED=<date>, then
    Slot|Rank label on the page|Item[=other faction's name]|Source
"X of {A,B}" means the page accepts either random suffix.

Since the raids opened (Dec 9) the guides rank raid drops and pre-raid gear in one table, so every row is
sorted into one of two lists:
  slots = pre-raid list (no raid drops). This is the readiness score shared on raid sign-ups.
  raid  = the guide's full ranking, raid drops included. Only for guides that rank raid gear yet.

Score rule (Blind Tiger's own, the guides give labels not numbers), then divided by the slot's best:
  BiS / Legendary = 1, Near BiS = 0.9, Amazing = 0.85, Great = 0.75, Good = 0.5, Okay / Fine / Decent = 0.35,
  Option / Situational / anything else = 0.25.
  Pre-raid list: a "Pre-raid BiS" / "Pre-BiS" / "Pre-raid Technical" label counts as 1, a "Realistic" or
  "Budget" pre-raid label as 0.75.
  Raid list: a row whose only label is a pre-raid one counts as Good (0.5), below the raid picks.
"""
import collections, glob, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
CLASSES = ["WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"]
SPECS = {
    "WARRIOR": ["Arms", "Fury", "Protection"], "PALADIN": ["Holy", "Protection", "Retribution"],
    "HUNTER": ["Beast Mastery", "Marksmanship", "Survival"], "ROGUE": ["Assassination", "Combat", "Subtlety"],
    "PRIEST": ["Discipline", "Holy", "Shadow"], "SHAMAN": ["Elemental", "Enhancement", "Restoration"],
    "MAGE": ["Arcane", "Fire", "Frost"], "WARLOCK": ["Affliction", "Demonology", "Destruction"],
    "DRUID": ["Balance", "Feral (Bear)", "Feral (Cat)", "Restoration"],
}
FILE_KEY = {"Beast_Mastery": "Beast Mastery", "Feral_Bear": "Feral (Bear)", "Feral_Cat": "Feral (Cat)"}
CLASS_NAME = {c: c.capitalize() for c in CLASSES}
URL_PATH = {"Beast Mastery": "beast-mastery/bis-gear", "Feral (Bear)": "feral/bis-gear-tank", "Feral (Cat)": "feral/bis-gear-dps"}
ARMOR = ["Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet"]
INV = {"Head": [1], "Neck": [2], "Shoulder": [3], "Back": [15], "Chest": [5], "Wrist": [9], "Hands": [10], "Waist": [6],
       "Legs": [7], "Feet": [8], "Ring 1": [11, 12], "Ring 2": [11, 12], "Trinket 1": [13, 14], "Trinket 2": [13, 14],
       "Main hand": [16], "Off hand": [17], "Two-hand": [16], "Ranged / Relic": [18]}
CANON = {"hand": "Hands", "hands": "Hands", "shoulders": "Shoulder", "main hand": "Main hand", "off hand": "Off hand",
         "two-hand": "Two-hand", "ranged": "Ranged / Relic", "wand": "Ranged / Relic", "relic": "Ranged / Relic",
         "idol": "Ranged / Relic", "totem": "Ranged / Relic", "libram": "Ranged / Relic"}

# Raid bosses (Hyjal Summit, The Barrow Deeps, Onyxia's Lair) and the words a guide uses for raid loot.
HYJAL = ["Bandalar", "Ancient of Decay", "Time-Lost Battalion", "Vaelorian", "Sylvestris Dusksong", "Old Gloomlurker",
         "Gharalis the Abyssal", "Kathris", "Anara Chillwind", "Elder Minderel", "Tracker Stillwind", "Council of Thorns",
         "Lady Starsong", "Mave Whisperwind", "Nythus", "Dreambound Cache", "The Wild King", "Hyjal Summit"]
BARROW = ["Chillhowl", "Elder Tangleclaw", "Khalith the Dreadspinner", "Well of Sorrow", "Amethrax", "Del'lynar Songwood",
          "Ravus", "Darlissa", "Sonya Darkhallow", "Umbrinoth", "Barrow Deeps"]
RAID_WORDS = ["Onyxia (", "Raid drop", "Raid token", "Legendary questline", "Unknown"]


def raid_of(how):
    if how == "Onyxia" or how.startswith("Onyxia ") or "Onyxia's Lair" in how: return "Onyxia's Lair"
    for b in HYJAL:
        if how.startswith(b): return "Hyjal Summit"
    for b in BARROW:
        if how.startswith(b): return "Barrow Deeps"
    for w in RAID_WORDS:
        if how.startswith(w): return "raid"
    if how.startswith("The Watchers"): return "rep"     # Barrow Deeps reputation: raid list only
    return None


def word_weight(part):
    l = part.lower()
    if "near bis" in l: return 0.9
    if "bis" in l or "legendary" in l or l == "set": return 1.0
    if "amazing" in l: return 0.85
    if "great" in l: return 0.75
    if "good" in l: return 0.5
    if "okay" in l or "fine" in l or "decent" in l: return 0.35
    return 0.25


def weights(label):
    """(pre-raid weight, raid weight) for a rank label such as 'Great, Pre-raid BiS' or 'Good (Budget Pre-BiS)'."""
    parts = [p.strip() for p in re.split(r"[,/()]", label) if p.strip()]
    pre = [p for p in parts if re.search(r"(?i)pre[- ]?(raid|bis)", p)]
    # "BiS vs Demons" / "BiS in Marsh and Swamp" is the best only against one kind of enemy or in one kind of
    # place: it stays as the row's note and doesn't count as BiS.
    other = [p for p in parts if p not in pre and not re.fullmatch(r"(?i)set|hit|technical|realistic", p)
             and not re.match(r"(?i)bis (vs|in|on|against)\b", p)]
    if pre:
        realistic = any(re.search(r"(?i)realistic|budget", p) for p in pre)
        pre_w = 0.75 if realistic else 1.0
    else:
        pre_w = max((word_weight(p) for p in other), default=0.25)
    raid_w = max((word_weight(p) for p in other), default=0.5) if other else 0.5
    return pre_w, raid_w


def note_for(label):
    m = re.search(r"\((.+)\)", label)
    words = m.group(1) if m else re.sub(r"(?i)\b(bis|great|good|option|optional|pre-?raid|pre-?bis|near|amazing)\b", "", label)
    words = words.strip(" ,/-")
    if re.fullmatch(r"(?i)(set|technical|realistic|alternative|)", words): return ""
    return words[:1].upper() + words[1:]


def parse_item(raw):
    name, also = raw.strip(), []
    if "=" in name:
        name, other = [x.strip() for x in name.split("=", 1)]
        also.append(other)
    m = re.match(r"(.+ of )\{(.+)\}$", name)
    if m:
        opts = [o.strip() for o in m.group(2).split(",")]
        name = m.group(1) + opts[0]
        also += [m.group(1) + o for o in opts[1:]]
    return name, also


def load():
    specs = {}
    for path in sorted(glob.glob(os.path.join(HERE, "dec", "*.txt"))):
        cls, key = os.path.basename(path)[:-4].split("_", 1)
        key = FILE_KEY.get(key, key)
        lines = [l.rstrip("\n") for l in open(path, encoding="utf-8") if l.strip()]
        head = dict(kv.split("=", 1) for kv in lines[0].split("|"))
        sp = specs[(cls, key)] = {"by": head["AUTHOR"], "asof": head["UPDATED"], "rows": collections.OrderedDict()}
        for n, line in enumerate(lines[1:], 2):
            parts = [p.strip() for p in line.split("|")]
            if len(parts) != 4: sys.exit("%s:%d bad row: %s" % (path, n, line))
            slot, label, item, how = parts
            slot = CANON.get(slot.lower(), slot)
            if slot not in INV and slot not in ("Ring", "Trinket"): sys.exit("%s:%d bad slot %s" % (path, n, slot))
            name, also = parse_item(item)
            rows = sp["rows"].setdefault(slot, [])
            if any(r["name"] == name for r in rows): continue
            raid = raid_of(how)
            if raid in ("Hyjal Summit", "Barrow Deeps", "Onyxia's Lair") and not how.startswith(raid):
                how = raid + ", " + how
            pre_w, raid_w = weights(label)
            rows.append({"name": name, "also": also, "how": how, "raid": bool(raid), "drop": raid not in (None, "rep"), "pre": pre_w, "full": raid_w,
                         "note": note_for(label)})
    return specs


def load_november():
    """The guides' pre-raid rows as read on 2026-11-23 (wowhead.txt). Some guides now show one pre-raid pick per slot;
    their earlier pre-raid alternatives back the new pick up, ranked below it."""
    old, cur = {}, None
    for line in open(os.path.join(HERE, "wowhead.txt"), encoding="utf-8"):
        line = line.rstrip("\n")
        if not line.strip() or line.startswith("#"): continue
        if line.startswith("@"):
            cls, key = line[1:].split("|")[:2]
            cur = old[(cls, key)] = collections.OrderedDict()
            continue
        slot, label, item, how = [p.strip() for p in line.split("|")]
        slot = CANON.get(slot.lower(), slot)
        name, also = parse_item(item)
        if raid_of(how): continue
        cur.setdefault(slot, []).append({"name": name, "also": also, "how": how, "raid": False,
                                         "pre": weights(label)[0] * 0.5, "full": 0.25,
                                         "note": "From the guide's November pre-raid list"})
    return old


def backfill(pre_rows, old_rows, all_rows):
    for slot, rows in (old_rows or {}).items():
        listed = {r["name"] for r in all_rows.get(slot, [])}
        want = 4 if slot in ("Ring", "Trinket") else 3
        have = pre_rows.setdefault(slot, [])
        for r in rows:
            if len(have) >= want: break
            if r["name"] not in listed and not any(h["name"] == r["name"] or r["name"] in h["also"] for h in have):
                have.append(dict(r))


def scored(rows, key, limit=4):
    rows = sorted(rows, key=lambda r: -r[key])[:limit]          # stable: page order inside a rank
    top = rows[0][key]
    return [dict(r, score=round(min(1.0, r[key] / top), 2)) for r in rows]


def pair(rows, which, key):
    """Rings and trinkets: slot 1 leads with the best pick, slot 2 with the second; the rest back both up."""
    rows = sorted(rows, key=lambda r: -r[key])
    if len(rows) <= which: return None
    return scored([rows[which]] + rows[2:], key, 4)


def build(R, key):
    slots = []
    def add(label, items):
        if items: slots.append({"slot": label, "inv": INV[label], "items": items})
    for s in ARMOR:
        add(s, scored(R[s], key) if R.get(s) else None)
    for s in ("Ring", "Trinket"):
        if R.get(s):
            add(s + " 1", pair(R[s], 0, key)); add(s + " 2", pair(R[s], 1, key))
    one, two = R.get("Main hand", []), R.get("Two-hand", [])
    if one or R.get("Off hand"):
        merged = [dict(r) for r in one]
        for r in two:
            if not any(m["name"] == r["name"] for m in merged):
                merged.append(dict(r, two=True, note=("Two-hander: also covers the off hand" + ("; " + r["note"] if r["note"] else ""))))
        add("Main hand", scored(merged, key, 5) if merged else None)
        add("Off hand", scored(R["Off hand"], key) if R.get("Off hand") else None)
    elif two:
        add("Two-hand", scored(two, key))
    add("Ranged / Relic", scored(R["Ranged / Relic"], key) if R.get("Ranged / Relic") else None)
    return slots


def q(s): return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def emit_slots(L, slots, indent):
    for s in slots:
        L.append(indent + "{ slot = %s, inv = { %s }, items = {" % (q(s["slot"]), ", ".join(map(str, s["inv"]))))
        for it in s["items"]:
            f = ["name = " + q(it["name"]), "how = " + q(it["how"]), "score = %g" % it["score"]]
            if it["also"]:
                f.append("ally = " + q(it["also"][0]))
                if len(it["also"]) > 1: f.append("also = { " + ", ".join(q(a) for a in it["also"][1:]) + " }")
            if it.get("two"): f.append("two = true")
            if it["note"]: f.append("note = " + q(it["note"]))
            L.append(indent + "    { " + ", ".join(f) + " },")
        L.append(indent + "} },")


def main():
    specs = load()
    november = load_november()
    missing = [(c, k) for c in CLASSES for k in SPECS[c] if (c, k) not in specs]
    if missing: sys.exit("no guide rows for %s" % missing)
    today = sys.argv[1] if len(sys.argv) > 1 else max(s["asof"] for s in specs.values())
    L = ["-- Blind Tiger: BiS lists for every spec. GENERATED by tools/bis/build.py; don't edit by hand.",
         "-- Source: the named authors' WoW Forever class guides on Wowhead (see list.by / list.url), read " + today + ".",
         "-- slots = pre-raid list (no raid drops; the readiness score). raid = the guide's ranking with raid drops.",
         "-- Score: BiS 1, Great 0.75, Good 0.5, Option 0.25 (see build.py), relative to the slot's best.",
         "-- Horde names first; 'ally' / 'also' list the other faction's name or another accepted random suffix.",
         "local _, ns = ...", "ns.BiSData = ns.BiSData or {}", "ns.BiSUpdated = " + q(today), ""]
    counts = collections.Counter()
    for cls in CLASSES:
        L.append("ns.BiSData.%s = {" % cls)
        for key in SPECS[cls]:
            sp = specs[(cls, key)]
            pre_rows = {s: [r for r in rows if not r["raid"]] for s, rows in sp["rows"].items()}
            backfill(pre_rows, november.get((cls, key)), sp["rows"])
            pre = build(pre_rows, "pre")
            has_raid = any(r.get("drop") for rows in sp["rows"].values() for r in rows)
            raid = build(sp["rows"], "full") if has_raid else None
            for name, slots in (("pre-raid", pre), ("raid", raid)):
                if slots is not None and not 16 <= len(slots) <= 17:
                    sys.exit("%s %s %s list has %d slots: %s" % (cls, key, name, len(slots), [s["slot"] for s in slots]))
            url = "https://www.wowhead.com/forever/guide/classes/%s/%s" % (
                cls.lower(), URL_PATH.get(key, key.lower() + "/bis-gear"))
            L.append("    [%s] = { label = %s, guides = 1, by = %s, asof = %s, url = %s, slots = {"
                     % (q(key), q(key + " " + CLASS_NAME[cls]), q(sp["by"]), q(sp["asof"]), q(url)))
            emit_slots(L, pre, "        ")
            if raid:
                L.append("    }, raid = {")
                emit_slots(L, raid, "        ")
                counts["raid"] += 1
            L.append("    } },")
            counts["specs"] += 1
        L.append("}")
        L.append("")
    open(os.path.join(ROOT, "Modules", "BiSData.lua"), "w", encoding="utf-8").write("\n".join(L))
    print("wrote BiSData.lua:", dict(counts), "updated", today)


if __name__ == "__main__":
    main()
