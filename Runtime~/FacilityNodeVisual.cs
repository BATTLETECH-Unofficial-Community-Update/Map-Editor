// UCU Map Kit: binds scene lights, beams, emissive lenses, or whole objects to a UcuFacilities node (facilities/<map>.json).
// Build Mod writes these bindings to mapkit-scene-extras.json and strips this component from the bundle; MapKitLoader wires
// them to UcuFacilities.SupplyChanged at runtime so cutting a camp generator shuts off every linked floodlight with no mod C#.
using UnityEngine;

namespace UCU.MapKit
{
    [AddComponentMenu("UCU Map Kit/Facility Node Visual")]
    public class FacilityNodeVisual : MonoBehaviour
    {
        [Tooltip("The node id in facilities/<map>.json whose supply drives these visuals (for example floodlight-south).")]
        public string nodeId = "";

        [Tooltip("The facility service required to keep these visuals active (usually power).")]
        public string service = "power";

        [Tooltip("Disable Unity Light and BTLight components under this object when the facility node loses supply.")]
        public bool toggleLights = true;

        [Tooltip("Disable child GameObjects whose name contains 'Beam' or 'Cone' when supply is lost.")]
        public bool toggleBeamChildren = true;

        [Tooltip("Toggle the entire GameObject active/inactive with facility supply.")]
        public bool toggleGameObject;
    }
}
