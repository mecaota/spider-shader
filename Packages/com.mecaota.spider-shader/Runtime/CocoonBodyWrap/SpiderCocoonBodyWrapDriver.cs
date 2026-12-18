using UdonSharp;
using UnityEngine;
using VRC.SDKBase;

/// <summary>
/// 体の形に沿う繭（mecaota/CocoonBodyWrap の Body Wrap / Body Wrap Far モード）を
/// プレイヤーの体に合わせて駆動する UdonSharp スクリプト（見た目のみ。プレイヤーの移動は拘束しない）。
///
/// しくみ:
/// ・プレイヤーの足元（GetPosition / GetRotation）基準のローカル座標で 17 か所のボーン位置と
///   太さ・高さ（_WrapHeight）・裾の広がり（_Hem）・巻きの進み具合（_WindProgress）を
///   MaterialPropertyBlock で毎フレーム渡す。
/// ・色・糸の太さ・質感などの Look / Shape プロパティは MaterialPropertyBlock で上書きしないため、
///   マテリアルのインスペクタで調整した見た目がそのまま反映される。
/// ・距離に応じた近景 / 遠景のメッシュ・マテリアル切り替え（ヒステリシス付き）に対応する。
///
/// 使い方:
/// ・スクリプトを呼ばずに使うとき: Wrap Owner On Enable を ON にする（GameObject が有効な間、
///   持ち主に自動で巻き付ける）。
/// ・別の UdonSharp スクリプトから使うとき:
///   - SetTarget(player, windProgress) / SetTargetById(playerId, windProgress) / SetWindProgress(windProgress) / SetHem(hem)
///     （Auto Update ON の間、毎フレーム PostLateUpdate でボーンを追従する）
///   - ApplyPose(player, windProgress, hem)
///     （毎フレーム呼び出し側で明示的に更新したいとき。Auto Update を OFF にするか、同じフレームの重複更新は抑止される）
///   - ClearTarget() で外す（Hide When Cleared が ON なら Renderer を非表示にする）。
///
/// 注意:
/// ・_WrapHeight が 0 のまま描画されると頂点が NaN になるため、対象を設定するまでは Renderer を無効にする。
/// ・Renderer の Batching Static と GPU Instancing は OFF にする。
/// ・VRCShader.PropertyToID は _Udon 接頭辞のプロパティしか扱えないため、文字列キーで MaterialPropertyBlock を更新する。
/// </summary>
[DefaultExecutionOrder(100)]
[UdonBehaviourSyncMode(BehaviourSyncMode.None)]
public class SpiderCocoonBodyWrapDriver : UdonSharpBehaviour
{
    [Header("対象")]
    [Tooltip("mecaota/CocoonBodyWrap（Body Wrap 系）のマテリアルを付けた MeshRenderer。空なら同じ GameObject から取得")]
    public MeshRenderer targetRenderer;

    [Tooltip("近景 / 遠景でメッシュを切り替えるときの MeshFilter。空なら同じ GameObject から取得")]
    public MeshFilter targetFilter;

    [Tooltip("ON: GameObject が有効な間、持ち主（Networking.GetOwner）に自動で巻き付ける（コード不要モード）")]
    public bool wrapOwnerOnEnable = false;

    [Tooltip("ON: PostLateUpdate で毎フレーム現在の対象プレイヤーのボーンへ追従する")]
    public bool autoUpdate = true;

    [Tooltip("ON: targetRenderer の Transform を毎フレーム対象プレイヤーの足元＋高さの中央・向き・スケールへ合わせる")]
    public bool updateTransform = true;

    [Tooltip("ON: 対象が解除・無効の間は targetRenderer を非表示にする")]
    public bool hideWhenCleared = true;

    [Header("初期値・手動更新")]
    [Tooltip("Wrap Owner On Enable や WrapLocalPlayer で使う既定の巻きの進み具合（0〜1）")]
    [Range(0f, 1f)]
    public float defaultWindProgress = 1f;

    [Tooltip("既定の裾補正 _Hem（x = 裾の半径、y = 骨盤からの高さ。0.215 以下で無効）")]
    public Vector4 defaultHem = Vector4.zero;

    [Header("遠近 LOD")]
    [Tooltip("近景用の高精細メッシュ（例: CocoonBodyWrapNear）")]
    public Mesh nearMesh;

    [Tooltip("遠景用の軽量メッシュ（例: CocoonBodyWrapFar）")]
    public Mesh farMesh;

    [Tooltip("近景用のマテリアル")]
    public Material nearMaterial;

    [Tooltip("遠景用のマテリアル（Body Wrap Far モード）")]
    public Material farMaterial;

