import os
import sys
from pathlib import Path

from ghost_store import get_ghost_path


def migrate(directory: Path):
    created_dirs = set()
    moved = 0

    with os.scandir(directory) as entries:
        for entry in entries:
            if not entry.is_file(follow_symlinks=False):
                continue

            target = get_ghost_path(directory, entry.name)
            if target.parent not in created_dirs:
                target.parent.mkdir(parents=True, exist_ok=True)
                created_dirs.add(target.parent)

            os.replace(entry.path, target)
            moved += 1
            if moved % 10000 == 0:
                print(f"Moved {moved} ghosts...")

    print(f"Done. Moved {moved} ghosts into {len(created_dirs)} directories.")


if __name__ == "__main__":
    ghosts_dir = Path(sys.argv[1] if len(sys.argv) > 1 else os.environ.get("GHOSTS_DIR", "./ghosts"))
    migrate(ghosts_dir)
