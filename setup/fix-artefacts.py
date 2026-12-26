# UCU Map Kit setup: decompiler-artefact fixes, each one recorded with file:line. Run with the Editor closed. Idempotent.
#   py -3 fix-artefacts.py <project>/Assets/HBS-Decompiled      (setup-project.ps1 runs it after decompile.ps1)
import os, re, shutil, sys
if len(sys.argv) != 2 or not os.path.isdir(sys.argv[1]):
    sys.exit("usage: fix-artefacts.py <project>/Assets/HBS-Decompiled (an existing folder)")
root = sys.argv[1]  # Assets/HBS-Decompiled
# 1. Layout: Unity treats a folder named *.Framework as a native plugin bundle and skips its scripts.
src = os.path.join(root, 'BattleTech.Framework'); dst = os.path.join(root, 'BattleTech', 'Framework')
if os.path.isdir(src):
    os.makedirs(os.path.dirname(dst), exist_ok=True); shutil.move(src, dst)
    if os.path.exists(src + '.meta'): os.remove(src + '.meta')
    print(f"moved {src} -> {dst}")
def edit(rel, pat, rep, why):
    f = os.path.join(root, rel); t = open(f, encoding='utf-8').read()
    for m in list(re.finditer(pat, t))[::-1]:
        line = t[:m.start()].count('\n') + 1
        t = t[:m.start()] + m.expand(rep) + t[m.end():]
        print(f"edit {rel}:{line} {why}")
    open(f, 'w', encoding='utf-8', newline='').write(t)
# 2. Explicit interface accessor emitted as a method (CS0683); retail decompile has it too, UCU's source drops it.
edit(os.path.join('BattleTech.UI.TMProWrapper', 'HBS_InputField.cs'),
     r'\n(\t\[SpecialName\]\n)?\tTransform ICanvasElement\.get_transform\(\)\n\t\{\n\t\treturn base\.transform;\n\t\}\n', '\n',
     'removed explicit ICanvasElement.get_transform (CS0683)')
# 3. Nested type printed without its outer type (Dapper SqlMapper.GridReader, CS0246); baseline decompile prints SqlMapper.GridReader.
for rel in (os.path.join('HBS.Data', 'FileBackedSQLiteDB.cs'), os.path.join('BattleTech.Data', 'MetadataDatabase.cs')):
    edit(rel, r'(?<![\w.])GridReader(?= QueryMultiple)', 'SqlMapper.GridReader', 'GridReader -> SqlMapper.GridReader (CS0246)')
# 4. Constrained call on a generic receiver printed as a ref-local copy dance (CS8374); baseline decompile prints the plain assignment.
edit(os.path.join('UIWidgets', 'ListViewCustomHeight.cs'),
     r'ref TItem reference = ref (\w+);\n(\t+)TItem val = default\(TItem\);\n\t+if \(val == null\)\n\t+\{\n\t+val = reference;\n\t+reference = ref val;\n\t+\}\n\t+reference\.Height = CalculateItemHeight\(\1\);',
     r'\1.Height = CalculateItemHeight(\1);', 'ref-local copy dance -> plain assignment (CS8374)')
# 5. Query syntax assigning its range variable (CS1947); UCU's source and the baseline use method syntax.
edit(os.path.join('UIWidgets', 'ListViewBase.cs'),
     r'\(from x in selectedIndicies\n\t+where x != index\n\t+select \(x > index\) \? x-- : x\)\.ToList\(\)',
     'selectedIndicies.Where(x => x != index).Select(x => (x <= index) ? x : x--).ToList()', 'query syntax -> method syntax (CS1947)')
# 6. Unity 7 build codegen, removed rather than edited. A Unity 7 player assembly carries two types the build pipeline itself
# generates: the serialization factory `Assembly_<assembly>__SFR` and the module initializer `__UnityModuleInitialization`. ilspycmd
# prints them as ordinary source, and the Unity 7 pipeline generates the same types again when the kit project compiles:
# CS0101 (duplicate type) and CS0111 (duplicate member) on a23 — 1,008 errors in the first compile, all in the generated copies.
# The marker is Unity's own: [RequiredByAssembly] appears only on the generated factory methods and the generated Initialize().
# Removed by type-name pattern plus those attribute markers, not by a file list; the build regenerates both types.
codegen_type = re.compile(r'\[CompilerGenerated\]\s*(?:\r?\n\s*\[[^\]\r\n]+\]\s*)*'
                          r'(?:internal|public)?\s*static class (?:Assembly_[A-Za-z0-9_]+__SFR|__UnityModuleInitialization)\b')