    [Tooltip("遠景へ切り替える距離（m）")]
    public float farDistance = 15f;

    [Tooltip("近景へ戻す距離（m。Far Distance より小さくしてちらつきを防ぐ）")]
    public float nearDistance = 10f;

    private bool _inited;
    private MaterialPropertyBlock _mpb;
    private VRCPlayerApi _target;
    private float _windProgress;
    private Vector4 _hem;
    private bool _far;
    private bool _lodApplied;
    private float _nextLodCheck;
    private float _skipPostLateTime = -1f;
    private Mesh _defaultMesh;
    private Material _defaultMaterial;

    private void EnsureInit()
    {
        if (_inited) { return; }
        _inited = true;
        if (targetRenderer == null) { targetRenderer = GetComponent<MeshRenderer>(); }
        if (targetFilter == null) { targetFilter = GetComponent<MeshFilter>(); }
        if (targetFilter != null) { _defaultMesh = targetFilter.sharedMesh; }
        if (targetRenderer != null) { _defaultMaterial = targetRenderer.sharedMaterial; }
        _mpb = new MaterialPropertyBlock();
        _hem = defaultHem;
        _windProgress = Mathf.Clamp01(defaultWindProgress);
    }

    void Start()
    {
        EnsureInit();
        if (wrapOwnerOnEnable && !Utilities.IsValid(_target))
        {
            VRCPlayerApi owner = Networking.GetOwner(gameObject);
            if (Utilities.IsValid(owner))
            {
                SetTarget(owner, defaultWindProgress);
                return;
            }
        }
        if (!Utilities.IsValid(_target) && hideWhenCleared && targetRenderer != null)
        {
            targetRenderer.enabled = false;
        }
    }

    void OnEnable()
    {
        EnsureInit();
        if (!wrapOwnerOnEnable) { return; }
        VRCPlayerApi owner = Networking.GetOwner(gameObject);
        if (Utilities.IsValid(owner))
        {
            SetTarget(owner, defaultWindProgress);
        }
    }

    void OnDisable()
    {
        if (wrapOwnerOnEnable)
        {
            ClearTarget();
        }
        else
        {
            SetFar(false);
            _nextLodCheck = 0f;
            if (hideWhenCleared && targetRenderer != null)
            {
                targetRenderer.enabled = false;
            }
        }
    }

    // ================= 公開 API =================

    /// <summary>
    /// 対象プレイヤーと巻きの進み具合（0〜1）を設定して表示する。
    /// </summary>
    public void SetTarget(VRCPlayerApi player, float windProgress)
    {
        EnsureInit();
        if (!Utilities.IsValid(player))
        {
            ClearTarget();
            return;
        }
        bool changed = _target != player;
        _target = player;
        _windProgress = Mathf.Clamp01(windProgress);
        if (changed)
        {
            SetFar(false);
            _nextLodCheck = 0f;
        }
        ApplyInternal(_target, _windProgress, _hem);
    }

    /// <summary>
    /// playerId で対象プレイヤーと巻きの進み具合（0〜1）を設定する。
    /// </summary>
    public void SetTargetById(int playerId, float windProgress)
    {
        SetTarget(VRCPlayerApi.GetPlayerById(playerId), windProgress);
    }

    /// <summary>
    /// 現在の対象に対する巻きの進み具合（0〜1）を更新する。
    /// </summary>
    public void SetWindProgress(float windProgress)
    {
        EnsureInit();
        _windProgress = Mathf.Clamp01(windProgress);
        if (Utilities.IsValid(_target))
        {
            ApplyInternal(_target, _windProgress, _hem);
        }
    }

    /// <summary>
    /// 裾の広がり補正（_Hem）を設定する。
    /// </summary>
    public void SetHem(Vector4 hem)
    {
        EnsureInit();
        _hem = hem;
        if (Utilities.IsValid(_target))
        {
            ApplyInternal(_target, _windProgress, _hem);
        }
    }

    /// <summary>
    /// 指定したプレイヤー・巻きの進み具合・裾補正で即座にポーズと MaterialPropertyBlock を適用する。
    /// 外部スクリプトの PostLateUpdate から毎フレーム駆動する場合に使う。
    /// </summary>
    public void ApplyPose(VRCPlayerApi player, float windProgress, Vector4 hem)
    {
        EnsureInit();
        if (!Utilities.IsValid(player))
        {
            ClearTarget();
            return;
        }
        bool changed = _target != player;
        _target = player;
        _windProgress = Mathf.Clamp01(windProgress);
        _hem = hem;
        _skipPostLateTime = Time.unscaledTime;
        if (changed)
        {
            SetFar(false);
            _nextLodCheck = 0f;
        }
        ApplyInternal(_target, _windProgress, _hem);
    }

