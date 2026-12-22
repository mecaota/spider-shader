// このファイルは C# の null 許容の注釈（nullable）を使わない書き方をしている。利用側のプロジェクトが
// 追加のコンパイラ引数（csc.rsp の -nullable:enable など）で注釈を有効にしても警告が出ないよう、明示的に無効にする。
#nullable disable
using UnityEditor;

/// <summary>
/// Editor のスクリプトが共通で使う小さな処理（アセットの保存先フォルダの用意など）。
/// </summary>
internal static class SpiderShaderEditorUtility
{
    /// <summary>"Assets/a/b" のようなフォルダを、途中のフォルダも含めて無ければ作る。</summary>
    internal static void EnsureFolder(string folder)
    {
        string[] parts = folder.Split('/');
        string current = parts[0];
        for (int i = 1; i < parts.Length; i++)
        {
            string next = current + "/" + parts[i];
            if (!AssetDatabase.IsValidFolder(next)) AssetDatabase.CreateFolder(current, parts[i]);
            current = next;
        }
    }
}

// =============================================================================
// Udon が必須の使い方をしているマテリアルを見分ける。
//   ・CocoonBodyWrap: ボーン座標を毎フレーム渡す Udon（SpiderCocoonBodyWrapDriver / SpiderCocoonBoneBundleDriver）が無いと形にならない
//   ・CocoonProjector: 捕まった人の位置を渡す Udon（SpiderCocoonProjectorMaskDriver）が無いと描けない
//   ・体に覆いかぶさる変形（_DrapeEnable が ON）: 変形を駆動する Udon が無いと網が体にかぶさらない
// アバター用プロジェクト（com.vrchat.avatars があるとき）では、これらをアバターに付けるとエラーを出し、
// アップロードも止める（SpiderShaderAvatarGuard）。
// =============================================================================
internal static class SpiderShaderUdonRequirement
{
    /// <summary>Udon が必須ならその理由を返す。不要なら null。</summary>
    internal static string GetReason(UnityEngine.Material material)
    {
        if (material == null || material.shader == null) return null;
        switch (material.shader.name)
        {
            case "mecaota/CocoonBodyWrap":
                return "体に沿う繭（mecaota/CocoonBodyWrap）は、ボーン座標を毎フレーム渡す Udon（SpiderCocoonBodyWrapDriver / SpiderCocoonBoneBundleDriver）が必須です。";
            case "mecaota/CocoonProjector":
                return "繭プロジェクター（mecaota/CocoonProjector）は、捕まった人の位置を渡す Udon（SpiderCocoonProjectorMaskDriver）が必須です。";
        }
        if (material.HasProperty("_DrapeEnable") && material.GetFloat("_DrapeEnable") > 0.5f)
            return "体に覆いかぶさる変形（Drape Enable）が ON です。変形を駆動する Udon が必須なので、アバターで使うときは OFF にしてください。";
        return null;
    }
}

#if SPIDER_SHADER_AVATARS
/// <summary>
/// アバター用プロジェクトで、Udon が必須のマテリアルがアバターに付けられたらエラーを出す。
/// 付けた時点で Console にエラーとダイアログを出し、Build &amp; Upload では処理を止める。
/// </summary>
[InitializeOnLoad]
internal static class SpiderShaderAvatarGuard
{
    private const string Title = "Spider Shaders";
    private const string AvatarNote = "Udon はアバターでは動かないため、このマテリアルはアバターでは使えません。";

    // 一度知らせた（Renderer/Projector, マテリアル）の組。同じ組で何度もダイアログを出さない
    private static readonly System.Collections.Generic.HashSet<(int, int)> Reported = new System.Collections.Generic.HashSet<(int, int)>();

    static SpiderShaderAvatarGuard()
    {
        ObjectChangeEvents.changesPublished += OnChangesPublished;
    }

