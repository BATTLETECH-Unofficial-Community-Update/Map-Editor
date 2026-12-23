using Newtonsoft.Json;
using UCU.MapKit.Mcp.Core;
using Xunit;

namespace UCU.MapKit.Mcp.Tests;

public class MissionLayoutTests
{
    // The text the kit's Mission Layouts window writes for World.Layout(): Newtonsoft, indented, fields in declaration order,
    // floats with a decimal point, the line ending of the platform (Newtonsoft writes Environment.NewLine), then "\n".
    static readonly string[] Expected =
    {
        "{", "  \"Version\": 1,", "  \"Map\": \"mapKit_test\",", "  \"Id\": \"standard\",", "  \"Name\": \"Standard route\",",
        "  \"Spawns\": [", "    {", "      \"Id\": \"garrison\",", "      \"LanceSpawnerGuid\": \"guid-1\",", "      \"Position\": {",
        "        \"x\": 120.0,", "        \"z\": -80.0", "      },", "      \"Heading\": 180.0", "    }", "  ],",
        "  \"Patrols\": [", "    {", "      \"Id\": \"perimeter\",", "      \"Transit\": \"Circuit\",", "      \"Points\": [",
        "        {", "          \"x\": 0.0,", "          \"z\": 0.0", "        },", "        {", "          \"x\": 96.0,", "          \"z\": 0.5", "        }",
        "      ]", "    }", "  ],",
        "  \"Zones\": [", "    {", "      \"Id\": \"gate\",", "      \"Position\": {", "        \"x\": 48.0,", "        \"z\": -48.0", "      },",
        "      \"Radius\": 72.0,", "      \"Visible\": false", "    }", "  ],",
        "  \"Modules\": [", "    {", "      \"Module\": \"PatrolRoute\",", "      \"With\": {", "        \"LanceSpawnerGuid\": \"@spawns/garrison\",",
        "        \"Patrol\": \"@patrols/perimeter\"", "      }", "    }", "  ]", "}",
    };
    static string ExpectedText => string.Join(Environment.NewLine, Expected) + "\n";

    [Fact]
    public void Text_is_the_kits_format()
    {
        Assert.Equal(ExpectedText, MissionLayouts.Text(World.Layout()));
    }

    [Fact]
    public void Read_then_text_gives_the_same_bytes()
    {
        var l = MissionLayouts.Parse(ExpectedText);
        Assert.Equal(ExpectedText, MissionLayouts.Text(l));
        Assert.Equal("garrison", l.Spawns[0].Id);
        Assert.Equal(0.5f, l.Patrols[0].Points[1].z);
    }

    [Theory]
    [InlineData("{\"Version\":1,\"Id\":\"a\",\"Speed\":3}", "Speed")]
    [InlineData("{\"Version\":2,\"Id\":\"a\"}", "Layout version 2 is not supported; this kit writes version 1.")]
    [InlineData("", "The file is empty.")]
    public void Read_refuses_what_the_kit_refuses(string text, string message)
    {
        var e = Assert.ThrowsAny<JsonException>(() => MissionLayouts.Parse(text));
        Assert.Contains(message, e.Message);
    }

    [Fact]
    public void Write_sets_the_map_and_backs_up_only_a_changed_file()
    {
        using var w = new World();
        var scene = w.Map("mapKit_test");
        var l = World.Layout(map: "somewhere_else");
        var first = MissionLayouts.Write(scene, l);
        Assert.Equal("mapKit_test", MissionLayouts.Read(first.File).Map);
        Assert.Null(first.Backup);
        Assert.Null(MissionLayouts.Write(scene, MissionLayouts.Read(first.File)).Backup); // unchanged: no backup
        Assert.Equal(Path.Combine(Path.GetDirectoryName(scene)!, "missionLayouts", "standard.json"), first.File);

        var t = new DateTime(2026, 12, 23, 10, 0, 0);
        for (int i = 0; i < 12; i++)
        {
            l.Name = "v" + i;
            var r = MissionLayouts.Write(scene, l, () => t.AddSeconds(i));
            Assert.NotNull(r.Backup);
        }
        var backups = MissionLayouts.Backups(scene, "standard");
        Assert.Equal(MissionLayouts.BackupsKept, backups.Length);
        Assert.EndsWith("standard.20261223-100011-000.json", backups[0]);
        Assert.Equal("v10", MissionLayouts.Read(backups[0]).Name); // the newest backup holds the save before the last
        Assert.DoesNotContain(MissionLayouts.Files(scene), f => f.Contains("backups~"));
    }

