// MapKitLoader API check (DEVELOPING.md, "Shipping MapKitLoader"). A built MapKitLoader.dll names the types and members it uses
// by name and signature in its metadata; the runtime binds them on first use, and one that a UCU build no longer has throws
// (TypeLoadException, MissingMethodException, MissingFieldException) when the code that uses it first runs. This lists every
// such reference into the game's code (Assembly-CSharp), Unity's engine assemblies, Newtonsoft.Json and Harmony, and, given a UCU
// install, resolves each the way the runtime does: the assembly in <UCU>\Managed (Harmony: ModTek's, in
// Mods\ModTek\lib\coreclr10) at the same or a higher version, the type by namespace and name, the member by name and signature on
// that type or a base type in the same assembly. The .NET framework (System.*) is left out: a UCU 3.x player carries .NET 10's.
// It also checks the members the loader reaches by name through reflection (Reflected below; keep it in step with the loader's
// AccessTools and Field calls). No file is loaded or run.
//   dotnet run -c Release --project LoaderCheck~ -- <MapKitLoader.dll> [<UCU install>]
// Exit 0: everything resolves (or only the list was asked for). Exit 1: something is missing; each line says what.
using System;
using System.Collections.Generic;
using System.Collections.Immutable;
using System.IO;
using System.Linq;
using System.Reflection.Metadata;
using System.Reflection.Metadata.Ecma335;
using System.Reflection.PortableExecutable;

static class Program
{
    const string Game = "Assembly-CSharp";

    // Members the loader names in strings (AccessTools.Field/Method, Harmony patches by name, the Field helper in Launch.cs).
    static readonly (string type, string member, string kind)[] Reflected =
    {
        ("BattleTech.UI.MainMenu", "ShowFirstRunInfo", "method"),
        ("BattleTech.UI.MainMenu", "OnAddedToHierarchy", "method"),
        ("BattleTech.UI.MainMenu", "mainNavPanel", "field"),
        ("BattleTech.IntroCinematicLauncher", "Init", "method"),
        ("BattleTech.Data.MetadataDatabase", "Init", "method"),
        ("BattleTech.UI.SkirmishSettings_Beta", "instance", "field"),
        ("BattleTech.UI.SkirmishSettings_Beta", "mapModule", "field"),
        ("BattleTech.UI.SkirmishSettings_Beta", "playerLancePreview", "field"),
        ("BattleTech.UI.SkirmishSettings_Beta", "opponentLancePreview", "field"),
        ("BattleTech.Data.MapAndEncounters", "_encounters", "field"),
        ("BattleTech.UI.LancePreviewPanel", "allLanceDefs", "field"),
        ("BattleTech.UI.LancePreviewPanel", "lanceDropdown", "field"),
        ("BattleTech.UI.Briefing", "startButton", "field"),
        ("BattleTech.UI.Briefing", "GenerateCloseEvent", "method"),
        ("BattleTech.Rendering.TerrainMaterialSetup", "OnEnable", "method"),
        ("BattleTech.LevelLoadRequestListener", "OnRequestLevelLoad", "method"),
        ("BattleTech.LevelLoadRequestListener", "request", "field"),
    };

    static int Main(string[] args)
    {
        if (args.Length < 1 || args.Length > 2)
        {
            Console.Error.WriteLine("usage: LoaderCheck <MapKitLoader.dll> [<UCU install>]");
            return 2;
        }
        using var loaderPe = new PEReader(File.OpenRead(args[0]));
        var loader = loaderPe.GetMetadataReader();
        var assemblies = loader.AssemblyReferences.Select(h => loader.GetAssemblyReference(h))
            .Where(a => Checked(loader.GetString(a.Name))).ToDictionary(a => loader.GetString(a.Name), a => a.Version);
        var refs = References(loader).Distinct().OrderBy(r => r.text).ToList();
        if (args.Length == 1)
        {
            foreach (var a in assemblies.OrderBy(a => a.Key)) Console.WriteLine($"assembly {a.Key} {a.Value}");
            foreach (var r in refs) Console.WriteLine(r.assembly + ": " + r.text);
            foreach (var r in Reflected) Console.WriteLine($"{Game}: reflected {r.kind} {r.type}::{r.member}");
            Console.WriteLine($"LOADERCHECK assemblies={assemblies.Count} references={refs.Count} reflected={Reflected.Length}");
            return 0;
        }
        var ucu = args[1];
        var readers = new List<PEReader>();
        var index = new Dictionary<string, GameIndex>();
        int missing = 0;
        foreach (var a in assemblies.OrderBy(a => a.Key))
        {
            var path = a.Key == "0Harmony"
                ? (File.Exists(Path.Combine(ucu, "Mods", "ModTek", "lib", "coreclr10", "0Harmony.dll"))
                    ? Path.Combine(ucu, "Mods", "ModTek", "lib", "coreclr10", "0Harmony.dll")
                    : Path.Combine(ucu, "Mods", "ModTek", "lib", "0Harmony.dll"))
                : Path.Combine(ucu, "Managed", a.Key + ".dll");
            if (!File.Exists(path)) { Console.WriteLine($"MISSING assembly {a.Key} {a.Value}: no {path}"); missing++; continue; }
            var pe = new PEReader(File.OpenRead(path)); readers.Add(pe);
            var md = pe.GetMetadataReader();
            var have = md.GetAssemblyDefinition().Version;
            if (have < a.Value) { Console.WriteLine($"MISSING assembly {a.Key}: the loader needs {a.Value}, {path} is {have}"); missing++; }
            index[a.Key] = new GameIndex(md);
        }
        foreach (var r in refs)
            if (index.TryGetValue(r.assembly, out var gi) && !gi.Resolves(r.text)) { Console.WriteLine($"MISSING {r.assembly}: {r.text}"); missing++; }
        foreach (var r in Reflected)
            if (index.TryGetValue(Game, out var gi) && !gi.HasNamed(r.type, r.member, r.kind)) { Console.WriteLine($"MISSING {Game}: reflected {r.kind} {r.type}::{r.member}"); missing++; }
        foreach (var pe in readers) pe.Dispose();
        Console.WriteLine($"LOADERCHECK assemblies={assemblies.Count} references={refs.Count} reflected={Reflected.Length} missing={missing} loader={Path.GetFileName(args[0])} ucu={ucu}");
        return missing == 0 ? 0 : 1;
    }

