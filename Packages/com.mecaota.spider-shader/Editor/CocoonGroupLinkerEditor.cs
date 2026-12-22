// Worlds SDK（UdonSharp）が入っているときだけコンパイルする。アバター用プロジェクトには CocoonGroupLinker が無いため
#if SPIDER_SHADER_WORLDS
#nullable disable
using System.Collections.Generic;
using System.Reflection;
using UdonSharp;
using UdonSharpEditor;
using UnityEditor;
using UnityEngine;

[CustomEditor(typeof(CocoonGroupLinker))]
public class CocoonGroupLinkerEditor : Editor
{
    private const string GroupProperty = "_GroupBulge";
    private const string RestraintCoreTypeName = "RestraintCore";
    private static readonly string[] FollowerTypeNames = { "PlayerBoneConstraint", "PlayerRestraintConstraint" };

    private Transform _collectRoot;

    private void OnEnable()
    {
        CocoonGroupLinker linker = target as CocoonGroupLinker;
        if (linker == null) return;
        Transform self = linker.transform;
        _collectRoot = self.parent != null ? self.parent : self;
    }

    public override void OnInspectorGUI()
    {
        if (UdonSharpGUI.DrawDefaultUdonSharpBehaviourHeader(target)) return;
        DrawDefaultInspector();

        CocoonGroupLinker linker = (CocoonGroupLinker)target;
        DrawChecks(linker);
        DrawCollect(linker);
    }

    private static void DrawChecks(CocoonGroupLinker linker)
    {
        Renderer[] decals = linker.decals;
        UdonSharpBehaviour[] followers = linker.followers;
        int decalCount = decals != null ? decals.Length : 0;
        int followerCount = followers != null ? followers.Length : 0;

        if (followerCount > 0 && followerCount != decalCount)
        {
            Warn("Followers は Decals と同じ数・同じ順に並べてください");
        }

        bool hasNull = false;
        HashSet<Renderer> seen = new HashSet<Renderer>();
        HashSet<Renderer> duplicated = new HashSet<Renderer>();
        for (int i = 0; i < decalCount; i++)
        {
            Renderer r = decals[i];
            if (r == null) { hasNull = true; continue; }
            if (!seen.Add(r)) { duplicated.Add(r); }
        }
        if (hasNull) { Warn("Decals に空の欄があります"); }
        foreach (Renderer r in duplicated)
        {
            Warn(r.name + " が Decals に 2 回以上入っています");
        }

        foreach (Renderer r in seen)
        {
            if (!IsGroupDecal(r))
            {
                Warn(r.name + " は mecaota/CocoonDecal ではないので、まとめる対象から外れます");
            }
            MeshFilter filter = r.GetComponent<MeshFilter>();
            Mesh mesh = filter != null ? filter.sharedMesh : null;
            if (mesh != null && !IsUnitBox(mesh.bounds))
            {
                Warn(r.name + " のメッシュが 1 辺 1 の箱ではありません。円筒の大きさがシェーダーとずれます(標準の Cube を使ってください)");
            }
            if ((GameObjectUtility.GetStaticEditorFlags(r.gameObject) & StaticEditorFlags.BatchingStatic) != 0)
            {
                Warn(r.name + " が Batching Static です。外してください");
            }
        }

        HashSet<UdonSharpBehaviour> seenFollowers = new HashSet<UdonSharpBehaviour>();
        for (int i = 0; i < followerCount; i++)
        {
            UdonSharpBehaviour f = followers[i];
            if (f == null || !seenFollowers.Add(f)) { continue; }
            if (!HasTargetPlayerId(f))
            {
                Warn(f.name + " に int の targetPlayerId がありません");
            }
        }

        if (followerCount == 0 && decalCount >= 2)
        {
            EditorGUILayout.HelpBox("Followers が空なので、くっついた他のプレイヤーの繭ともまとまります", MessageType.Info);
        }
    }

    private void DrawCollect(CocoonGroupLinker linker)
    {
        EditorGUILayout.Space();
        _collectRoot = (Transform)EditorGUILayout.ObjectField("集める元", _collectRoot, typeof(Transform), true);
        using (new EditorGUI.DisabledScope(_collectRoot == null))
        {
            if (GUILayout.Button("子から集める")) { Collect(_collectRoot); }
        }
    }

