#!/usr/bin/env python3
"""Build an offline logo tournament and validate/analyze exported votes."""
import argparse
import base64
import hashlib
import json
import random
from collections import Counter, defaultdict
from pathlib import Path

CHOICES = {"left", "right", "left_double", "right_double", "reject_both"}
SATISFACTIONS = {"accept", "revise", "explore", "reject", None}
MIME = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".webp": "image/webp"}

def dump(obj):
    return json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":"))

def digest(data):
    return hashlib.sha256(data).hexdigest()

def load_manifest(path):
    path = Path(path).resolve()
    m = json.loads(path.read_text(encoding="utf-8"))
    assert isinstance(m, dict) and isinstance(m.get("project"), str) and isinstance(m.get("round_id"), str), "project and round_id are required"
    assert isinstance(m.get("seed"), int) and not isinstance(m["seed"], bool), "integer seed required"
    candidates = m.get("candidates")
    assert isinstance(candidates, list) and len(candidates) >= 2, "at least two candidates required"
    ids = set()
    images = []
    preview_hashes = []
    for c in candidates:
        assert isinstance(c, dict) and isinstance(c.get("id"), str) and c["id"].strip(), "candidate id required"
        assert c["id"] not in ids, f"duplicate id {c['id']}"
        ids.add(c["id"])
        assert isinstance(c.get("preview"), str) and c["preview"], "preview path required"
        rel = Path(c["preview"])
        assert not rel.is_absolute(), "use a project-relative preview path"
        preview = (path.parent / rel).resolve()
        assert path.parent in preview.parents, "preview must be inside the manifest directory"
        assert preview.suffix.lower() in MIME, "preview must be PNG, JPEG or WebP"
        data = preview.read_bytes()
        suffix = preview.suffix.lower()
        valid = (suffix == ".png" and data.startswith(b"\x89PNG\r\n\x1a\n")) or (suffix in {".jpg", ".jpeg"} and data.startswith(b"\xff\xd8")) or (suffix == ".webp" and data[:4] == b"RIFF" and data[8:12] == b"WEBP")
        assert valid, f"invalid preview header: {preview.name}"
        visual = c.get("visual", {})
        assert isinstance(visual, dict), "visual must be object"
        assert all(isinstance(v, list) and all(isinstance(x, str) and x.strip() for x in v) for v in visual.values()), "visual tags must be lists of strings"
        assert isinstance(c.get("production", {}), dict), "production must be object"
        images.append({"id": c["id"], "image": f"data:{MIME[suffix]};base64,{base64.b64encode(data).decode('ascii')}"})
        preview_hashes.append(digest(data))
    order = [c["id"] for c in candidates]
    random.Random(m["seed"]).shuffle(order)
    fingerprint = digest(dump({"manifest": m, "preview_hashes": preview_hashes, "order": order}).encode())
    return m, images, order, fingerprint

def replay(order, events):
    remaining, advancing = list(order), []
    round_num, byes = 1, []
    index = 0
    while True:
        if len(remaining) < 2:
            if remaining:
                advancing += remaining
                byes.append({"round": round_num, "id": remaining[0]})
            if len(advancing) < 2:
                assert index == len(events), "events after tournament finished"
                return {"round": round_num, "winner": advancing[0] if advancing else None, "done": True, "pair": None, "byes": byes}
            remaining, advancing = advancing, []
            round_num += 1
        left, right = remaining[:2]
        if index == len(events):
            return {"round": round_num, "winner": None, "done": False, "pair": [left, right], "byes": byes}
        e = events[index]
        assert isinstance(e, dict) and e.get("round") == round_num and e.get("left") == left and e.get("right") == right, f"unexpected match {index+1}"
        choice = e.get("choice")
        assert choice in CHOICES, f"invalid choice in match {index+1}"
        if choice.startswith("left"):
            advancing.append(left)
        elif choice.startswith("right"):
            advancing.append(right)
        remaining = remaining[2:]
        index += 1

def tagset(c, section):
    src = c.get(section, {})
    tags = set()
    for key, value in src.items():
        # Production metadata can contain flags and other data; keep only comparable provenance.
        if section == "production" and key not in {"orchestrator", "generation_model", "method", "tools", "source_formats"}:
            continue
        values = value if isinstance(value, list) else [value]
        tags.update(f"{key}={x}" for x in values if isinstance(x, str) and x.strip())
    return tags

