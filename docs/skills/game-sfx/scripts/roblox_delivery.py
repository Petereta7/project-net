#!/usr/bin/env python3
"""Roblox delivery helpers: pre-roll for wind-up sounds, the upload quota planner, and the
repo-versus-live check. Reads files only; it never uploads and never edits Config.

  python3 roblox_delivery.py preroll OUT/spike_windup.wav --render-log OUT/spike_windup.render.json --name SpikeWindup
  python3 roblox_delivery.py preroll OUT/serve.wav --hit-ms 412
  python3 roblox_delivery.py quota --manifest docs/art/sfx/manifest.json                 # 100 / 30 days (unverified)
  python3 roblox_delivery.py quota --manifest M.json --verified --used 40 --first Spike,Receive
  python3 roblox_delivery.py quota --count 77 --limit 100
  python3 roblox_delivery.py live --config src/shared/Config.luau --manifest docs/art/sfx/manifest.json

preroll  A sound with a lead-in (a whoosh into a hit) must START PreRoll seconds before the contact
         frame. The hit time comes from the recipe (render_sfx.py writes pre_roll_ms) or from --hit-ms.
         It is never taken from "the loudest event": in a wind-up the loudest moment is often the
         whoosh's peak or the body's bloom, a few to tens of ms off the contact. The tool prints both,
         so the difference is on record, plus the Config line and the Luau scheduling rule.
quota    Every take is one upload. Roblox counts uploads per 30 days: 100 without ID verification,
         2,000 with it (the audio assets page; the Open Cloud page says 10 / 100: check the account).
         The planner splits what still lacks an asset id into 30-day batches, keeps the takes of one
         sound together, puts --first kinds first and holds back --reserve for re-uploads.
live     Flags every Config.Audio.Banks entry with an empty id (it plays nothing in the live game) and
         every manifest take without roblox_asset_id, and compares the two counts per bank.
         Exit code 0; with --strict, 1 when anything is flagged.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sfx_common as C  # noqa: E402
import sfx_metrics as M  # noqa: E402

QUOTA_UNVERIFIED = 100   # per 30 days, create.roblox.com/docs/audio/assets (read 2026-12)
QUOTA_VERIFIED = 2000
WINDOW_DAYS = 30


# ============================================================================ pre-roll
def preroll_info(x: np.ndarray, rate: int, hit_ms: float) -> dict:
    m = M.mono(x)
    n = max(1, int(0.005 * rate))
    env = np.convolve(m * m, np.ones(n) / n, mode="same")
    loudest_ms = float(np.argmax(env)) / rate * 1000.0
    hit = int(round(hit_ms * rate / 1000.0))
    return {"pre_roll_s": round(hit_ms / 1000.0, 3), "hit_ms": round(hit_ms, 2),
            "loudest_event_ms": round(loudest_ms, 2), "detected_hit_ms": round(M.main_hit_index(m, rate) / rate * 1000.0, 2),
            "hit_rise_db": round(M.hit_rise_db(m, rate, hit), 2), "duration_s": round(m.size / rate, 4),
            "lead_ms": round(C.onset_index(m, rel_db=-40.0, rate=rate) / rate * 1000.0, 2)}


def cmd_preroll(a) -> int:
    hit_ms = a.hit_ms
    if a.render_log:
        hit_ms = float(json.load(open(a.render_log))["pre_roll_ms"])
    if hit_ms is None:
        print("ERROR: give --render-log (from render_sfx.py) or --hit-ms; the hit time is not guessed")
        return 2
    x, rate, _ = C.read_audio(a.file)
    if hit_ms < 0 or hit_ms >= x.shape[0] / rate * 1000.0:
        print(f"ERROR: hit at {hit_ms:g} ms is outside the file ({x.shape[0] / rate * 1000.0:.0f} ms)")
        return 2
    r = preroll_info(x, rate, hit_ms)
    name = a.name or os.path.splitext(os.path.basename(a.file))[0]
    print(f"{os.path.basename(a.file)}: hit at {r['hit_ms']:.1f} ms of {r['duration_s'] * 1000:.0f} ms; "
          f"sound starts at {r['lead_ms']:.1f} ms")
    off = r["loudest_event_ms"] - r["hit_ms"]
    print(f"  loudest event at {r['loudest_event_ms']:.1f} ms ({off:+.1f} ms from the hit)"
          + ("  <- why the hit is fixed, not detected" if abs(off) > 5 else ""))
    if r["hit_rise_db"] < M.HIT_RISE_MIN_DB:
        print(f"  WARN hit-rise {r['hit_rise_db']:.1f} dB (< {M.HIT_RISE_MIN_DB:g}): the hit does not jump out of its lead-in")
    if r["lead_ms"] > 20:
        print(f"  WARN {r['lead_ms']:.0f} ms of silence before the lead-in: trim it, PreRoll shrinks by the same amount")
    if r["pre_roll_s"] < 0.005:
        print("  the hit is at the file start: no PreRoll needed (contact sound, lead <= 5 ms)")
        return 0
    print(f"Config:  {name} = {{ ..., PreRoll = {r['pre_roll_s']:g} }}, -- s from Play() to the hit; fixed by the recipe, not detected")
    print("Luau:    -- hitIn = seconds until the contact frame (known from the animation / the ball's path)")
    print("         -- hitIn >= PreRoll: task.delay(hitIn - PreRoll, play)")
    print("         -- hitIn <  PreRoll: sound.TimePosition = PreRoll - hitIn; sound:Play()   (skip the lead-in, keep the hit on time)")
    if a.json:
        json.dump(r, open(a.json, "w"), indent=1)
    return 0


# ============================================================================ quota
def plan_batches(groups: list[tuple[str, int]], limit: int, used: int = 0, reserve: int = 0) -> list[dict]:
    """groups: (name, uploads) in priority order. Returns 30-day batches: [{day, room, items: [(name, n)], total}].
    Takes of one sound stay in one batch unless the sound alone is bigger than a whole window."""
    cap = limit - reserve
    if cap <= 0:
        raise ValueError("limit - reserve must be > 0")
    batches, room, day, cur = [], max(0, cap - used), 0, []

    def close():
        nonlocal cur, room, day
        batches.append({"day": day, "items": cur, "total": sum(n for _, n in cur)})
        cur, room, day = [], cap, day + WINDOW_DAYS

    for name, n in groups:
        if n <= 0:
            continue
        while n > 0:
            if n <= room:
                cur.append((name, n))
                room -= n
                n = 0
            elif n > cap and room > 0:  # bigger than any window: split it
                cur.append((name, room))
                n -= room
                room = 0
                close()
            else:
                close()
    if cur or not batches:
        batches.append({"day": day, "items": cur, "total": sum(n for _, n in cur)})
    return [b for b in batches if b["items"]] or batches[:1]


def manifest_rows(path: str) -> list[dict]:
    man = json.load(open(path))
    return man.get("files", []) if isinstance(man, dict) else man


def has_id(row: dict) -> bool:
    v = row.get("roblox_asset_id", row.get("asset_id"))
    return v not in (None, "", 0, "0", "rbxassetid://0")


def take_group(row: dict) -> str:
    return re.sub(r"[_-]v\d+$", "", os.path.splitext(str(row.get("file", "?")))[0])


def cmd_quota(a) -> int:
    limit = a.limit or (QUOTA_VERIFIED if a.verified else QUOTA_UNVERIFIED)
    if a.count is not None:
        groups = [("uploads", a.count)]
        done = 0
    else:
        rows = manifest_rows(a.manifest)
        todo = [r for r in rows if not has_id(r)]
        done = len(rows) - len(todo)
        first = [w.strip().lower() for w in (a.first or "").split(",") if w.strip()]
        order: dict[str, list] = {}
        for r in todo:
            order.setdefault(take_group(r), []).append(r)

        def rank(item):
            g, rs = item
            kind = str(rs[0].get("kind", "")).lower()
            for i, w in enumerate(first):
                if w == kind or w in g.lower():
                    return i
            return len(first)
        groups = [(g, len(rs)) for g, rs in sorted(order.items(), key=rank)]
    need = sum(n for _, n in groups)
    try:
        batches = plan_batches(groups, limit, a.used, a.reserve)
    except ValueError as e:
        print(f"ERROR: {e}")
        return 2
    kind = "ID-verified" if a.verified else "unverified"
    print(f"uploads needed: {need} (one per take){f'; {done} already have an asset id' if done else ''}")
    print(f"quota: {limit} per {WINDOW_DAYS} days ({'--limit' if a.limit else kind}); used this window {a.used}; "
          f"held back for re-uploads {a.reserve}")
    for i, b in enumerate(batches, 1):
        when = "now" if b["day"] == 0 else f"day {b['day']}+"
        print(f"batch {i} ({when}): {b['total']} uploads")
        for name, n in b["items"]:
            print(f"    {n:3d}  {name}")
    if len(batches) > 1 and not a.verified and not a.limit:
        print(f"note: ID verification raises the quota to {QUOTA_VERIFIED} per {WINDOW_DAYS} days: everything fits in one batch. "
              "Or upload fewer takes of the rare sounds first.")
    print("check the account's real number before the first batch: https://create.roblox.com/docs/audio/assets "
          "(the Open Cloud page says 10 / 100; assume a rejected upload still counts: UNVERIFIED)")
    if a.json:
        json.dump({"need": need, "limit": limit, "batches": batches}, open(a.json, "w"), indent=1)
    return 0


# ============================================================================ repo vs live
BANK_RE = re.compile(r"^\s*(\w+)\s*=\s*\{\s*Ids\s*=\s*\{([^}]*)\}(.*)$")


def parse_banks(config_text: str) -> list[dict]:
    """Config.Audio.Banks entries: [{name, ids: [...], empty, comment}]. Line-based: one bank per line,
    the repo style (`Name = { Ids = { "", "" }, Group = ..., Volume = ... }, -- file stem`)."""
    m = re.search(r"\bAudio\s*=\s*\{", config_text)
    if not m:
        return []
    b = re.search(r"\bBanks\s*=\s*\{", config_text[m.end():])
    if not b:
        return []
    depth, out = 1, []
    for line in config_text[m.end() + b.end():].splitlines():
        code = line.split("--", 1)[0]
        hit = BANK_RE.match(line)
        if hit and depth == 1:
            ids = re.findall(r"\"([^\"]*)\"|'([^']*)'", hit.group(2))
            ids = [x or y for x, y in ids]
            empty = sum(1 for i in ids if re.sub(r"\D", "", i) in ("", "0"))
            comment = line.split("--", 1)[1].strip() if "--" in line else ""
            out.append({"name": hit.group(1), "ids": ids, "empty": empty, "comment": comment})
        depth += code.count("{") - code.count("}")
        if depth <= 0:
            break
    return out


def live_report(config_text: str, rows: list[dict]) -> dict:
    banks = parse_banks(config_text)
    by_group: dict[str, list[dict]] = {}
    for r in rows:
        by_group.setdefault(take_group(r), []).append(r)
    flags = []
    for b in banks:
        if b["empty"]:
            flags.append(f"bank {b['name']}: {b['empty']} of {len(b['ids'])} ids empty: silent in the live game")
        stem = re.search(r"(\w+/[A-Za-z0-9_]+?)(?:_v\d+(?:-\d+)?)?(?:\s|$|\()", b["comment"])
        if stem and stem.group(1) in by_group:
            n = len(by_group[stem.group(1)])
            if n != len(b["ids"]):
                flags.append(f"bank {b['name']}: {len(b['ids'])} id slots but {n} takes of {stem.group(1)} in the manifest")
        elif stem and rows:
            flags.append(f"bank {b['name']}: no manifest take named {stem.group(1)} (not made yet?)")
    no_id = [r for r in rows if not has_id(r)]
    if no_id:
        flags.append(f"manifest: {len(no_id)} of {len(rows)} takes have no roblox_asset_id (not uploaded, or the id was not written back)")
    return {"banks": len(banks), "banks_with_empty": sum(1 for b in banks if b["empty"]),
            "empty_ids": sum(b["empty"] for b in banks), "id_slots": sum(len(b["ids"]) for b in banks),
            "manifest_takes": len(rows), "manifest_without_id": len(no_id), "flags": flags}


def cmd_live(a) -> int:
    rows = manifest_rows(a.manifest) if a.manifest else []
    rep = live_report(open(a.config).read(), rows)
    if not rep["banks"]:
        print(f"ERROR: no Audio.Banks block found in {a.config}")
        return 2
    for f in rep["flags"]:
        print("FLAG " + f)
    print(f"SUMMARY: {rep['banks_with_empty']} of {rep['banks']} banks have empty ids ({rep['empty_ids']} of {rep['id_slots']} slots); "
          f"{rep['manifest_without_id']} of {rep['manifest_takes']} manifest takes have no asset id")
    if rep["empty_ids"] == rep["id_slots"]:
        print("The repo has the sounds; the live game has none of them. Upload (quota plan: `roblox_delivery.py quota`), "
              "write the ids into the manifest and Config, then run this again.")
    if a.json:
        json.dump(rep, open(a.json, "w"), indent=1)
    return 1 if a.strict and rep["flags"] else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("preroll", help="PreRoll for a sound with a lead-in before its hit")
    p.add_argument("file")
    p.add_argument("--render-log", help="<name>.render.json from render_sfx.py (has pre_roll_ms)")
    p.add_argument("--hit-ms", type=float, help="where the hit sits in the file, ms")
    p.add_argument("--name", help="Config key")
    p.add_argument("--json")
    p.set_defaults(fn=cmd_preroll)
    p = sub.add_parser("quota", help="plan uploads against the 30-day quota")
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--manifest", help="manifest.json: every row without roblox_asset_id is one upload")
    g.add_argument("--count", type=int, help="just a number of uploads")
    p.add_argument("--verified", action="store_true", help="ID-verified account: 2,000 per 30 days")
    p.add_argument("--limit", type=int, help="the account's real quota, if it differs")
    p.add_argument("--used", type=int, default=0, help="uploads already made in the current 30 days")
    p.add_argument("--reserve", type=int, default=10, help="uploads held back per window for re-uploads after listening")
    p.add_argument("--first", help="comma list of manifest kinds or name parts to upload first, e.g. Spike,Receive")
    p.add_argument("--json")
    p.set_defaults(fn=cmd_quota)
    p = sub.add_parser("live", help="repo vs live: empty Config ids, manifest takes without asset ids")
    p.add_argument("--config", default="src/shared/Config.luau")
    p.add_argument("--manifest")
    p.add_argument("--strict", action="store_true", help="exit 1 when anything is flagged")
    p.add_argument("--json")
    p.set_defaults(fn=cmd_live)
    a = ap.parse_args(argv)
    return a.fn(a)


if __name__ == "__main__":
    sys.exit(main())
