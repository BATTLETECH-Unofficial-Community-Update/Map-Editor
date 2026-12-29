// UCU Map Kit: the way a 'Mech lance would walk a patrol, for the Mission Layouts window. In the game the AI plans each leg of a route
// over the hex grid (MoveAlongRouteNode, DynamicLongRangePathfinder): a step is open when no 4 m cell along it is too steep to climb,
// and the cheapest way wins. The cell heights here come from the same calls Export makes (MapMetaDataExporter), without an export.
// It is an estimate: it knows no other units, and vehicles climb less than 'Mechs.
using System;
using System.Collections.Generic;
using System.Linq;
using BattleTech;
using HBS.Math;
using UnityEngine;

namespace UCU.MapKit
{
    public enum PatrolPathUnitMode { Mech, Vehicle, Infantry }

    public class PatrolPaths
    {
        // The game's numbers for 'Mechs, vehicles, and foot infantry (MovementCapabilitiesDef / PathingCapabilitiesDef / DesignMaskDef).
        const float ArrivalRadius = 40f;
        readonly float maxGrade;
        readonly float maxSteepness;
        readonly float minMoveCost;
        readonly PatrolPathUnitMode mode;

        float MoveCost(TerrainMaskFlags type)
        {
            if (type == TerrainMaskFlags.MapBoundary || type == TerrainMaskFlags.Impassable || type == TerrainMaskFlags.DeepWater)
                return float.PositiveInfinity;
            if (mode == PatrolPathUnitMode.Vehicle)
            {
                return type switch
                {
                    TerrainMaskFlags.Road => 0.90f,
                    TerrainMaskFlags.Forest => float.PositiveInfinity,
                    TerrainMaskFlags.Rough => 1.75f,
                    TerrainMaskFlags.Water => 2.0f,
                    _ => 1.05f,
                };
            }
            if (mode == PatrolPathUnitMode.Infantry)
            {
                return type switch
                {
                    TerrainMaskFlags.Road => 0.95f,
                    TerrainMaskFlags.Forest or TerrainMaskFlags.Rough => 1.0f,
                    TerrainMaskFlags.Water => 1.8f,
                    _ => 1.0f,
                };
            }
            return type switch
            {
                TerrainMaskFlags.Road => 0.95f,
                TerrainMaskFlags.Forest or TerrainMaskFlags.Rough => 1.25f,
                TerrainMaskFlags.Water => 1.5f,
                _ => 1.05f,
            };
        }

        readonly Terrain terrain;
        readonly SplatMapInfo splat;
        readonly Rect[] playArea;
        readonly HexGrid grid = new HexGrid(null);
        readonly MapTerrainDataCell[,] cells;
        readonly Dictionary<(HexPoint3, HexPoint3), List<Vector3>> legs = new Dictionary<(HexPoint3, HexPoint3), List<Vector3>>();

        /// <summary>Reads the ground as it is now; later changes to the map need a new PatrolPaths. The layer sets the play area.</summary>
        public PatrolPaths(Terrain terrain, EncounterLayerData layer, PatrolPathUnitMode mode = PatrolPathUnitMode.Mech)
        {
            this.terrain = terrain;
            this.mode = mode;
            maxGrade = mode == PatrolPathUnitMode.Vehicle ? 0.45f : mode == PatrolPathUnitMode.Infantry ? 1.0f : 0.8f * 1.05f;
            maxSteepness = mode == PatrolPathUnitMode.Vehicle ? 26f : mode == PatrolPathUnitMode.Infantry ? 50f : 40f;
            minMoveCost = mode == PatrolPathUnitMode.Vehicle ? 0.90f : 0.95f;
            playArea = layer.GetComponentsInChildren<EncounterBoundaryRectGameLogic>(true).Select(r => r.GetRect()).ToArray();
            splat = terrain.GetComponent<SplatMapInfo>();
            if (splat == null) throw new InvalidOperationException(MapPreconditions.NoSplat);
            splat.LoadSplatData();
            Physics.SyncTransforms(); // the kit project keeps autoSyncTransforms off
            var size = terrain.terrainData.size;
            cells = new MapTerrainDataCell[(int)size.z / MapMetaDataExporter.cellSize, (int)size.x / MapMetaDataExporter.cellSize];
        }

        /// <summary>False once the map it read is closed.</summary>
        public bool Valid => terrain != null;

        /// <summary>The walked path of each leg of the route, in order; null where there is none. A leg starts where the last one ended.</summary>
        public List<List<Vector3>> Walk(LayoutPatrol patrol)
        {
            var points = patrol.Points.Select(p => p.World()).ToList();
            if (patrol.Transit == nameof(RouteTransitType.Circuit) && points.Count > 2) points.Add(points[0]);
            var walk = new List<List<Vector3>>();
            for (int i = 1; i < points.Count; i++) walk.Add(Leg(i > 1 && walk[i - 2] != null ? walk[i - 2].Last() : points[i - 1], points[i]));
            return walk;
        }

        List<Vector3> Leg(Vector3 from, Vector3 to)
        {
            var key = (grid.GetClosestHexPoint3OnGrid(from), grid.GetClosestHexPoint3OnGrid(to));
            if (!legs.TryGetValue(key, out var path)) legs[key] = path = Find(key.Item1, key.Item2);
            return path;
        }

        bool InPlayArea(Vector3 p) => playArea.Length == 0 || playArea.Any(r => r.Contains(new Vector2(p.x, p.z)));

        class Step : IComparable
        {
            public HexPoint3 hex;
            public Step previous;
            public float cost, estimate;
            public int CompareTo(object other) => estimate.CompareTo(((Step)other).estimate);
        }