assets = os.path.dirname(root.rstrip('/\\'))
removed = 0
for sub in ('HBS-Decompiled', 'Plugins/HBS-Decompiled-firstpass'):
    for folder, _, files in os.walk(os.path.join(assets, sub)):
        for name in files:
            if not name.endswith('.cs'):
                continue
            path = os.path.join(folder, name)
            text = open(path, encoding='utf-8').read()
            if '[RequiredByAssembly]' in text and codegen_type.search(text):
                os.remove(path)
                if os.path.exists(path + '.meta'):
                    os.remove(path + '.meta')
                print(f"removed {os.path.relpath(path, assets)} (Unity 7 build codegen; the build regenerates it)")
                removed += 1
print(f"codegen files removed={removed}")
# 7. Enum-to-int cast dropped inside an interpolated string (Unity 7 player assembly only). That compiler lowers $"...{(int)e}"
# to DefaultInterpolatedStringHandler.AppendFormatted<int>(e); ilspycmd prints {e}, which formats the enum's name. In the
# MetadataDatabase tag-set query that gives "WHERE ts.TagSetTypeId = Mood" and SQLite fails ("no such column: Mood"), so the
# preview's and the map settings' supported-mood lists throw (mapkit-urp P2). UCU's source and the Unity 6 decompile have the cast.
edit(os.path.join('BattleTech.Data', 'Tags_MDDExtenstions.cs'),
     r'(WHERE ts\.TagSetTypeId = \{)(tagSetType\})', r'\1(int)\2', 'enum interpolation -> (int) cast (SQL tag-set query)')
# 8. Object initializer on a struct with init-only properties printed as `T v = default(T);` and one `v.P = x;` per property
# (CS8852: an init-only property can only be assigned in an object initializer). UCU's source has `new T { P = x, ... }`
# (WeaponFactsQuery in AIAttackEvaluator.cs, UCU 3.1.12-2B). Found by type, not by a file list: every struct or class that
# declares an `init` accessor, then every such run of single-line assignments, put back as an initializer.
sources = []
for sub in ('HBS-Decompiled', 'Plugins/HBS-Decompiled-firstpass'):
    for folder, _, files in os.walk(os.path.join(assets, sub)):
        sources += [os.path.join(folder, name) for name in files if name.endswith('.cs')]
init_types = set()
for path in sources:
    text = open(path, encoding='utf-8').read()
    if re.search(r'\bget;\s*init;', text):
        init_types.update(re.findall(r'\b(?:struct|class)\s+(\w+)', text))
initializers = 0
if init_types:
    run = re.compile(r'^(\t+)(' + '|'.join(sorted(map(re.escape, init_types))) + r') (\w+) = default\(\2\);\n((?:\1\3\.\w+ = [^\n]*;\n)+)', re.M)
    def initializer(m):
        tabs, typ, var = m.group(1), m.group(2), m.group(3)
        rows = [row[len(tabs) + len(var) + 1:-1] for row in m.group(4).splitlines()]   # "P = x"
        if any(re.search(r'\b' + re.escape(var) + r'\b', row.split(' = ', 1)[1]) for row in rows):
            return m.group(0)   # a value that reads the variable itself is not an initializer
        return f"{tabs}{typ} {var} = new {typ}\n{tabs}{{\n" + ''.join(f"{tabs}\t{row},\n" for row in rows) + f"{tabs}}};\n"
    for path in sources:
        text = open(path, encoding='utf-8').read()
        if 'default(' not in text:
            continue
        for m in run.finditer(text):
            if initializer(m) != m.group(0):
                print(f"edit {os.path.relpath(path, root)}:{text[:m.start()].count(chr(10)) + 1} default({m.group(2)}) and assignments -> object initializer (CS8852)")
                initializers += 1
        fixed = run.sub(initializer, text)
        if fixed != text:
            open(path, 'w', encoding='utf-8', newline='').write(fixed)
print(f"init-only types={len(init_types)} initializers restored={initializers}")
# 9. Explicit interface implementation on a compiler-generated iterator returning a named tuple: ilspycmd omits tuple element
# names in the interface qualifier (`IEnumerator<(A, B)>.Current` / `IEnumerable<(A, B)>.GetEnumerator()`) while keeping them
# on the class base list and return type (CS0540 / CS8141, seen in UCU 3.2.5-3B BattleTech/UcuPadFocus.cs).
pad_focus = os.path.join('BattleTech', 'UcuPadFocus.cs')
if os.path.isfile(os.path.join(root, pad_focus)):
    edit(pad_focus,
         r'(?<=IEnumerator<)\(GameObject, Vector2\)(?=>\.Current)',
         '(GameObject control, Vector2 middle)',
         'restored tuple names on IEnumerator.Current (CS0540/CS8141)')
    edit(pad_focus,
         r'(?<=IEnumerable<)\(GameObject, Vector2\)(?=>\.GetEnumerator\(\))',
         '(GameObject control, Vector2 middle)',
         'restored tuple names on IEnumerable.GetEnumerator (CS0540/CS8141)')
