"""Manage Bolt's launch-only allowlist locally. No network access."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import tempfile

from bolt_local_apps import LocalApps


def replace_file(path: Path, records: list) -> None:
    data = json.dumps(records, ensure_ascii=False, indent=2) + "\n"
    LocalApps.load(data)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(data)
            f.flush()
        except BaseException:
            f.close()
            temp.unlink(missing_ok=True)
            raise
    try:
        os.replace(temp, path)
    finally:
        temp.unlink(missing_ok=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--file", type=Path, required=True)
    commands = parser.add_subparsers(dest="op", required=True)
    commands.add_parser("list")
    add = commands.add_parser("add")
    add.add_argument("id")
    add.add_argument("name")
    add.add_argument("program", type=Path)
    remove = commands.add_parser("remove")
    remove.add_argument("id")
    args = parser.parse_args()
    try:
        records = []
        if args.file.exists():
            with args.file.open(encoding="utf-8-sig") as f:
                data = f.read(64_001)
            LocalApps.load(data)
            records = json.loads(data)
        if args.op == "list":
            for row in records:
                print(f'{row["id"]}: {row["title"]}')
            return
        if args.op == "add":
            if args.program.is_symlink():
                raise ValueError("Select the installed executable, not a link.")
            target = args.program.resolve(strict=True)
            roots = [Path(value).resolve() for name in ("ProgramFiles", "ProgramFiles(x86)")
                     if (value := os.environ.get(name))]
            if not any(target.is_relative_to(root) for root in roots):
                raise ValueError("Select an app installed in Program Files.")
            with target.open("rb") as f:
                digest = hashlib.file_digest(f, "sha256").hexdigest()
            records = [row for row in records if row["id"] != args.id]
            records.append({"id": args.id, "title": args.name, "path": str(target), "sha256": digest})
        else:
            remaining = [row for row in records if row["id"] != args.id]
            if len(remaining) == len(records):
                raise ValueError("No action with that ID.")
            records = remaining
        args.file.parent.mkdir(parents=True, exist_ok=True)
        replace_file(args.file, records)
    except (OSError, ValueError) as error:
        parser.exit(2, f"Not saved: {error}\n")
    print("Saved locally. Restart Bolt Peer to reload the action list.")


if __name__ == "__main__":
    main()