        List<Vector3> Find(HexPoint3 from, HexPoint3 to)
        {
            Vector3 World(HexPoint3 hex) => grid.HexAxialToCartesian(new Vector2(hex.q, hex.r));
            var goal = World(to);
            bool keepInside = InPlayArea(World(from)); // a lance that starts outside the play area may walk in
            var open = new HeapQueue<Step>();
            var best = new Dictionary<HexPoint3, float> { [from] = 0f };
            open.Push(new Step { hex = from });
            while (!open.IsEmpty())
            {
                var step = open.PopMinimum();
                if (step.cost > best[step.hex]) continue;
                var at = World(step.hex);
                if (Vector3.Distance(at, goal) < ArrivalRadius)
                {
                    var path = new List<Vector3>();
                    for (; step != null; step = step.previous) path.Insert(0, World(step.hex));
                    return path;
                }
                for (int direction = 0; direction < 6; direction++)
                {
                    var hex = step.hex.Step(direction);
                    var next = World(hex);
                    if (keepInside && !InPlayArea(next) || Blocked(at, next) || Blocked(next, at)) continue;
                    var cell = CellAt(IndexOf(next));
                    if (cell.cachedSteepness > maxSteepness) continue;
                    float cost = step.cost + Vector3.Distance(at, next) * MoveCost(MapMetaData.GetPriorityTerrainMaskFlags(cell));
                    if (float.IsInfinity(cost) || best.TryGetValue(hex, out var known) && known <= cost) continue;
                    best[hex] = cost;
                    open.Push(new Step { hex = hex, previous = step, cost = cost, estimate = cost + Mathf.Max(0f, Vector3.Distance(next, goal) - ArrivalRadius) * minMoveCost });
                }
            }
            return null;
        }

        // PathNodeGrid.FindBlockerBetween: true where a neighbouring pair of cells on the line, beside it or around its end is too steep.
        bool Blocked(Vector3 from, Vector3 to)
        {
            Point a = IndexOf(from), b = IndexOf(to);
            if (!Inside(a) || !Inside(b)) return true;
            var line = BresenhamLineUtil.BresenhamLine(a, b);
            if (line.Count < 3) return false;
            var end = line[line.Count - 1]; // can be one cell past b
            for (int x = -1; x <= 1; x++)
                for (int z = -1; z <= 1; z++)
                    if (Inside(new Point(end.X + x, end.Z + z)) && TooSteep(end, x, z)) return true;
            for (int i = 1; i < line.Count; i++)
            {
                var p = line[i - 1];
                int x = line[i].X - p.X, z = line[i].Z - p.Z;
                if (TooSteep(p, x, z)) return true;
                if (x != 0 && z != 0 ? TooSteep(p, x, 0) || TooSteep(p, 0, z) : TooSteep(p, z, x) || TooSteep(p, -z, -x)) return true;
            }
            return false;
        }

        bool TooSteep(Point p, int x, int z) => PathNodeGrid.CheckForBlocker(CellAt(p).cachedHeight, CellAt(new Point(p.X + x, p.Z + z)).cachedHeight,
            maxGrade, MapMetaDataExporter.cellSize * (x != 0 && z != 0 ? 1.414f : 1f));

        bool Inside(Point p) => p.X >= 1 && p.Z >= 1 && p.X < cells.GetLength(1) - 1 && p.Z < cells.GetLength(0) - 1;

        // A cell's ground is centred on its corner (MapMetaData.GetXIndex adds half a cell before it divides).
        Point IndexOf(Vector3 world)
        {
            var local = (world - terrain.transform.position) / MapMetaDataExporter.cellSize;
            return new Point(Mathf.FloorToInt(local.x + 0.5f), Mathf.FloorToInt(local.z + 0.5f));
        }

        // One cell as Export writes it: the average ground, and the collider of a building where at least 8 of 16 rays hit it
        MapTerrainDataCell CellAt(Point p)
        {
            var cell = cells[p.Z, p.X];
            if (cell != null) return cell;
            int size = MapMetaDataExporter.cellSize;
            var ground = MapMetaDataExporter.CalculateAverageTerrainValues(terrain, p.X * size - size / 2f, p.Z * size - size / 2f, size, splat);
            cell = new MapTerrainDataCell { terrainHeight = ground.averageHeight, terrainSteepness = ground.averageSteepness, terrainMask = ground.terrainMaskFlags };
            var buildings = cell.MapEncounterLayerDataCell = new MapEncounterLayerDataCell();
            var corner = terrain.transform.position + new Vector3(p.X * size, 0f, p.Z * size);
            var column = new Vector3(corner.x + size / 2f, 0f, corner.z + size / 2f);
            if (Physics.OverlapBox(column, new Vector3(size / 2f, 1000f, size / 2f)).Any(c => c.GetComponentInParent<ObstructionGameLogic>() != null))
                for (int i = 0; i < size * size; i++)
                    foreach (var hit in Physics.RaycastAll(new Vector3(corner.x + i % size, 1000f, corner.z + i / size), Vector3.down))
                    {
                        var building = hit.transform.GetComponentInParent<ObstructionGameLogic>();
                        if (building != null && hit.point.y > cell.terrainHeight)
                            buildings.AddBuildingHit(new BuildingRaycastHit { buildingGuid = building.encounterObjectGuid, obstructionGameLogic = building, hitIndex = i,
                                buildingHeight = hit.point.y, buildingSteepness = Vector3.Angle(hit.normal, Vector3.up) });
                    }
            buildings.AverageTheBuildingHits();
            buildings.SortBuildingListByHeight();
            cell.UpdateCachedValues();
            return cells[p.Z, p.X] = cell;
        }
    }
}
