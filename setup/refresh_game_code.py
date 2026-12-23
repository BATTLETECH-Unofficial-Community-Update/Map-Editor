"""UCU Map Kit: bring a set-up project's game code up to a newer UCU install, keeping every script's GUID.

    py -3 refresh_game_code.py <staged Assets folder> <project Assets folder>

update-project.ps1 -Ucu runs it. The staged folder is what setup's step 4 makes for a new project (decompile.ps1,
fix-artefacts.py and block-ns.py), made in a work folder instead: HBS-Decompiled, Plugins/HBS-Decompiled-firstpass,
Plugins/Managed, Plugins/x86_64/sqlite3.dll and StreamingAssets/MDD.

Why not delete and decompile again: Unity gave each decompiled script a GUID in its .meta on the project's first open,
and every scene and prefab names the game's components (encounter layers, spawners, the map's own objects) by that
GUID. A new .meta for the same script leaves those components as missing scripts. So this:

- copies every staged file over the project's, and leaves each existing .meta as it is;
- in the two game-code folders, deletes a .cs the new game code no longer has, with its .meta; when a script of the same
  file name appears once elsewhere in the new code (a class that moved namespace), its .meta moves with it, so its GUID
  is kept;
- never touches a .meta of a file it does not move or delete, and writes no new .meta (Unity makes those on import).

Prints one line per moved or deleted script and a summary line `MAPKIT_GAME_CODE ...`. Run it with Unity closed.
"""
import os
import shutil
import sys

CODE = ('HBS-Decompiled', os.path.join('Plugins', 'HBS-Decompiled-firstpass'))


def files(root):
    out = set()
    for folder, _, names in os.walk(root):
        for n in names:
            if not n.endswith('.meta'):
                out.add(os.path.relpath(os.path.join(folder, n), root))
    return out


def main(staged, project):
    for sub in CODE:
        if not os.path.isdir(os.path.join(staged, sub)):
            sys.exit(f'{staged} has no {sub}: run the decompile into it first')
    if not os.path.isdir(os.path.join(project, 'HBS-Decompiled')):
        sys.exit(f'{project} has no HBS-Decompiled: it is not a set-up kit project')
    moved = deleted = added = 0
    for sub in CODE:
        old = {f for f in files(os.path.join(project, sub)) if f.endswith('.cs')}
        new = {f for f in files(os.path.join(staged, sub)) if f.endswith('.cs')}
        gone, fresh = sorted(old - new), sorted(new - old)
        by_name = {}
        for f in fresh:
            by_name.setdefault(os.path.basename(f), []).append(f)
        for f in gone:
            src = os.path.join(project, sub, f)
            cands = by_name.get(os.path.basename(f), [])
            kept = False
            if len(cands) == 1 and os.path.exists(src + '.meta'):
                dst = os.path.join(project, sub, cands[0])
                if not os.path.exists(dst + '.meta'):
                    os.makedirs(os.path.dirname(dst), exist_ok=True)
                    shutil.move(src + '.meta', dst + '.meta')
                    print(f'moved {sub}/{f} -> {cands[0]} (GUID kept)')
                    moved += 1
                    kept = True
                    by_name[os.path.basename(f)] = []
            if os.path.exists(src):
                os.remove(src)
            if os.path.exists(src + '.meta'):
                os.remove(src + '.meta')
            if not kept:
                print(f'deleted {sub}/{f} (not in the new game code)')
                deleted += 1
        added += len(fresh)
    copied = 0
    for folder, _, names in os.walk(staged):
        rel = os.path.relpath(folder, staged)
        for n in names:
            if n.endswith('.meta'):
                continue
            dst_dir = os.path.join(project, rel)
            os.makedirs(dst_dir, exist_ok=True)
            shutil.copyfile(os.path.join(folder, n), os.path.join(dst_dir, n))
            copied += 1
    # Folders the delete emptied, with their .meta.
    emptied = 0
    for sub in CODE:
        for folder, dirs, names in os.walk(os.path.join(project, sub), topdown=False):
            if not os.listdir(folder) and folder != os.path.join(project, sub):
                os.rmdir(folder)
                if os.path.exists(folder + '.meta'):
                    os.remove(folder + '.meta')
                emptied += 1
    print(f'MAPKIT_GAME_CODE copied={copied} newScripts={added - moved} movedKeepingGuid={moved} deleted={deleted} emptyFoldersRemoved={emptied}')


if __name__ == '__main__':
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2]))