    /// <summary>
    /// 対象を解除し、Renderer を非表示（hideWhenCleared が ON の場合）に戻す。
    /// </summary>
    public void ClearTarget()
    {
        EnsureInit();
        _target = null;
        _windProgress = Mathf.Clamp01(defaultWindProgress);
        _hem = defaultHem;
        _nextLodCheck = 0f;
        SetFar(false);
        if (hideWhenCleared && targetRenderer != null)
        {
            targetRenderer.enabled = false;
        }
    }

    /// <summary>
    /// ローカルプレイヤーを対象にする（動作確認や UI ボタンからの SendCustomEvent 用）。
    /// </summary>
    public void WrapLocalPlayer()
    {
        VRCPlayerApi local = Networking.LocalPlayer;
        if (!Utilities.IsValid(local)) { return; }
        SetTarget(local, defaultWindProgress);
    }

    /// <summary>
    /// 現在の対象プレイヤーを返す（未設定時は null）。
    /// </summary>
    public VRCPlayerApi GetTarget()
    {
        return _target;
    }

    // ================= ライフサイクル =================

    public override void PostLateUpdate()
    {
        // 無効にした直後のフレームにも 1 回呼ばれる場合があるため、OnDisable の後始末を上書きしない
        if (!gameObject.activeInHierarchy) { return; }
        if (!autoUpdate) { return; }
        if (_skipPostLateTime == Time.unscaledTime) { return; }
        if (!Utilities.IsValid(_target))
        {
            if (hideWhenCleared && targetRenderer != null && targetRenderer.enabled)
            {
                ClearTarget();
            }
            return;
        }
        ApplyInternal(_target, _windProgress, _hem);
    }

    public override void OnPlayerLeft(VRCPlayerApi player)
    {
        if (_target != null && player != null && player.playerId == _target.playerId)
        {
            ClearTarget();
        }
    }

    public override void OnAvatarChanged(VRCPlayerApi player)
    {
        if (!wrapOwnerOnEnable || !gameObject.activeInHierarchy) { return; }
        if (Utilities.IsValid(player) && Networking.IsOwner(player, gameObject))
        {
            SetTarget(player, defaultWindProgress);
        }
    }

    public override void OnOwnershipTransferred(VRCPlayerApi player)
    {
        if (!wrapOwnerOnEnable || !gameObject.activeInHierarchy) { return; }
        ClearTarget();
        if (Utilities.IsValid(player))
        {
            SetTarget(player, defaultWindProgress);
        }
    }

    // ================= 内部処理 =================

    private void SetFar(bool value)
    {
        if (_lodApplied && _far == value) { return; }
        _lodApplied = true;
        _far = value;
        if (targetFilter != null)
        {
            Mesh mesh = _far ? farMesh : (nearMesh != null ? nearMesh : _defaultMesh);
            if (mesh != null) { targetFilter.sharedMesh = mesh; }
        }
        if (targetRenderer != null)
        {
            Material mat = _far ? farMaterial : (nearMaterial != null ? nearMaterial : _defaultMaterial);
            if (mat != null) { targetRenderer.sharedMaterial = mat; }
        }
    }