def analyze(m, order, fingerprint, votes):
    assert votes.get("schema") == 1 and votes.get("round_id") == m["round_id"] and votes.get("fingerprint") == fingerprint, "vote file belongs to a different tournament"
    events = votes.get("events")
    assert isinstance(events, list), "events list required"
    state = replay(order, events)
    sat = votes.get("satisfaction")
    assert sat in SATISFACTIONS, "invalid satisfaction"
    assert not sat or state["done"], "final satisfaction requires completed tournament"
    assert state["winner"] is not None or sat not in {"accept", "revise"}, "no winner to accept or revise"
    notes = votes.get("notes", "")
    assert isinstance(notes, str), "notes must be text"
    candidates = {c["id"]: c for c in m["candidates"]}
    stats = {i: Counter(wins=0, losses=0, double_likes=0, rejects=0, byes=0) for i in candidates}
    association = {section: defaultdict(Counter) for section in ["visual", "production"]}
    for event in events:
        l, r, choice = event["left"], event["right"], event["choice"]
        if choice == "reject_both":
            for i in (l, r):
                stats[i]["rejects"] += 1
                for section, result in association.items():
                    for tag in tagset(candidates[i], section):
                        result[tag]["absolute_rejects"] += 1
            continue
        win, lose = (l, r) if choice.startswith("left") else (r, l)
        stats[win]["wins"] += 1
        stats[lose]["losses"] += 1
        strong = choice.endswith("_double")
        if strong:
            stats[win]["double_likes"] += 1
        for section, result in association.items():
            w, o = tagset(candidates[win], section), tagset(candidates[lose], section)
            for tag in w-o:
                result[tag]["exclusive_relative_wins"] += 1
            for tag in o-w:
                result[tag]["exclusive_relative_losses"] += 1
            if strong:
                for tag in w:
                    result[tag]["absolute_double_likes"] += 1
    for bye in state["byes"]:
        stats[bye["id"]]["byes"] += 1
    if state["winner"] is not None and sat:
        stats[state["winner"]]["final_" + sat] += 1
        for section, result in association.items():
            for tag in tagset(candidates[state["winner"]], section):
                result[tag]["final_" + sat] += 1
    return {
        "project": m["project"], "round_id": m["round_id"], "state": state, "satisfaction": sat, "notes": notes,
        "matches": len(events), "double_liked_ids": [i for i in order if stats[i]["double_likes"]],
        "candidate_stats": {i: dict(s) for i, s in stats.items()},
        "associations": {section: {k: dict(v) for k, v in sorted(result.items())} for section, result in association.items()},
        "interpretation": "Descriptive observations, not full rankings or calibrated scores. A losing comparison is relative, reject_both is absolute, a double-like is positively appealing. Shared tags do not differentiate a pair. Repeated candidates and correlated attributes confound inference; use controlled variants and user feedback."
    }

def main():
    p = argparse.ArgumentParser(description=__doc__)
    sub = p.add_subparsers(dest="command", required=True)
    b = sub.add_parser("build")
    b.add_argument("manifest")
    b.add_argument("--output", required=True)
    a = sub.add_parser("analyze")
    a.add_argument("manifest")
    a.add_argument("votes")
    a.add_argument("--output")
    args = p.parse_args()
    try:
        m, images, order, fingerprint = load_manifest(args.manifest)
        if args.command == "build":
            template = Path(__file__).resolve().parent.parent / "assets" / "tournament.html"
            payload = dump({"project": m["project"], "round_id": m["round_id"], "fingerprint": fingerprint, "order": order, "candidates": images})
            # Make JSON inert inside script element, even with hostile text in a manifest.
            payload = payload.replace("&", "\\u0026").replace("<", "\\u003c").replace(">", "\\u003e")
            output = Path(args.output)
            output.parent.mkdir(parents=True, exist_ok=True)
            output.write_text(template.read_text(encoding="utf-8").replace("__PAYLOAD_JSON__", payload, 1), encoding="utf-8")
            print(json.dumps({"output": str(output.resolve()), "fingerprint": fingerprint, "candidates": len(order), "order": order}, ensure_ascii=False))
        else:
            votes = json.loads(Path(args.votes).read_text(encoding="utf-8"))
            result = json.dumps(analyze(m, order, fingerprint, votes), ensure_ascii=False, indent=2)
            if args.output:
                output = Path(args.output)
                output.parent.mkdir(parents=True, exist_ok=True)
                output.write_text(result+"\n", encoding="utf-8")
                print(output.resolve())
            else:
                print(result)
    except (AssertionError, ValueError, KeyError, TypeError, OSError) as e:
        p.exit(2, f"Error: {e}\n")

if __name__ == "__main__":
    main()
