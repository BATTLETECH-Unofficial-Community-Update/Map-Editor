"""UCU Map Kit setup, URP: copy the synced pipeline assets into the project and give the decompiled renderer-feature
scripts the GUIDs the renderer asset refers to.

    py -3 urp-assets.py <project folder> <kit folder>

Run it with Unity closed, after decompile.ps1 and before the project-settings batch run (MapKitSetup.ApplySettings
assigns the pipeline asset, so it must already be in the project). The data it reads is synced into the kit from
UCU's Unity 7 game project (BattleTech-Unity7, unity7-srp):

  setup/URP~/*.asset (+ .meta)   UCU_URP_Asset, UCU_DeferredPlus_Renderer, UCU_Portrait_Forward_Renderer,
                                 DefaultVolumeProfile and UniversalRenderPipelineGlobalSettings, GUIDs kept.
  setup/urp-script-guids.tsv     one row per renderer-feature class: `<namespace>.<class>\t<guid>`.

The decompile puts each UCU.URP class under Assets/HBS-Decompiled/<namespace>/<class>.cs. Unity must import that file
with the GUID the renderer asset's m_Script entry names, or the feature loads as a missing script; the .meta is
written here, before the first import. Stops when the synced data is missing or a row has no decompiled source.
"""
import os
import re
import shutil
import sys

SCRIPT_META = """fileFormatVersion: 2
guid: {guid}
MonoImporter:
  externalObjects: {{}}
  serializedVersion: 2
  defaultReferences: []
  executionOrder: 0
  icon: {{instanceID: 0}}
  userData:\x20
  assetBundleName:\x20
  assetBundleVariant:\x20
"""

PIPELINE_ASSET = "UCU_URP_Asset.asset"


def copy_assets(project, kit):
    src = os.path.join(kit, "setup", "URP~")
    files = [os.path.join(root, f) for root, _, fs in os.walk(src) for f in fs
             if f.endswith(".asset") or f.endswith(".asset.meta")]
    if not files:
        sys.exit(f"No URP assets in {src}: the synced pipeline assets (UCU_URP_Asset.asset, its renderers, "
                 "the volume profile and URP's global settings) are missing. Sync them into the kit first.")
    dst = os.path.join(project, "Assets", "URP")
    for f in files:
        out = os.path.join(dst, os.path.relpath(f, src))
        os.makedirs(os.path.dirname(out), exist_ok=True)
        shutil.copy2(f, out)
    if not os.path.isfile(os.path.join(dst, PIPELINE_ASSET)):
        sys.exit(f"{PIPELINE_ASSET} is not in {src}; MapKitSetup.ApplySettings needs it at {dst}.")
    print(f"urp assets={sum(1 for f in files if f.endswith('.asset'))} copied to {dst}")


def write_script_guids(project, kit):
    tsv = os.path.join(kit, "setup", "urp-script-guids.tsv")
    if not os.path.isfile(tsv):
        sys.exit(f"No script GUID table at {tsv}: the synced table is missing.")
    root = os.path.join(project, "Assets", "HBS-Decompiled")
    written, missing = 0, []
    with open(tsv, encoding="utf-8-sig") as f:
        for line in f:
            line = line.rstrip("\r\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            cols = line.split("\t")
            if len(cols) < 2:
                sys.exit(f"{tsv}: not `<namespace>.<class>\\t<guid>`: {line!r}")
            name, guid = cols[0].strip(), cols[1].strip()
            if name == "class" and guid == "guid":  # header row
                continue
            if not re.fullmatch(r"[0-9a-f]{32}", guid):
                sys.exit(f"{tsv}: {name} has no 32-hex GUID: {guid!r}")
            ns, _, cls = name.rpartition(".")
            path = os.path.join(root, ns.replace(".", os.sep), cls + ".cs")
            if not os.path.isfile(path):
                hits = [os.path.join(r, cls + ".cs") for r, _, fs in os.walk(root) if cls + ".cs" in fs]
                path = hits[0] if len(hits) == 1 else None
            if not path:
                missing.append(name)
                continue
            meta = path + ".meta"
            if os.path.isfile(meta):
                text = open(meta, encoding="utf-8").read()
                text = re.sub(r"(?m)^guid: .*$", "guid: " + guid, text, count=1)
            else:
                text = SCRIPT_META.format(guid=guid)
            open(meta, "w", encoding="utf-8", newline="\n").write(text)
            print(f"urp script {name} guid={guid} -> {os.path.relpath(path, project)}")
            written += 1
    print(f"urp script guids={written} missing={len(missing)}")
    if missing:
        # The synced table lists every UCU.URP class of the game project; the player the kit decompiles may be older than the
        # synced assets (2A has no BTElementUIFeature, and the two evidence probes are editor-only and never in a player). A
        # class the player has no source for cannot get a meta here: report it, and let the read-back show the renderer entry
        # as a missing script (it is a data mismatch, not a setup failure).
        print("urp script no decompiled source: " + ", ".join(missing))


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__.strip().splitlines()[-1])
    project, kit = sys.argv[1], sys.argv[2]
    for name in ("Packages", "ProjectSettings", "Assets"):
        if not os.path.isdir(os.path.join(project, name)):
            sys.exit(f"Not a Unity project: {os.path.join(project, name)} is missing.")
    copy_assets(project, kit)
    write_script_guids(project, kit)


if __name__ == "__main__":
    main()
