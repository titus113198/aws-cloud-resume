"""Compare two private 'terraform state pull' snapshots without printing values."""
import argparse
import json
from pathlib import Path


def read_snapshot(path):
    try:
        snapshot = json.loads(path.read_bytes())
    except (OSError, ValueError):
        raise SystemExit("Stop. Missing, empty or unreadable Terraform snapshot.") from None
    if not (isinstance(snapshot, dict) and snapshot.get("version") == 4
            and isinstance(snapshot.get("serial"), int) and snapshot.get("lineage")
            and isinstance(snapshot.get("resources"), list)
            and isinstance(snapshot.get("outputs"), dict)):
        raise SystemExit("Stop. Expected a complete Terraform v4 state snapshot.")
    # Terraform can reorder independent validation records between state pulls.
    # Keep every record (including duplicates) and its full validation result.
    if isinstance(snapshot.get("check_results"), list):
        snapshot["check_results"].sort(key=lambda row: json.dumps(row, sort_keys=True))
    return snapshot


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("--managed", required=True, type=int,
                        help="Expected managed instance count from preflight")
    parser.add_argument("--same-backend", action="store_true",
                        help="Require unchanged lineage and serial before migration")
    args = parser.parse_args()
    before, after = map(read_snapshot, (args.before, args.after))
    if args.before.samefile(args.after):
        raise SystemExit("Stop. Provide two independently captured snapshots.")
    try:
        count = sum(len(r["instances"]) for r in before["resources"] if r["mode"] == "managed")
    except (KeyError, TypeError):
        raise SystemExit("Stop. Invalid resource inventory.") from None
    if not count or count != args.managed:
        raise SystemExit("Stop. Unexpected source inventory.")
    # Copying to an empty backend can assign a new lineage and reset the serial.
    changed = [key for key in ("lineage", "serial") if before.pop(key) != after.pop(key)]
    if args.same_backend and changed:
        raise SystemExit("Stop. Source backend metadata changed.")
    if json.dumps(before, sort_keys=True) != json.dumps(after, sort_keys=True):
        raise SystemExit("Stop. State content differs. Review both copies privately.")
    print(f"State content matches across {count} managed instances.")
    print("Changed backend metadata:", ", ".join(changed) or "none")


if __name__ == "__main__":
    main()
