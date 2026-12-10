#!/usr/bin/env python3
"""Build the CrunchCo "extra" dataset used by Monday Morning (own-dataset bonus).

The contest snapshot has lots and their expiry dates but says nothing about
WHERE in the warehouse a lot sits, or how damp each part of the building gets.
Sam's humidity problem is about the draftier zones, so this script adds:

  warehouseZones.csv        five storage zones with a draft factor and RH limit
  lotZones.csv              which zone each inventory lot (productInventory id) is in
  zoneHumidityReadings.csv  hourly indoor RH per zone, 2026-11-20 .. 2026-12-11,
                            with two winter-storm spells (Dec 1-3 and Dec 9-11)

Deterministic (fixed seed), so the repo and every reviewer get the same file.
Usage: python3 scripts/make_dataset.py [contest_dir] [out_dir]
"""
import csv
import math
import random
import sys
from datetime import datetime, timedelta
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CONTEST = Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "data" / "contest"
OUT = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "data" / "crunchco-extra"

# zone id, name, draft factor (0 = sealed, 1 = open dock), RH alert limit, what usually goes there
ZONES = [
    ("Z-DOCK", "Receiving dock (door 1-4)", 0.70, 72, ["Cookies", "Packaging"]),
    ("Z-A", "Aisle A, north wall", 0.55, 65, ["Cookies", "Snacks"]),
    ("Z-B", "Aisle B, centre racks", 0.30, 60, ["Candy", "Nuts", "Beverage"]),
    ("Z-C", "Aisle C, chocolate bay", 0.20, 55, ["Chocolate"]),
    ("Z-PACK", "Basket packing floor", 0.40, 60, ["Packaging", "Snacks", "Nuts"]),
]
STORMS = [  # (start, end, peak outdoor RH)
    (datetime(2026, 12, 1, 6), datetime(2026, 12, 3, 18), 97),
    (datetime(2026, 12, 9, 12), datetime(2026, 12, 11, 23), 95),
]


def outdoor_rh(ts: datetime, rnd: random.Random) -> float:
    # Harrisburg-ish December: 55-80 % with a daily cycle, wetter in storms.
    base = 66 + 9 * math.sin((ts.hour - 5) / 24 * 2 * math.pi + math.pi / 2)
    for start, end, peak in STORMS:
        if start <= ts <= end:
            span = (end - start).total_seconds()
            pos = (ts - start).total_seconds() / span
            base = max(base, peak - 18 * abs(pos - 0.5))
    return min(100.0, max(30.0, base + rnd.gauss(0, 3)))


def main() -> None:
    rnd = random.Random(20261211)
    OUT.mkdir(parents=True, exist_ok=True)

    with open(OUT / "warehouseZones.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["ZoneId", "LocationId", "Name", "DraftFactor", "RhAlertPct", "TypicalCategories"])
        for zid, name, draft, limit, cats in ZONES:
            w.writerow([zid, "LOC-WARE-001", name, draft, limit, "|".join(cats)])

    cat = {r["ID"]: r["Category"] for r in csv.DictReader(open(CONTEST / "products.csv"))}
    with open(OUT / "lotZones.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["InventoryId", "ProductId", "ZoneId"])
        for row in csv.DictReader(open(CONTEST / "productInventory.csv")):
            c = cat.get(row["ProductId"], "")
            options = [z[0] for z in ZONES if c in z[4]] or ["Z-B"]
            w.writerow([row["id"], row["ProductId"], rnd.choice(options)])

    with open(OUT / "zoneHumidityReadings.csv", "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["ZoneId", "ReadingTime", "IndoorRhPct", "OutdoorRhPct", "TempC"])
        ts = datetime(2026, 11, 20, 0)
        end = datetime(2026, 12, 11, 23)
        while ts <= end:
            out_rh = outdoor_rh(ts, rnd)
            for zid, _name, draft, _limit, _cats in ZONES:
                indoor = 38 + draft * (out_rh - 38) + rnd.gauss(0, 1.5)
                temp = 14 + (1 - draft) * 5 + rnd.gauss(0, 0.6)
                w.writerow([zid, ts.strftime("%Y-%m-%d %H:%M:%S"), round(indoor, 1), round(out_rh, 1), round(temp, 1)])
            ts += timedelta(hours=1)
    print(f"wrote {OUT}")


if __name__ == "__main__":
    main()