    private static void OnChangesPublished(ref ObjectChangeEventStream stream)
    {
        if (EditorApplication.isPlayingOrWillChangePlaymode) return;
        var avatars = new System.Collections.Generic.HashSet<VRC.SDKBase.VRC_AvatarDescriptor>();
        for (int i = 0; i < stream.length; i++)
        {
            int id;
            switch (stream.GetEventType(i))
            {
                case ObjectChangeKind.ChangeGameObjectOrComponentProperties:
                    stream.GetChangeGameObjectOrComponentPropertiesEvent(i, out var props); id = props.instanceId; break;
                case ObjectChangeKind.ChangeGameObjectStructure:
                    stream.GetChangeGameObjectStructureEvent(i, out var structure); id = structure.instanceId; break;
                case ObjectChangeKind.ChangeGameObjectStructureHierarchy:
                    stream.GetChangeGameObjectStructureHierarchyEvent(i, out var hierarchy); id = hierarchy.instanceId; break;
                case ObjectChangeKind.CreateGameObjectHierarchy:
                    stream.GetCreateGameObjectHierarchyEvent(i, out var created); id = created.instanceId; break;
                case ObjectChangeKind.ChangeGameObjectParent:
                    stream.GetChangeGameObjectParentEvent(i, out var parent); id = parent.instanceId; break;
                default: continue;
            }
            var obj = EditorUtility.InstanceIDToObject(id);
            var go = obj as UnityEngine.GameObject ?? (obj as UnityEngine.Component)?.gameObject;
            if (go == null) continue;
            var avatar = go.GetComponentInParent<VRC.SDKBase.VRC_AvatarDescriptor>(true);
            if (avatar != null) avatars.Add(avatar);
        }
        if (avatars.Count == 0) return;

        var messages = new System.Collections.Generic.List<string>();
        foreach (var avatar in avatars)
        {
            foreach (var (owner, material, reason) in Find(avatar.gameObject))
            {
                if (!Reported.Add((owner.GetInstanceID(), material.GetInstanceID()))) continue;
                string msg = Format(avatar.gameObject, owner, material, reason);
                UnityEngine.Debug.LogError(msg, owner);
                messages.Add(msg);
            }
        }
        if (messages.Count == 0 || UnityEngine.Application.isBatchMode) return;
        // イベントの配信中にモーダルを開かないよう、次のエディタ更新で出す
        EditorApplication.delayCall += () => EditorUtility.DisplayDialog(Title, string.Join("\n\n", messages), "OK");
    }

    /// <summary>アバターの中で、Udon が必須のマテリアルを使っている Renderer / Projector を探す。</summary>
    internal static System.Collections.Generic.List<(UnityEngine.Component owner, UnityEngine.Material material, string reason)> Find(UnityEngine.GameObject root)
    {
        var found = new System.Collections.Generic.List<(UnityEngine.Component, UnityEngine.Material, string)>();
        foreach (var r in root.GetComponentsInChildren<UnityEngine.Renderer>(true))
            foreach (var m in r.sharedMaterials)
            {
                string reason = SpiderShaderUdonRequirement.GetReason(m);
                if (reason != null) found.Add((r, m, reason));
            }
        foreach (var p in root.GetComponentsInChildren<UnityEngine.Projector>(true))
        {
            string reason = SpiderShaderUdonRequirement.GetReason(p.material);
            if (reason != null) found.Add((p, p.material, reason));
        }
        return found;
    }

    internal static string Format(UnityEngine.GameObject avatar, UnityEngine.Component owner, UnityEngine.Material material, string reason)
    {
        return "[Spider Shaders] アバター「" + avatar.name + "」の「" + owner.gameObject.name + "」に付いたマテリアル「"
            + material.name + "」は使えません。" + reason + AvatarNote;
    }
}

/// <summary>アバターの Build &amp; Upload の前に確かめ、Udon が必須のマテリアルがあれば止める。</summary>
internal sealed class SpiderShaderAvatarBuildGuard : VRC.SDKBase.Editor.BuildPipeline.IVRCSDKPreprocessAvatarCallback
{
    // ほかのツールがマテリアルを差し替える前の、利用者が付けたままの状態で確かめる
    public int callbackOrder => -10000;

    public bool OnPreprocessAvatar(UnityEngine.GameObject avatarGameObject)
    {
        var found = SpiderShaderAvatarGuard.Find(avatarGameObject);
        foreach (var (owner, material, reason) in found)
            UnityEngine.Debug.LogError(SpiderShaderAvatarGuard.Format(avatarGameObject, owner, material, reason), owner);
        return found.Count == 0;
    }
}
#endif
