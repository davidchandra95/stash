"""Rehearse native reads, edits and rollback on disposable library copies only."""
from contextlib import closing
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import re
import shutil
import sqlite3
import subprocess
import sys

SUPPORT = Path.home() / "Library/Application Support"
SCHEMA = 23


def check(condition, message):
    if not condition:
        raise RuntimeError(message)


def snapshot(source, target):
    target.mkdir()
    path = target / "library.sqlite3"
    uri = (source / path.name).as_uri() + "?mode=ro"
    with closing(sqlite3.connect(uri, uri=True)) as live, closing(sqlite3.connect(path)) as db:
        live.backup(db)
        validate(db)
        pending = db.execute("SELECT count(*) FROM file_operations WHERE state IN ('prepared','applied')").fetchone()[0]
        check(not pending, "Pending file operations. Finish them in the originating app before migration.")
        dirty = {row[0] for row in db.execute("SELECT id FROM sync_dirty WHERE kind='note'")}
        # Journal payloads and Trash locations can contain absolute paths, even
        # after changing a root. Reconstruct only the cached Markdown in the copy.
        db.executescript("""
            DELETE FROM sync_state;
            INSERT INTO sync_state(id,device) VALUES(1,lower(hex(randomblob(16))));
            DELETE FROM sync_dirty; DELETE FROM sync_versions; DELETE FROM sync_outbox; DELETE FROM sync_inbox;
            DELETE FROM file_operations;
        """)
        for index, (root,) in enumerate(db.execute("SELECT id FROM linked_roots").fetchall()):
            folder = target / f"root-{index}"
            folder.mkdir()
            db.execute("UPDATE linked_roots SET path=? WHERE id=?", (str(folder), root))
            rows = db.execute("SELECT note_id,relative_path,trash_path,markdown FROM linked_notes WHERE root_id=?", (root,))
            for i, (note, name, trash, markdown) in enumerate(rows):
                file = folder / name
                if trash is not None:
                    file = target / "file-trash" / f"{index}-{i}.md"
                    db.execute("UPDATE linked_notes SET trash_path=? WHERE note_id=?", (str(file), note))
                else:
                    check(file.resolve().is_relative_to(folder), "Unsafe relative Markdown path.")
                file.parent.mkdir(parents=True, exist_ok=True)
                with file.open("xb") as stream:
                    stream.write(markdown.encode())
        db.commit()
        for pdf, digest in db.execute("SELECT id,fingerprint FROM pdf_documents"):
            check(re.fullmatch(r"[\w-]+", pdf), "Invalid PDF identifier.")
            origin = source / "pdfs" / (pdf + ".pdf")
            check(not origin.is_symlink() and origin.is_file(), "Missing PDF file.")
            dest = target / "pdfs" / origin.name
            dest.parent.mkdir(exist_ok=True)
            shutil.copyfile(origin, dest)
            with dest.open("rb") as stream:
                h = sha256()
                for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                    h.update(chunk)
                check(h.hexdigest() == digest, "PDF fingerprint mismatch.")
    return path, dirty


def validate(db):
    check(db.execute("PRAGMA user_version").fetchone()[0] == SCHEMA, "Unexpected library schema.")
    check(db.execute("PRAGMA integrity_check").fetchall() == [("ok",)], "SQLite integrity check failed.")
    check(not db.execute("PRAGMA foreign_key_check").fetchone(), "Broken library references.")


def inventory(db):
    # Compare every restored table, including local revisions and history.
    tables = db.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")
    result = {}
    for (name,) in tables:
        rows = db.execute('SELECT * FROM "' + name.replace('"', '""') + '"')
        result[name] = sorted(sha256(repr(row).encode()).digest() for row in rows)
    return result


def compare(old, new):
    # Local revisions, operation IDs and timestamps can differ on two devices.
    def indexed(db, table):
        fields = db.execute("PRAGMA table_info(" + table + ")").fetchall()
        keys = [index for index, field in enumerate(fields) if field[5]]
        check(keys, "Missing primary key for " + table)
        ignored = {"revision", "last_op", "created", "updated", "plain_text"}
        return {tuple(row[i] for i in keys): sha256(repr(tuple(
                    value for index, value in enumerate(row) if fields[index][1] not in ignored
                )).encode()).digest() for row in db.execute("SELECT * FROM " + table)}

    with closing(sqlite3.connect(old[0])) as a, closing(sqlite3.connect(new[0])) as b:
        for table in ("notes", "tasks", "projects", "habits", "habit_checkins", "notebooks",
                      "note_notebooks", "pdf_documents", "linked_notes", "preferences", "note_versions"):
            left, right = indexed(a, table), indexed(b, table)
            common = left.keys() & right.keys()
            changed = [key for key in common if left[key] != right[key]]
            print(f"Copy: {table} shared {len(common)}, prototype only {len(left)-len(common)}, "
                  f"native only {len(right)-len(common)}, different {len(changed)}")
            if table == "notes":
                newer = pending = historical = 0
                for (note,) in changed:
                    stamp, text = a.execute("SELECT updated,plain_text FROM notes WHERE id=?", (note,)).fetchone()
                    newer += b.execute("SELECT updated FROM notes WHERE id=?", (note,)).fetchone()[0] > stamp
                    pending += note in new[1]
                    historical += bool(b.execute("SELECT 1 FROM note_versions WHERE note_id=? AND plain_text=? LIMIT 1",
                                                 (note, text)).fetchone())
                print(f"Copy: differing notes newer in native {newer}, pending there {pending}, "
                      f"prototype text in native history {historical}")


def exercise(path):
    folder = path.parent
    with closing(sqlite3.connect(path)) as db:
        original = inventory(db)
        backup = folder / "restore.sqlite3"
        with closing(sqlite3.connect(backup)) as saved:
            db.backup(saved)
    files = {p: sha256(p.read_bytes()).digest() for p in folder.rglob("*.md")}
    (folder / ".isolated-copy").touch()
    proc = subprocess.run(["swift", "test", "--no-parallel", "--filter", "LibraryCopyTests"],
                          env=dict(os.environ, STASH_LIBRARY_COPY=str(folder)),
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    # Never forward raw test failures or private records.
    for line in proc.stdout.splitlines():
        if line.startswith("Copy: ") and not line.startswith("Copy:   "):
            print(line)
    check(proc.returncode == 0 and "Copy: opened" in proc.stdout, "Library round-trip test failed or did not run.")
    with closing(sqlite3.connect(path)) as db:
        validate(db)
        check(files == {p: sha256(p.read_bytes()).digest() for p in folder.rglob("*.md")}, "Linked files changed.")
        with closing(sqlite3.connect(backup)) as saved:
            saved.backup(db)
    with closing(sqlite3.connect(path)) as restored:
        validate(restored)
        check(inventory(restored) == original, "Restore did not reproduce the snapshot.")
    print("Copy: schema, integrity, linked bytes and database restore verified.")


def main():
    with TemporaryDirectory(prefix="stash-rehearsal-") as temp:
        copies = []
        for name in ["prototype", "native"]:
            source = SUPPORT / ("local.upnote2." + name)
            if name == "native" and not (source / "library.sqlite3").is_file():
                continue
            print("Copy: checking", name, flush=True)
            copies.append(snapshot(source, Path(temp).resolve() / name))
            exercise(copies[-1][0])
        if len(copies) == 2:
            compare(*copies)


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as error:
        sys.exit(str(error))
    except (sqlite3.Error, OSError) as error:
        sys.exit("Could not verify private library copy: " + type(error).__name__)
