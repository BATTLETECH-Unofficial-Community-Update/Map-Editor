// UCU Map Kit: runs an action once on the Editor's next update tick. Used instead of EditorApplication.delayCall, which a
// backgrounded or minimized Unity 7 Editor never pumps (a modder's Editor behind another window, an agent run): a probe delayCall
// did not fire in 10 s while an update callback fired in 20 ms (mapkit-urp-p3m, MIDWAY, 2026-12-03).
using System;
using UnityEditor;

namespace UCU.MapKit
{
    public static class NextTick
    {
        public static void Run(Action action)
        {
            EditorApplication.CallbackFunction once = null;
            once = () => { EditorApplication.update -= once; action(); };
            EditorApplication.update += once;
        }
    }
}