    [Theory]
    [InlineData("../escape")]
    [InlineData("a b")]
    [InlineData("")]
    public void Write_refuses_an_id_that_could_leave_the_folder(string id)
    {
        using var w = new World();
        var scene = w.Map("mapKit_test");
        Assert.Throws<KitException>(() => MissionLayouts.Write(scene, World.Layout(id: id)));
        Assert.False(Directory.Exists(Path.Combine(w.Project, "Assets", "MapKitMaps", "escape.json")));
    }

    [Fact]
    public void Problems_are_the_kits_words_and_scene_checks_are_not_checked()
    {
        var l = World.Layout(map: "other_map");
        l.Spawns.Add(new LayoutSpawn { Id = "garrison", LanceSpawnerGuid = "guid-2" });
        l.Patrols.Add(new LayoutPatrol { Id = "short", Points = { new LayoutPoint() } });
        l.Zones.Add(new LayoutZone { Id = "", Radius = 0 });
        l.modulesText = "[{\"With\":{\"A\":\"@zones/nowhere\",\"B\":\"@self/x\",\"C\":\"@patrols/perimeter\"}}]";
        var c = MissionLayouts.Problems("mapKit_test", l);
        Assert.Equal(new[]
        {
            "it is for map \"other_map\", not \"mapKit_test\". Open it in Mission Layouts and save it.",
            "two of its spawns are called \"garrison\".",
            "patrol \"short\" needs at least two points.",
            "one of its zones has no id.",
            "zone \"\" needs a radius above 0.",
            "its modules refer to @zones/nowhere, which the layout does not have.",
        }, c.Problems);
        Assert.Equal(3, c.NotChecked.Count); // two spawns, and the one-layer rule
        Assert.All(c.NotChecked, n => Assert.Contains("needs the open scene", n));
    }

    [Fact]
    public void A_clean_layout_has_no_problems()
    {
        var c = MissionLayouts.Problems("mapKit_test", World.Layout());
        Assert.Empty(c.Problems);
        Assert.Single(c.NotChecked);
    }

    [Fact]
    public void SendTo_writes_where_the_kit_does()
    {
        using var w = new World();
        var scene = w.Map("mapKit_test");
        MissionLayouts.Write(scene, World.Layout());
        var e = Assert.Throws<KitException>(() => MissionLayouts.SendTo(w.Ucu, scene, "standard"));
        Assert.Contains("is not installed", e.Message);

        w.InstallPackage("myMaps", "mapKit_test", "mapKit_two");
        var target = MissionLayouts.SendTo(w.Ucu, scene, "standard");
        Assert.Equal(Path.Combine(w.Mods, "myMaps", "mcData", "missionLayouts", "mapKit_test", "standard.json"), target);

        w.InstallMap("mapKit_test"); // the map's own mod wins over a package
        target = MissionLayouts.SendTo(w.Ucu, scene, "standard");
        Assert.Equal(Path.Combine(w.Mods, "mapKit_test", "mcData", "missionLayouts", "standard.json"), target);
        File.WriteAllText(target, "old");
        MissionLayouts.SendTo(w.Ucu, scene, "standard");
        Assert.Equal(File.ReadAllText(MissionLayouts.FileOf(scene, World.Layout())), File.ReadAllText(target));

        Assert.Contains("Save it first", Assert.Throws<KitException>(() => MissionLayouts.SendTo(w.Ucu, scene, "unsaved")).Message);
    }
}