    private void Collect(Transform root)
    {
        List<Renderer> decals = new List<Renderer>();
        List<UdonSharpBehaviour> followers = new List<UdonSharpBehaviour>();
        HashSet<UnityEngine.Object> owners = new HashSet<UnityEngine.Object>();
        int found = 0;
        foreach (Renderer r in root.GetComponentsInChildren<Renderer>(true))
        {
            if (!IsGroupDecal(r)) { continue; }
            UdonSharpBehaviour follower = FindFollower(r.transform, root);
            if (follower != null)
            {
                found++;
                UnityEngine.Object owner = FindOwner(follower);
                if (owner != null) { owners.Add(owner); }
            }
            decals.Add(r);
            followers.Add(follower);
        }

        if (decals.Count == 0)
        {
            Debug.LogWarning("[CocoonGroupLinker] " + root.name + " の子に、まとめ描きできる繭(CocoonDecal)が見つかりませんでした。何も変えていません", target);
            return;
        }

        serializedObject.Update();
        SerializedProperty decalsProp = serializedObject.FindProperty("decals");
        SerializedProperty followersProp = serializedObject.FindProperty("followers");
        decalsProp.arraySize = decals.Count;
        for (int i = 0; i < decals.Count; i++)
        {
            decalsProp.GetArrayElementAtIndex(i).objectReferenceValue = decals[i];
        }
        followersProp.arraySize = found > 0 ? followers.Count : 0;
        for (int i = 0; i < followersProp.arraySize; i++)
        {
            followersProp.GetArrayElementAtIndex(i).objectReferenceValue = followers[i];
        }
        serializedObject.ApplyModifiedProperties();

        Debug.Log("[CocoonGroupLinker] " + root.name + " の子から Decals を " + decals.Count + " 個、Followers を " + found + " 個入れました", target);
        if (owners.Count >= 2)
        {
            Debug.LogWarning("[CocoonGroupLinker] 集めた繭の持ち主が複数に分かれています。linker は 1 人に 1 つ置き、集める元をその人の繭の親にしてください", target);
        }
    }

    private static UdonSharpBehaviour FindFollower(Transform from, Transform root)
    {
        // RestraintCore も targetPlayerId を持つので、同じ階層では追従スクリプトの型を先に見る
        for (Transform t = from; t != null; t = t.parent)
        {
            UdonSharpBehaviour[] behaviours = t.GetComponents<UdonSharpBehaviour>();
            foreach (UdonSharpBehaviour b in behaviours)
            {
                if (b != null && IsFollowerType(b.GetType())) { return b; }
            }
            foreach (UdonSharpBehaviour b in behaviours)
            {
                if (b != null && !IsTypeNamed(b.GetType(), RestraintCoreTypeName) && HasTargetPlayerId(b)) { return b; }
            }
            if (t == root) { break; }
        }
        return null;
    }

    private static UnityEngine.Object FindOwner(UdonSharpBehaviour follower)
    {
        // 追従スクリプトの core は集める元の外を指すことがあるので、親をたどる前に見る
        FieldInfo field = follower.GetType().GetField("core", BindingFlags.Public | BindingFlags.Instance);
        UnityEngine.Object core = field != null ? field.GetValue(follower) as UnityEngine.Object : null;
        if (core != null && IsTypeNamed(core.GetType(), RestraintCoreTypeName)) { return core; }

        // 実行時の GetComponent → GetComponentInParent と同じ探し方。実行時はアクティブになってから探すので、編集時の active は見ない
        for (Transform t = follower.transform; t != null; t = t.parent)
        {
            foreach (MonoBehaviour b in t.GetComponents<MonoBehaviour>())
            {
                if (b != null && IsTypeNamed(b.GetType(), RestraintCoreTypeName)) { return b; }
            }
        }
        return null;
    }

    private static bool IsFollowerType(System.Type type)
    {
        foreach (string name in FollowerTypeNames)
        {
            if (IsTypeNamed(type, name)) { return true; }
        }
        return false;
    }

    private static bool IsTypeNamed(System.Type type, string name)
    {
        for (System.Type t = type; t != null; t = t.BaseType)
        {
            if (t.Name == name) { return true; }
        }
        return false;
    }

    private static bool IsGroupDecal(Renderer r)
    {
        Material m = r.sharedMaterial;
        return m != null && m.HasProperty(GroupProperty);
    }

    private static bool IsUnitBox(Bounds b)
    {
        const float tolerance = 0.001f;
        Vector3 c = b.center;
        Vector3 s = b.size - Vector3.one;
        return Mathf.Abs(c.x) < tolerance && Mathf.Abs(c.y) < tolerance && Mathf.Abs(c.z) < tolerance
            && Mathf.Abs(s.x) < tolerance && Mathf.Abs(s.y) < tolerance && Mathf.Abs(s.z) < tolerance;
    }

    private static bool HasTargetPlayerId(UdonSharpBehaviour b)
    {
        FieldInfo field = b.GetType().GetField("targetPlayerId", BindingFlags.Public | BindingFlags.Instance);
        return field != null && field.FieldType == typeof(int);
    }

    private static void Warn(string message)
    {
        EditorGUILayout.HelpBox(message, MessageType.Warning);
    }
}
#endif