    // Every assembly the loader references except the .NET framework, which the player carries whole.
    static bool Checked(string name) => !(name.StartsWith("System") || name.StartsWith("Microsoft.") || name == "mscorlib" || name == "netstandard");

    // "type T", "field T::name sig", "method T::name sig", with the assembly each resolves in: every TypeRef and MemberRef the
    // loader resolves outside the .NET framework.
    static IEnumerable<(string assembly, string text)> References(MetadataReader md)
    {
        var p = new Names(md);
        foreach (var h in md.TypeReferences)
            if (Scope(md, h) is string s && Checked(s)) yield return (s, "type " + p.TypeRefName(h));
        foreach (var h in md.MemberReferences)
        {
            var m = md.GetMemberReference(h);
            string parent = null, asm = null;
            if (m.Parent.Kind == HandleKind.TypeReference && Scope(md, (TypeReferenceHandle)m.Parent) is string s1 && Checked(s1))
            {
                parent = p.TypeRefName((TypeReferenceHandle)m.Parent);
                asm = s1;
            }
            else if (m.Parent.Kind == HandleKind.TypeSpecification)
            {
                // A member of a generic instance (LazySingletonBehavior<UIManager>.Instance): the generic type's definition.
                var spec = md.GetTypeSpecification((TypeSpecificationHandle)m.Parent);
                var br = md.GetBlobReader(spec.Signature);
                if (br.ReadByte() == (byte)SignatureTypeCode.GenericTypeInstance)
                {
                    br.ReadByte();
                    var handle = br.ReadTypeHandle();
                    if (handle.Kind == HandleKind.TypeReference && Scope(md, (TypeReferenceHandle)handle) is string s2 && Checked(s2))
                    {
                        parent = p.TypeRefName((TypeReferenceHandle)handle);
                        asm = s2;
                    }
                }
            }
            if (parent == null) continue;
            var name = md.GetString(m.Name);
            if (m.GetKind() == MemberReferenceKind.Field)
                yield return (asm, $"field {parent}::{name} {m.DecodeFieldSignature(p, null)}");
            else
                yield return (asm, $"method {parent}::{name} {Sig(m.DecodeMethodSignature(p, null))}");
        }
    }

    internal static string Sig(MethodSignature<string> s) =>
        (s.Header.IsInstance ? "instance " : "") + s.ReturnType + (s.GenericParameterCount > 0 ? "`" + s.GenericParameterCount : "") + "(" + string.Join(",", s.ParameterTypes) + ")";

    static string Scope(MetadataReader md, TypeReferenceHandle h)
    {
        var t = md.GetTypeReference(h);
        switch (t.ResolutionScope.Kind)
        {
            case HandleKind.AssemblyReference: return md.GetString(md.GetAssemblyReference((AssemblyReferenceHandle)t.ResolutionScope).Name);
            case HandleKind.TypeReference: return Scope(md, (TypeReferenceHandle)t.ResolutionScope);
            default: return null;
        }
    }

