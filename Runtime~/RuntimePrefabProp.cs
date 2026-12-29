// UCU Map Kit: marks a scene placeholder to be hydrated at runtime from the game's DataManager (for example a crashed CAB
// aerospace fighter like chrprfvhcl_aero_shilone), keeping third-party or retail meshes out of the map AssetBundle.
// Build Mod writes these markers to mapkit-scene-extras.json and strips this component from the bundle; MapKitLoader mounts
// the prefab read-only on scene load and cleans it up on unload.
using UnityEngine;

namespace UCU.MapKit
{
    [DisallowMultipleComponent]
    [AddComponentMenu("UCU Map Kit/Runtime Prefab Prop")]
    public class RuntimePrefabProp : MonoBehaviour
    {
        [Tooltip("BattleTech DataManager prefab id to instantiate read-only at runtime (for example chrprfvhcl_aero_shilone).")]
        public string prefabId = "";

        [Tooltip("Hide MeshRenderers already under this placeholder once the runtime prefab mounts.")]
        public bool hideExistingRenderers = true;

        [Tooltip("Disable MonoBehaviours, Colliders, and Lights on the mounted runtime prefab so it acts as pure scenery.")]
        public bool disableRuntimeBehaviours = true;

        [Tooltip("Local position offset applied to the mounted runtime prefab.")]
        public Vector3 localOffset = Vector3.zero;

        [Tooltip("Local Euler rotation (degrees) applied to the mounted runtime prefab (for example a crash tilt).")]
        public Vector3 localEulerAngles = Vector3.zero;

        [Tooltip("Local scale applied to the mounted runtime prefab.")]
        public Vector3 localScale = Vector3.one;

        [Tooltip("Attach a pulsing amber emergency beacon point light to the mounted prop.")]
        public bool attachCrashBeacon;
    }
}