    private void ApplyInternal(VRCPlayerApi player, float windProgress, Vector4 hem)
    {
        if (targetRenderer == null) { return; }

        float eye = player.GetAvatarEyeHeightAsMeters();
        float s = eye > 0.1f ? eye / 1.6f : 1f;

        Vector3 origin = player.GetPosition();
        Quaternion rot = player.GetRotation();
        Quaternion invRot = Quaternion.Inverse(rot);

        Vector3 head = ReadBoneLocal(player, origin, invRot, HumanBodyBones.Head, Vector3.up * (1.62f * s));
        float h = Mathf.Clamp(head.y + 0.20f * s, 1.62f * s, 1.95f * s);
        Vector3 hips = ReadBoneLocal(player, origin, invRot, HumanBodyBones.Hips, Vector3.up * (0.9f * s));
        Vector3 chest = ReadBoneLocal(player, origin, invRot, HumanBodyBones.Chest, hips + Vector3.up * (0.34f * s));

        if (updateTransform)
        {
            Transform rendererTf = targetRenderer.transform;
            rendererTf.SetPositionAndRotation(origin + rot * (Vector3.up * (h * 0.5f)), rot);
            Vector3 worldScale = new Vector3(1.75f * s, h, 1.75f * s);
            if (rendererTf.parent != null)
            {
                Vector3 ps = rendererTf.parent.lossyScale;
                rendererTf.localScale = new Vector3(
                    Mathf.Abs(ps.x) > 1e-5f ? worldScale.x / ps.x : worldScale.x,
                    Mathf.Abs(ps.y) > 1e-5f ? worldScale.y / ps.y : worldScale.y,
                    Mathf.Abs(ps.z) > 1e-5f ? worldScale.z / ps.z : worldScale.z);
            }
            else
            {
                rendererTf.localScale = worldScale;
            }
        }

        if (player.isLocal)
        {
            SetFar(false);
            _nextLodCheck = 0f;
        }
        else if ((farMesh != null || farMaterial != null) && Time.unscaledTime >= _nextLodCheck)
        {
            _nextLodCheck = Time.unscaledTime + 0.5f;
            VRCPlayerApi local = Networking.LocalPlayer;
            if (Utilities.IsValid(local))
            {
                Vector3 viewer = local.GetTrackingData(VRCPlayerApi.TrackingDataType.Head).position;
                float distance = Vector3.Distance(viewer, targetRenderer.transform.position);
                SetFar(_far ? distance >= nearDistance : distance > farDistance);
            }
        }

        Vector3 lf = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftFoot, new Vector3(-0.08f, 0.10f, 0f) * s);
        Vector3 rf = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightFoot, new Vector3(0.08f, 0.10f, 0f) * s);
        Vector3 lk = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftLowerLeg, new Vector3(-0.09f, 0.48f, 0f) * s);
        Vector3 rk = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightLowerLeg, new Vector3(0.09f, 0.48f, 0f) * s);
        Vector3 lh = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftHand, hips + Vector3.left * (0.30f * s));
        Vector3 rh = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightHand, hips + Vector3.right * (0.30f * s));
        Vector3 le = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftLowerArm, chest + Vector3.left * (0.26f * s));
        Vector3 re = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightLowerArm, chest + Vector3.right * (0.26f * s));
        Vector3 lt = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftUpperLeg, hips + Vector3.left * (0.085f * s));
        Vector3 rt = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightUpperLeg, hips + Vector3.right * (0.085f * s));
        Vector3 lFinger = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftMiddleDistal, lh + (lh - le).normalized * (0.14f * s));
        Vector3 rFinger = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightMiddleDistal, rh + (rh - re).normalized * (0.14f * s));
        Vector3 ls = ReadBoneLocal(player, origin, invRot, HumanBodyBones.LeftUpperArm, chest + Vector3.left * (0.16f * s));
        Vector3 rs = ReadBoneLocal(player, origin, invRot, HumanBodyBones.RightUpperArm, chest + Vector3.right * (0.16f * s));

        targetRenderer.GetPropertyBlock(_mpb);
        SetJoint("_LF", lf, s, 0.046f);
        SetJoint("_RF", rf, s, 0.046f);
        SetJoint("_LK", lk, s, 0.054f);
        SetJoint("_RK", rk, s, 0.054f);
        SetJoint("_LT", lt, s, 0.079f);
        SetJoint("_RT", rt, s, 0.079f);
        SetJoint("_LH", lFinger, s, 0.065f);
        SetJoint("_RH", rFinger, s, 0.065f);
        SetJoint("_LW", lh, s, 0.054f);
        SetJoint("_RW", rh, s, 0.054f);
        SetJoint("_LE", le, s, 0.042f);
        SetJoint("_RE", re, s, 0.042f);
        SetJoint("_LS", ls, s, 0.056f);
        SetJoint("_RS", rs, s, 0.056f);
        SetJoint("_Pelvis", hips, s, 0.108f);
        SetJoint("_Ribs", chest, s, 0.12f);
        SetJoint("_Skull", head, s, 0.081f);
        _mpb.SetFloat("_WrapHeight", h / s);
        _mpb.SetVector("_Hem", hem);
        _mpb.SetFloat("_WindProgress", Mathf.Clamp01(windProgress));
        targetRenderer.SetPropertyBlock(_mpb);

        if (!targetRenderer.enabled) { targetRenderer.enabled = true; }
    }

    private Vector3 ReadBoneLocal(VRCPlayerApi player, Vector3 origin, Quaternion invRot, HumanBodyBones bone, Vector3 fallback)
    {
        Vector3 world = player.GetBonePosition(bone);
        return world.sqrMagnitude < 1e-8f ? fallback : invRot * (world - origin);
    }

    private void SetJoint(string propertyName, Vector3 localPos, float scale, float radius)
    {
        Vector3 p = localPos / scale;
        _mpb.SetVector(propertyName, new Vector4(p.x, p.y, p.z, radius));
    }
}
