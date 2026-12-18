using UdonSharp;
using UnityEngine;
using VRC.SDKBase;

/// <summary>
/// 選んだ複数のボーン区間を 1 つの筒で束ねて巻く（mecaota/CocoonBodyWrap の Bone Bundle モード）
/// ための UdonSharp スクリプト（見た目のみ。プレイヤーの移動は拘束しない）。
///
/// しくみ:
/// ・2〜4 本のボーン区間（from0〜3 → to0〜3）と位置割合（intervals）から端点を求め、
///   その中心・向きへ targetRenderer の Transform を合わせて、筒ローカルの端点・半径
///   （_TS_A0〜3 / _TS_B0〜3）と巻きの進み具合（_WindProgress）を MaterialPropertyBlock で渡す。
/// ・両前腕〜手（count = 2、to0 = LeftHand、to1 = RightHand）の場合は手のひら〜指先も含めて束ねる。
///
/// 使い方:
/// ・コード不要で使うとき: Bind Owner On Enable を ON にする。
/// ・別の UdonSharp スクリプトから使うとき:
///   - SetBundle(player, progress) / SetBundleById(playerId, progress) で対象と進み具合（0〜1）を渡す
///   - ClearBundle()（または progress <= 0 / player == null の SetBundle）で解除する
///
/// 注意:
/// ・Udon は HumanBodyBones[] 配列をシリアライズできないため、from0〜3 / to0〜3 を個別のフィールドで持つ。
/// ・VRCShader.PropertyToID は _Udon 接頭辞のプロパティしか扱えないため、文字列キーで MaterialPropertyBlock を更新する。
/// </summary>
[DefaultExecutionOrder(100)]
[UdonBehaviourSyncMode(BehaviourSyncMode.None)]
public class SpiderCocoonBoneBundleDriver : UdonSharpBehaviour
{
    [Header("対象")]
    [Tooltip("mecaota/CocoonBodyWrap（Bone Bundle モード）のマテリアルを付けた Renderer。空なら同じ GameObject から取得")]
    public Renderer targetRenderer;

    [Tooltip("ON: GameObject が有効な間、持ち主（Networking.GetOwner）に自動で束ね巻きを適用する")]
    public bool bindOwnerOnEnable = false;

    [Tooltip("Bind Owner On Enable や BindLocalPlayer で使う既定の巻きの進み具合（0〜1）")]
    [Range(0f, 1f)]
    public float defaultProgress = 1f;

    [Header("束ねるボーン区間")]
    [Tooltip("束ねるボーン区間の本数（2〜4）")]
    [Range(2, 4)]
    public int count = 2;

    public HumanBodyBones from0 = HumanBodyBones.LeftLowerArm;
    public HumanBodyBones to0 = HumanBodyBones.LeftHand;
    public HumanBodyBones from1 = HumanBodyBones.RightLowerArm;
    public HumanBodyBones to1 = HumanBodyBones.RightHand;
    public HumanBodyBones from2;
    public HumanBodyBones to2;
    public HumanBodyBones from3;
    public HumanBodyBones to3;

    [Tooltip("各区間の開始・終了割合（0 = from、1 = to）。count 本以上の長さが必要")]
    public Vector2[] intervals = new Vector2[] { new Vector2(0.7f, 1f), new Vector2(0.7f, 1f) };

    [Tooltip("基準となる束ね太さの半径（目の高さ 1.6 m 基準）")]
    public float radius = 0.05f;

    private bool _inited;
    private VRCPlayerApi _target;
    private float _progress;
    private bool _oriented;
    private Vector3[] _palm;
    private Vector3[] _tip;
    private Vector3[] _a;
    private Vector3[] _b;
    private MaterialPropertyBlock _mpb;

    private void EnsureInit()
    {
        if (_inited) { return; }
        _inited = true;
        if (targetRenderer == null) { targetRenderer = GetComponent<Renderer>(); }
        _palm = new Vector3[2];
        _tip = new Vector3[2];
        _a = new Vector3[4];
        _b = new Vector3[4];
        _mpb = new MaterialPropertyBlock();
    }

