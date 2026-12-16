"""UCU Map Kit: put the kit's Editor code where Unity 7 compiles it.

    py -3 install_editor_code.py <project folder> [<kit folder>]

Unity 7 compiles no script of a package that has no assembly definition, and the kit's code cannot have one: it uses the
game's code, which the decompile puts in the project's predefined Assembly-CSharp, and an assembly definition cannot
reference a predefined assembly (mapkit-urp P2: 0 kit types loaded from the package; an asmdef gave 213 CS0234). So the
kit keeps its C# in Editor~ (Unity imports nothing from a folder ending in ~, so nothing compiles twice), and this copies
it into <project>/Assets/MapKit/Editor, where it compiles into Assembly-CSharp-Editor beside the game code.

Setup runs it (step 7) from the installed package; run it again after updating the kit (README, "Updating the kit"). The
<kit folder> defaults to the installed package, <project>/Packages/com.ucu.mapkit. Each run replaces the folder's .cs
files with the kit's: a file the kit no longer has is deleted with its .meta. Each .meta is written once with a GUID made
from the file name, so the scripts keep their GUIDs across updates and across projects. A marker file says the folder is
a copy. Run it with Unity closed, or let Unity recompile when it regains focus.
"""
import hashlib
import os
import sys

DEST = os.path.join('Assets', 'MapKit', 'Editor')
MARKER = 'README-OVERWRITTEN.txt'
MARKER_TEXT = ('Copied from Packages/com.ucu.mapkit/Editor~ by the kit\'s setup (setup/install_editor_code.py).\n'
               'Replaced on every kit update: do not edit here. Edit the kit (Map-Editor, Editor~) instead.\n')
SCRIPT_META = """fileFormatVersion: 2
guid: {guid}
MonoImporter:
  externalObjects: {{}}
  serializedVersion: 2
  defaultReferences: []
  executionOrder: 0
  icon: {{instanceID: 0}}
  userData:
  assetBundleName:
  assetBundleVariant:
"""


def guid(name):
    return hashlib.md5(('com.ucu.mapkit/Editor~/' + name).encode('utf-8')).hexdigest()


def main(project, kit):
    src = os.path.join(kit, 'Editor~')
    if not os.path.isfile(os.path.join(kit, 'package.json')) or not os.path.isdir(src):
        sys.exit(f'{kit} is not the UCU Map Kit with an Editor~ folder')
    if not os.path.isdir(os.path.join(project, 'Assets')):
        sys.exit(f'{project} is not a Unity project (no Assets folder)')
    names = sorted(f for f in os.listdir(src) if f.endswith('.cs'))
    if not names:
        sys.exit(f'{src} holds no .cs files')
    dst = os.path.join(project, DEST)
    os.makedirs(dst, exist_ok=True)
    removed = 0
    for f in os.listdir(dst):
        if f.endswith('.cs') and f not in names:
            os.remove(os.path.join(dst, f))
            if os.path.exists(os.path.join(dst, f + '.meta')):
                os.remove(os.path.join(dst, f + '.meta'))
            removed += 1
    metas = 0
    for f in names:
        with open(os.path.join(src, f), 'rb') as h:
            data = h.read()
        with open(os.path.join(dst, f), 'wb') as h:
            h.write(data)
        meta = os.path.join(dst, f + '.meta')
        if not os.path.exists(meta):
            with open(meta, 'w', encoding='utf-8', newline='\n') as h:
                h.write(SCRIPT_META.format(guid=guid(f)))
            metas += 1
    with open(os.path.join(dst, MARKER), 'w', encoding='utf-8', newline='\n') as h:
        h.write(MARKER_TEXT)
    print(f'MAPKIT_EDITOR_CODE copied={len(names)} removed={removed} newMetas={metas} into {dst}')


if __name__ == '__main__':
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    project = os.path.abspath(sys.argv[1])
    kit = os.path.abspath(sys.argv[2]) if len(sys.argv) == 3 else os.path.join(project, 'Packages', 'com.ucu.mapkit')
    main(project, kit)