    // Type names as both files spell them, so a loader reference and a game definition compare as strings. Types from other
    // assemblies compare by full name, which is how the runtime finds them too (UnityEngine, System).
    sealed class Names : ISignatureTypeProvider<string, object>
    {
        readonly MetadataReader md;
        public Names(MetadataReader md) { this.md = md; }
        public string TypeRefName(TypeReferenceHandle h)
        {
            var t = md.GetTypeReference(h);
            var name = md.GetString(t.Name);
            if (t.ResolutionScope.Kind == HandleKind.TypeReference) return TypeRefName((TypeReferenceHandle)t.ResolutionScope) + "/" + name;
            var ns = md.GetString(t.Namespace);
            return ns.Length > 0 ? ns + "." + name : name;
        }
        public string TypeDefName(TypeDefinitionHandle h)
        {
            var t = md.GetTypeDefinition(h);
            var name = md.GetString(t.Name);
            var outer = t.GetDeclaringType();
            if (!outer.IsNil) return TypeDefName(outer) + "/" + name;
            var ns = md.GetString(t.Namespace);
            return ns.Length > 0 ? ns + "." + name : name;
        }
        public string GetPrimitiveType(PrimitiveTypeCode c) => c.ToString();
        public string GetTypeFromDefinition(MetadataReader r, TypeDefinitionHandle h, byte k) => TypeDefName(h);
        public string GetTypeFromReference(MetadataReader r, TypeReferenceHandle h, byte k) => TypeRefName(h);
        public string GetTypeFromSpecification(MetadataReader r, object c, TypeSpecificationHandle h, byte k) => r.GetTypeSpecification(h).DecodeSignature(this, c);
        public string GetSZArrayType(string e) => e + "[]";
        public string GetArrayType(string e, ArrayShape s) => e + "[" + new string(',', s.Rank - 1) + "]";
        public string GetByReferenceType(string e) => e + "&";
        public string GetPointerType(string e) => e + "*";
        public string GetPinnedType(string e) => e + " pinned";
        public string GetGenericInstantiation(string g, ImmutableArray<string> a) => g + "<" + string.Join(",", a) + ">";
        public string GetGenericTypeParameter(object c, int i) => "!" + i;
        public string GetGenericMethodParameter(object c, int i) => "!!" + i;
        public string GetFunctionPointerType(MethodSignature<string> s) => "fnptr " + Sig(s);
        public string GetModifiedType(string m, string u, bool req) => u + (req ? " modreq(" : " modopt(") + m + ")";
        public string GetTypeFromSerializedName(string n) => n;
        public PrimitiveTypeCode GetUnderlyingEnumType(string t) => PrimitiveTypeCode.Int32;
        public bool IsSystemType(string t) => t == "System.Type";
    }

    sealed class GameIndex
    {
        readonly MetadataReader md;
        readonly Names names;
        readonly Dictionary<string, TypeDefinitionHandle> types = new Dictionary<string, TypeDefinitionHandle>();
        public GameIndex(MetadataReader md)
        {
            this.md = md; names = new Names(md);
            foreach (var h in md.TypeDefinitions) types[names.TypeDefName(h)] = h;
        }

        IEnumerable<TypeDefinitionHandle> Chain(string type)
        {
            if (!types.TryGetValue(type, out var h)) yield break;
            for (int guard = 0; guard < 64 && !h.IsNil; guard++)
            {
                yield return h;
                var b = md.GetTypeDefinition(h).BaseType;
                string baseName = b.Kind == HandleKind.TypeDefinition ? names.TypeDefName((TypeDefinitionHandle)b)
                    : b.Kind == HandleKind.TypeSpecification ? GenericDefinition((TypeSpecificationHandle)b) : null;
                if (baseName == null || !types.TryGetValue(baseName, out h)) yield break;
            }
        }

        string GenericDefinition(TypeSpecificationHandle h)
        {
            var br = md.GetBlobReader(md.GetTypeSpecification(h).Signature);
            if (br.ReadByte() != (byte)SignatureTypeCode.GenericTypeInstance) return null;
            br.ReadByte();
            var t = br.ReadTypeHandle();
            return t.Kind == HandleKind.TypeDefinition ? names.TypeDefName((TypeDefinitionHandle)t) : null;
        }

        public bool Resolves(string reference)
        {
            var kind = reference.Substring(0, reference.IndexOf(' '));
            var rest = reference.Substring(kind.Length + 1);
            if (kind == "type") return types.ContainsKey(rest);
            var sep = rest.IndexOf("::", StringComparison.Ordinal);
            var type = rest.Substring(0, sep);
            var member = rest.Substring(sep + 2);
            var name = member.Substring(0, member.IndexOf(' '));
            var sig = member.Substring(name.Length + 1);
            foreach (var h in Chain(type))
            {
                var t = md.GetTypeDefinition(h);
                if (kind == "field")
                {
                    foreach (var f in t.GetFields())
                    {
                        var fd = md.GetFieldDefinition(f);
                        if (md.GetString(fd.Name) == name && fd.DecodeSignature(names, null) == sig) return true;
                    }
                }
                else
                {
                    foreach (var m in t.GetMethods())
                    {
                        var d = md.GetMethodDefinition(m);
                        if (md.GetString(d.Name) == name && Sig(d.DecodeSignature(names, null)) == sig) return true;
                    }
                }
            }
            return false;
        }

        public bool HasNamed(string type, string member, string kind)
        {
            foreach (var h in Chain(type))
            {
                var t = md.GetTypeDefinition(h);
                if (kind == "field" && t.GetFields().Any(f => md.GetString(md.GetFieldDefinition(f).Name) == member)) return true;
                if (kind == "method" && t.GetMethods().Any(m => md.GetString(md.GetMethodDefinition(m).Name) == member)) return true;
            }
            return false;
        }
    }
}