    void Start()
    {
        EnsureInit();
        if (bindOwnerOnEnable && !Utilities.IsValid(_target))
        {
            VRCPlayerApi owner = Networking.GetOwner(gameObject);
            if (Utilities.IsValid(owner))
            {
                SetBundle(owner, defaultProgress);
                return;
            }
        }
        if (!Utilities.IsValid(_target) && targetRenderer != null)
        {
            targetRenderer.enabled = false;
        }
    }

    void OnEnable()
    {
        EnsureInit();
        if (!bindOwnerOnEnable) { return; }
        VRCPlayerApi owner = Networking.GetOwner(gameObject);
        if (Utilities.IsValid(owner))
        {
            SetBundle(owner, defaultProgress);
        }
    }

    void OnDisable()
    {
        if (bindOwnerOnEnable)
        {
            ClearBundle();
        }
        else
        {
            _oriented = false;
            if (targetRenderer != null) { targetRenderer.enabled = false; }
        }
    }

    // ================= 公開 API =================

    /// <summary>
    /// 対象プレイヤーと巻きの進み具合（0〜1）を設定する。
    /// player が無効または progress が 0 以下のときは非表示にする。
    /// </summary>
    public void SetBundle(VRCPlayerApi player, float progress)
    {
        EnsureInit();
        if (progress <= 0f || !Utilities.IsValid(player))
        {
            _oriented = false;
            if (targetRenderer != null) { targetRenderer.enabled = false; }
        }
        _target = player;
        _progress = Mathf.Clamp01(progress);
    }

    /// <summary>
    /// playerId で対象プレイヤーと巻きの進み具合（0〜1）を設定する。
    /// </summary>
    public void SetBundleById(int playerId, float progress)
    {
        SetBundle(VRCPlayerApi.GetPlayerById(playerId), progress);
    }

    /// <summary>
    /// 対象を解除して Renderer を非表示にする。
    /// </summary>
    public void ClearBundle()
    {
        EnsureInit();
        _target = null;
        _progress = 0f;
        _oriented = false;
        if (targetRenderer != null) { targetRenderer.enabled = false; }
    }

    /// <summary>
    /// ローカルプレイヤーを対象にする（動作確認や UI ボタンからの SendCustomEvent 用）。
    /// </summary>
    public void BindLocalPlayer()
    {
        VRCPlayerApi local = Networking.LocalPlayer;
        if (!Utilities.IsValid(local)) { return; }
        SetBundle(local, defaultProgress);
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
        if (!gameObject.activeInHierarchy) { return; }
        EnsureInit();
        if (targetRenderer == null) { return; }

        bool show = _progress > 0f && Utilities.IsValid(_target) && ReadBones();
        if (targetRenderer.enabled != show) { targetRenderer.enabled = show; }
        if (!show)
        {
            _oriented = false;
            return;
        }
        _mpb.SetFloat("_WindProgress", _progress);
        targetRenderer.SetPropertyBlock(_mpb);
    }

    public override void OnPlayerLeft(VRCPlayerApi player)
    {
        if (_target != null && player != null && player.playerId == _target.playerId)
        {
            ClearBundle();
        }
    }

    public override void OnAvatarChanged(VRCPlayerApi player)
    {
        if (!bindOwnerOnEnable || !gameObject.activeInHierarchy) { return; }
        if (Utilities.IsValid(player) && Networking.IsOwner(player, gameObject))
        {
            SetBundle(player, defaultProgress);
        }
    }

    public override void OnOwnershipTransferred(VRCPlayerApi player)
    {
        if (!bindOwnerOnEnable || !gameObject.activeInHierarchy) { return; }
        ClearBundle();
        if (Utilities.IsValid(player))
        {
            SetBundle(player, defaultProgress);
        }
    }

    // ================= 内部処理 =================

