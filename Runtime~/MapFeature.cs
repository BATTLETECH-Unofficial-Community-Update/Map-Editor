// UCU Map Kit: a map feature marker, the component a map maker puts on a thing or a place that the AI should know about.
// Build Mod writes the markers to combatAiFeatures/<map id>.json (Editor~/MapFeatures.cs), which the UCP-CombatAI mod reads.
// The component itself is for the Editor only: Build Mod leaves it out of the map's bundle, because the game has no such script.
// The enum members carry the names of that file format; InspectorName gives the plain ones.
using UnityEngine;

namespace UCU.MapKit
{
    public enum MapFeatureType
    {
        [InspectorName("Explosive prop")] VolatileProp,
        [InspectorName("Hazard or buff area")] HazardOrBuffZone,
        [InspectorName("Barrier or bridge")] DestructibleBarrier,
        [InspectorName("Console")] InteractableNode,
        [InspectorName("Hint point")] TacticalAnchor,
    }

    public enum MapFeatureCost
    {
        [InspectorName("Nothing")] None,
        [InspectorName("A free action")] FreeAction,
        [InspectorName("The unit's move")] ConsumesMovement,
        [InspectorName("The unit's attack")] ConsumesFiring,
        [InspectorName("The whole turn")] ConsumesFullActivation,
    }

    [DisallowMultipleComponent]
    [AddComponentMenu("UCU Map Kit/Map Feature")]
    public class MapFeature : MonoBehaviour
    {
        [Tooltip("What this is. The fields below change with it.")]
        public MapFeatureType type = MapFeatureType.HazardOrBuffZone;

        [Tooltip("The feature's name in the exported file. A mod that makes a console work looks for it. Empty uses the object's name.")]
        public string id = "";

        [Min(1f), Tooltip("How far it reaches from its centre, in metres. A hex is 24 m wide.")]
        public float radius = 36f;

        [Tooltip("Damage to a unit inside the radius. For a barrier or bridge: damage to a unit on it when it goes down (0 counts as 75). For a console: damage it does to the enemy.")]
        public float damage;

        [Tooltip("Heat a unit gains inside the radius. A negative number cools it.")]
        public float heat;

        [Tooltip("Stability damage to a unit inside the radius.")]
        public float stability;

        [Tooltip("Damage a unit is spared by standing here, for example behind good cover. On a console that costs nothing to use: how much it repairs.")]
        public float damageSaved;

        [Range(0f, 1f), Tooltip("How much this matters to the mission, from 0 (not at all) to 1. It draws the AI to an area, a console or a hint point, and to shooting a prop or a barrier.")]
        public float importance;

        [Tooltip("The AI rarely ends a move inside the radius. It may still walk through.")]
        public bool avoid;

        [Tooltip("What a unit gives up to use the console.")]
        public MapFeatureCost useCost = MapFeatureCost.None;

        [Min(1), Tooltip("How many units of one team can use the console in the same round.")]
        public int users = 1;

        [Tooltip("Only units that have all of these tags count it. Empty: every unit.")]
        public string[] neededTags = new string[0];

        [Tooltip("Roles this place suits, such as Sniper, Brawler, Scout or Flanker, or a unit tag. Empty: every unit.")]
        public string[] roles = new string[0];

        [Tooltip("The AI knows of it only when one of its units has it within sensor range. Off: every team knows it from the start.")]
        public bool hiddenUntilDetected;
    }
}