    private bool ReadBones()
    {
        if (intervals == null || count < 2 || count > 4 || count > intervals.Length || radius <= 0f)
        {
            return false;
        }

        Vector3 center = Vector3.zero;
        bool useHands = count == 2 && to0 == HumanBodyBones.LeftHand && to1 == HumanBodyBones.RightHand;
        for (int i = 0; i < count; i++)
        {
            HumanBodyBones boneFrom = i == 0 ? from0 : (i == 1 ? from1 : (i == 2 ? from2 : from3));
            HumanBodyBones boneTo = i == 0 ? to0 : (i == 1 ? to1 : (i == 2 ? to2 : to3));
            Vector3 start = _target.GetBonePosition(boneFrom);
            Vector3 end = _target.GetBonePosition(boneTo);
            if (start.sqrMagnitude < 1e-8f || end.sqrMagnitude < 1e-8f) { return false; }

            _a[i] = Vector3.Lerp(start, end, intervals[i].x);
            _b[i] = useHands ? end : Vector3.Lerp(start, end, intervals[i].y);
            if ((_b[i] - _a[i]).sqrMagnitude < 1e-6f) { return false; }
            center += _a[i] + _b[i];
        }

        float eye = _target.GetAvatarEyeHeightAsMeters();
        float s = eye > 0.1f ? eye / 1.6f : 1f;

        Vector3 up = Vector3.zero;
        for (int i = 0; i < count; i++)
        {
            Vector3 dir = (_b[i] - _a[i]).normalized;
            if (useHands)
            {
                Vector3 wrist = _b[i];
                Vector3 knuckle = _target.GetBonePosition(i == 0 ? HumanBodyBones.LeftMiddleProximal : HumanBodyBones.RightMiddleProximal);
                Vector3 end = _target.GetBonePosition(i == 0 ? HumanBodyBones.LeftMiddleDistal : HumanBodyBones.RightMiddleDistal);
                _palm[i] = knuckle.sqrMagnitude < 1e-8f ? wrist + dir * (0.089f * s) : knuckle;
                if (end.sqrMagnitude < 1e-8f) { end = wrist + (_palm[i] - wrist).normalized * (0.18f * s); }
                _tip[i] = end + (end - _palm[i]).normalized * (0.022f * s);
                dir = (_tip[i] - wrist).normalized;
            }
            up -= dir;
        }

        Transform frame = targetRenderer.transform;
        if (up.sqrMagnitude < 0.04f)
        {
            up = _oriented ? frame.up : (_a[0] - _b[0]).normalized;
        }
        up.Normalize();

        Vector3 forward = Vector3.Cross(_b[1] - _b[0], up);
        if (forward.sqrMagnitude < 0.0004f * s * s)
        {
            forward = Vector3.Cross(_oriented ? frame.right : Vector3.right, up);
        }
        if (forward.sqrMagnitude < 1e-6f)
        {
            forward = Vector3.Cross(Mathf.Abs(up.z) < 0.9f ? Vector3.forward : Vector3.right, up);
        }
        if (_oriented && Vector3.Dot(forward, frame.forward) < 0f)
        {
            forward = -forward;
        }

        frame.SetPositionAndRotation(center / (2 * count), Quaternion.LookRotation(forward, up));
        Vector3 worldScale = Vector3.one * s;
        if (frame.parent != null)
        {
            Vector3 ps = frame.parent.lossyScale;
            frame.localScale = new Vector3(
                Mathf.Abs(ps.x) > 1e-5f ? worldScale.x / ps.x : worldScale.x,
                Mathf.Abs(ps.y) > 1e-5f ? worldScale.y / ps.y : worldScale.y,
                Mathf.Abs(ps.z) > 1e-5f ? worldScale.z / ps.z : worldScale.z);
        }
        else
        {
            frame.localScale = worldScale;
        }
        _oriented = true;

        targetRenderer.GetPropertyBlock(_mpb);
        _mpb.SetVector("_TS_A0", Ball(_a[0], radius * 1.32f));
        _mpb.SetVector("_TS_B0", Ball(_b[0], radius * 1.27f));
        _mpb.SetVector("_TS_A1", Ball(_a[1], radius * 1.32f));
        _mpb.SetVector("_TS_B1", Ball(_b[1], radius * 1.27f));
        for (int i = 0; i < 2; i++)
        {
            int j = i + 2 < count ? i + 2 : i;
            _mpb.SetVector(i == 0 ? "_TS_A2" : "_TS_A3", Ball(useHands ? _palm[i] : _a[j], radius * 1.46f));
            _mpb.SetVector(i == 0 ? "_TS_B2" : "_TS_B3", Ball(useHands ? _tip[i] : _b[j], radius * 1.09f));
        }
        return true;
    }

    private Vector4 Ball(Vector3 point, float r)
    {
        Vector3 p = targetRenderer.transform.InverseTransformPoint(point);
        return new Vector4(p.x, p.y, p.z, r);
    }
}
