using System;
using System.Collections.Generic;
using System.Reflection;
using UnityEditor;
using UnityEngine;
using UnityEngine.Rendering;

// =============================================================================
// SpiderSilk（継承元）および継承先 7 シェーダー（SpiderWeb / Cocoon / CocoonMesh /
// CocoonDecal / CocoonBodyWrap / SpiderWebDrape / SpiderSilkNet）で共用のカスタムインスペクタ。
// カテゴリごとの折りたたみボックスで整理し、色分けして表示する。
//   ・紫系「質感」: 蜘蛛糸の質感 21 項目（Editor/SpiderSilkLook.cs）。SpiderSilk で決め、
//     継承先 7 シェーダーはそれを継承する（継承先では「蜘蛛糸の質感（継承）」欄に読み取り専用で表示）
//   ・青系「共通」: 複数シェーダーが同名で持つ値（単位はシェーダーごとに異なる場合あり）
//   ・オレンジ系「固有」: 各シェーダー固有の値
// 先頭の「プリセット」欄（緑系）は SpiderShaderPresetPanel が描画する。
//
// ※ Editor 専用スクリプト。ワールドのビルドには含まれない。
// =============================================================================
public class SpiderCocoonShaderGUI : ShaderGUI
{
    // プリセット適用時の区分。見た目(Look)は常に適用し、
    // 形(Shape)・変形ギミック(Gimmick)はプリセット欄のチェックで外せる
    internal enum PresetPart { Look, Shape, Gimmick }

    private class Category
    {
        public string   Title;
        public bool     Common;   // 複数のシェーダーが同じ名前で持つ値か（青系）
        public bool     SilkLook; // 蜘蛛糸の質感（紫系。継承先 7 シェーダーでは継承して読み取り専用）
        public string   Require;  // このプロパティを持つシェーダーにだけ表示（null=常時）
        public string[] Props;
        public PresetPart Part;   // プリセット適用時の区分（既定は見た目）
        public string[] Hidden;   // インスペクタに出さないがプリセットには含める値
    }

    // 質感の 4 カテゴリは正本（SpiderSilkLook.Props）のグループから作る
    private static string[] LookProps(string group)
    {
        var list = new List<string>();
        foreach (var p in SpiderSilkLook.Props) if (p.Group == group) list.Add(p.Name);
        return list.ToArray();
    }

    private static readonly Category[] Categories =
    {
        // ---- 質感（SpiderSilk → 継承先 7 シェーダーへ継承） ----
        new Category{ Title = SpiderSilkLook.GroupGoo,   SilkLook = true, Props = LookProps(SpiderSilkLook.GroupGoo) },
        new Category{ Title = SpiderSilkLook.GroupGloss, SilkLook = true, Props = LookProps(SpiderSilkLook.GroupGloss) },
        new Category{ Title = SpiderSilkLook.GroupToon,  SilkLook = true, Props = LookProps(SpiderSilkLook.GroupToon) },
        new Category{ Title = SpiderSilkLook.GroupRim,   SilkLook = true, Props = LookProps(SpiderSilkLook.GroupRim) },

        // ---- 共通（複数のシェーダーが同じ名前で持つ） ----
        new Category{ Title = "糸のデザイン", Common = true,
            Props = new[]{ "_ThreadColor", "_ThreadThickness", "_ThreadJitter", "_ThreadFuzz", "_ThreadFuzzScale" } },
        new Category{ Title = "巻きのレイアウト", Common = true,
            Props = new[]{ "_WindingCount", "_ThreadDensity", "_FiberAngle" } },
        // 粘液モード OFF の蜘蛛糸だけが使う陰影（継承しない）
        new Category{ Title = "乾いた糸の陰影（粘液モード OFF）", Common = false, Require = "_FiberNormalStrength",
            Props = new[]{ "_ShadowColor", "_FiberNormalStrength", "_RimShadowColor", "_RimShadowStrength" } },
        new Category{ Title = "レイヤー", Common = true,
            Props = new[]{ "_LayerCount", "_LayerAngleStep", "_LayerPosStepX", "_LayerPosStepY", "_LayerThicknessFalloff" } },
        // 揺れアニメは対応シェーダー（SpiderWeb / Cocoon 本体）だけに表示
        new Category{ Title = "揺れアニメ", Common = true, Require = "_SwayAnimEnable",
            Props = new[]{ "_SwayAnimEnable", "_SwayAnimAmount", "_SwayAnimSpeed", "_SwayAnimWaves", "_SwayAnimAnchor" } },
        // 繭デカールの表面を「蜘蛛の巣ドレープ」風にする設定（_SurfaceStyle=1 で有効。デカールだけが持つ）。
        // 束・膜の設定（_GooStrands / _GooWeb …）は蜘蛛糸・ネットと同じ名前なので、下の「粘液の形」
        // 「粘液の膜」「蜘蛛糸の粘液の束」にも名前が載っている。ここを先に置き、
        // 同じプロパティは最初に載ったカテゴリにだけ表示する（下の描画ループで重複を飛ばす）。
        new Category{ Title = "蜘蛛の巣ドレープ風の表面", Common = false, Require = "_SurfaceStyle",
            Part = PresetPart.Shape,
            Props = new[]{ "_SurfaceStyle", "_SheetBandWidth", "_SheetRotation", "_SheetAlongScale", "_SheetSeed",
                           "_SheetLayers", "_SheetLayerTwist", "_SheetLayerShift", "_SheetLayerOpacity",
                           "_GooStrands", "_GooWidth", "_GooSpread", "_GooWobble", "_GooWobbleFreq",
                           "_SheetBeads", "_SheetBeadFreq", "_GooMerge",
                           "_GooWeb", "_GooWebCell", "_GooWebRows", "_GooWebHole" } },
        // 粘液の形（色・陰影・光沢・粘液感は上の「質感」）。シェーダーごとに持つ項目が違うが、
        // 実在するプロパティだけが描画される。同じ名前でも単位がシェーダーごとに違うので継承しない
        new Category{ Title = "粘液の形", Common = true, Require = "_GooAmount",
            Props = new[]{ "_GooEnable", "_GooThick", "_GooFlat", "_GooBeads", "_GooBeadFreq", "_GooMerge" } },
        new Category{ Title = "粘液の膜", Common = true, Require = "_GooAmount",
            Props = new[]{ "_GooWebFill", "_GooWebScale", "_GooWeb", "_GooWebCell", "_GooWebRows", "_GooWebHole" } },
        new Category{ Title = "粘液の細部", Common = true, Require = "_GooAmount",
            Props = new[]{ "_GooFiberMix", "_GooFiberLines", "_GooOverlapShadow" } },

        // ---- 袋繭・束ね（CocoonBodyWrap）固有 ----
        new Category{ Title = "袋繭・束ねモード", Common = false, Require = "_WrapMode",
            Part = PresetPart.Shape,
            Props = new[]{ "_WrapMode" } },

        // ---- メッシュ版（Cocoon）固有 ----
        new Category{ Title = "ビルボード", Common = false, Require = "_Billboard",
            Props = new[]{ "_Billboard", "_BillboardSeamOffset" } },
        new Category{ Title = "裏面と視界ジャック", Common = false, Require = "_VisionJackRadius",
            Props = new[]{ "_HideBackFibers", "_VisionJackEnable", "_VisionJackRadius", "_VisionJackHeight", "_VisionJackInMirror", "_JackRadius", "_JackStretch" } },
        // 繭のジャック（_StencilRef）・蜘蛛糸の芯（_SilkStencilBit）・デカールが glue を描かない
        // 画素の条件（_GlueStencilRef / _GlueStencilReadMask）のステンシル。シェーダーごとに持つ項目が違うが、
        // 実在するプロパティだけが描画される（どれも持たないシェーダーには出ない）
        new Category{ Title = "レンダーステート", Common = false,
            Props = new[]{ "_ZWrite", "_StencilRef", "_GlueStencilRef", "_GlueStencilReadMask", "_SilkStencilBit" } },

        // ---- デカール版（CocoonDecal）固有 ----
        new Category{ Title = "投影フィット", Common = false, Require = "_ProjectRange",
            Props = new[]{ "_ProjectRange" } },
        new Category{ Title = "繭まとめ描きのボリューム", Common = false, Require = "_GroupBulge",
            Props = new[]{ "_GroupBulge", "_GroupBridgeSpan", "_GroupShellBlend", "_GroupRadiusScale", "_GroupAxisBlend", "_GroupMarchSteps",
                           "_GroupDepthCut", "_GroupBridgeHeightScale" } },
        new Category{ Title = "糸の厚み", Common = false, Require = "_GlueThickness",
            Props = new[]{ "_GlueThickness" } },
        // 体に沿う繭（ミイラ）→ 太さのそろった繭。筒の位置と太さ（_EvenGirthA / B）は駆動スクリプトが MPB で渡す
        new Category{ Title = "太さをそろえる", Common = false, Require = "_EvenGirth",
            Props = new[]{ "_EvenGirth", "_EvenGirthEndsAt" } },
        new Category{ Title = "巻きの端のほつれ", Common = false, Require = "_GooEdgeFray",
            Props = new[]{ "_GooEdgeFray" } },
        new Category{ Title = "メッシュの軸", Common = false, Require = "_AxisScale",
            Part = PresetPart.Shape,
            Props = new[]{ "_AxisScale" } },
        // 糸が巻かれて繭になっていくアニメ（通常は Udon が MPB で進み具合を渡す）
        new Category{ Title = "巻きアニメ", Common = false, Require = "_WindEnable",
            Props = new[]{ "_WindEnable", "_WindProgress" } },
        new Category{ Title = "他の部位を巻かない", Common = false, Require = "_WrapFacing",
            Props = new[]{ "_WrapFacing", "_WrapFrontOnly" } },
        // Require はデカール専用プロパティにする（_JackRadius は本体シェーダーにも
        // 追加されたため、それを条件にすると本体側で重複表示されてしまう）
        new Category{ Title = "視界ジャック", Common = false, Require = "_ProjectRange",
            Props = new[]{ "_VisionJackEnable", "_VisionJackInMirror", "_JackRadius" } },

        // ---- トレイル版（SpiderSilk）固有 ----
        // _GravityTrailColor（トレイルの頂点色の青を全長として使う）は
        // パーティクルのトレイル用マテリアルだけが ON にする隠し設定
        new Category{ Title = "重力によるたゆみ", Common = false, Require = "_GravitySag",
            Props = new[]{ "_GravitySag", "_GravityOscillation", "_GravitySpeed", "_GravityWaves" },
            Hidden = new[]{ "_GravityTrailColor" } },
        new Category{ Title = "トレイルの揺れ", Common = false, Require = "_SwayAmount",
            Props = new[]{ "_SwayAmount", "_SwaySpeed", "_SwayWaves", "_SwayAnchor", "_TrailEdgeSoft" } },
        // 粘液モード（_GooEnable=ON で有効）の束の形。蜘蛛糸だけが持つ
        new Category{ Title = "蜘蛛糸の粘液の束", Common = false, Require = "_GooStrands",
            Props = new[]{ "_GooStrands", "_GooWidth", "_GooSpread", "_GooWobble", "_GooWobbleFreq",
                           "_GooFlow", "_GooTailThin" } },

        // ---- 蜘蛛の巣ドレープ（蜘蛛糸の粘液シート、SpiderWebDrape）固有 ----
        // 帯の中の形は「蜘蛛糸の粘液の束」「粘液の形」「粘液の膜」に蜘蛛糸と同じ名前で出る。
        // 焼き込みの入力だけをここへ。形状・質感・変形の既存項目は元のカテゴリに1回ずつ表示。
        new Category{ Title = "粘液シートの形", Common = false, Require = "_SheetBandWidth",
            Part = PresetPart.Shape,
            Props = new[]{ "_WebRadius", "_SheetBandWidth", "_SheetRotation", "_SheetAlongScale", "_Seed", "_HideBackFibers" } },
        new Category{ Title = "粘液シートの焼き込み設定", Common = false, Require = "_BakedVariants",
            Part = PresetPart.Shape,
            Props = new[]{ "_BakedVariants", "_BakeResolution", "_BakeCompression", "_BakePadding" } },
        new Category{ Title = "粘液シートの重なり", Common = false, Require = "_WebLayers",
            Part = PresetPart.Shape,
            Props = new[]{ "_WebLayers", "_WebLayerDepth", "_WebLayerContactDepth", "_WebLayerAdhere",
                           "_WebLayerAdhereScale", "_WebLayerTwist", "_WebLayerShift", "_WebLayerOpacity",
                           "_WebLayerWidthOuter", "_WebLayerWidthJitter" } },

        // ---- 糸の網（SpiderSilkNet）固有 ----
        // 絵柄の配列は焼いた PNG（2D Array）。種類と枚数はインスペクタが配列から自動で入れる（SpiderSilkNetMaterial.SyncNet）。
        // Require は糸の網だけが持つ _NetSlice
        new Category{ Title = "糸の網の絵柄", Common = false, Require = "_NetSlice",
            Part = PresetPart.Shape,
            Props = new[]{ "_BakedShape", "_BakedDetail", "_BakedCoverage", "_NetSlice", "_NetSeed", "_NetTiling" } },
        new Category{ Title = "糸の網の形", Common = false, Require = "_NetSlice",
            Part = PresetPart.Shape,
            Props = new[]{ "_NetWidth", "_NetFill", "_NetMerge", "_NetEdgeFade", "_NetProfileShade", "_FormShade" } },
        new Category{ Title = "糸の網の裏側", Common = false, Require = "_NetSlice",
            Part = PresetPart.Shape,
            Props = new[]{ "_BackMode", "_NetCageExtent", "_BackTint", "_BackWidth" } },
        new Category{ Title = "糸の網の距離による簡略化", Common = false, Require = "_NetSlice",
            Props = new[]{ "_NetSimpleDistance", "_BackHideDistance" } },

        // ---- 蜘蛛の巣版（SpiderWeb）固有 ----
        // 巣の形・配置はメッシュ（平面 / 木の扇形）ごとに決まるので、プリセットでは
        // 「形」区分にして、適用時に今の値を残せるようにする
        // Require は蜘蛛の巣だけが持つ _RadialCount（粘液シートも _WebRadius を持つため）
        new Category{ Title = "蜘蛛の巣カスタマイズ(個別)", Common = false, Require = "_RadialCount",
            Part = PresetPart.Shape,
            Props = new[]{ "_HubOffsetX", "_HubOffsetY", "_WebRadius", "_Thickness",
                           "_RadialCount", "_RingCount", "_Sag", "_SpokeExtend",
                           "_Irregular", "_Seed", "_HideBackFibers" } },
        new Category{ Title = "扇形の巣", Common = false, Require = "_FanEnable",
            Part = PresetPart.Shape,
            Props = new[]{ "_FanEnable", "_FanAngle", "_FanRotation", "_FanMeshRim" } },
        new Category{ Title = "粘着糸の質感", Common = false, Require = "_JunctionSize",
            Props = new[]{ "_SpokeWidth", "_RingWidth", "_Organic", "_JunctionSize", "_SpokeGoo", "_RingGoo" } },
        // 足捕縛の変形。捕縛点・追従先の配列（_PullAnchors/_PullTargets）は MPB 専用でインスペクターに出ない
        // 変形 2 種は Udon 側の仕掛け（SurfaceContactDeformer / CaptureNetDrape）と
        // 組で使う設定なので、プリセットでは「変形ギミック」区分
        new Category{ Title = "接触追従の変形", Common = false, Require = "_PullEnable",
            Part = PresetPart.Gimmick,
            Props = new[]{ "_PullEnable", "_PullRadius", "_PullFalloff", "_PullStrength",
                           "_PullMaxStretch", "_PullTearFade", "_PullCount" } },
        // 投げつけた網が体に覆いかぶさる変形（体のカプセル・網の向きは MPB 専用）
        new Category{ Title = "体に覆いかぶさる変形", Common = false, Require = "_DrapeEnable",
            Part = PresetPart.Gimmick,
            Props = new[]{ "_DrapeEnable", "_DrapeGap", "_DrapeSmooth", "_DrapeWrap", "_DrapeCling", "_DrapeTail",
                           "_DrapeSag", "_DrapeTurns", "_DrapeLayer", "_DrapeBunch", "_DrapeStretchFade",
                           "_DrapeFollowBlend", "_DrapeFollowPush", "_DrapeFollowHang", "_DrapeFollowHangDist",
                           "_DrapeCount" } },
        // 巨大な空中の巣をカメラ距離で表示（下端は Udon が Renderer ごとに MPB で設定）
        new Category{ Title = "近接表示（巨大な空中の巣）", Common = false, Require = "_RevealEnable",
            Part = PresetPart.Gimmick,
            Props = new[]{ "_RevealEnable", "_RevealNear", "_RevealFar", "_RevealNoise", "_RevealNoiseScale", "_ClipLine" } },
    };

    public override void OnGUI(MaterialEditor materialEditor, MaterialProperty[] properties)
    {
        // 数値とシェーダーキーワードがずれているマテリアル（スクリプトで数値だけ変えた等）は、表示したときに揃える
        foreach (var t in materialEditor.targets)
            if (t is Material tm && SyncKeywords(tm)) EditorUtility.SetDirty(tm);

#if SPIDER_SHADER_AVATARS
        // アバター用プロジェクトでは、Udon が必須の使い方をしているとき一番上にエラーを出す
        if (materialEditor.target is Material udonCheck)
        {
            string udonReason = SpiderShaderUdonRequirement.GetReason(udonCheck);
            if (udonReason != null)
                EditorGUILayout.HelpBox(udonReason + "Udon はアバターでは動かないため、このマテリアルはアバターでは使えません。", MessageType.Error);
        }
#endif
        // lilToon と同じく、プリセット（よく使う設定のひな形）を一番上に置く
        SpiderShaderPresetPanel.Draw(materialEditor);

        var map = new Dictionary<string, MaterialProperty>();
        foreach (var p in properties) map[p.name] = p;

        var drawn = new HashSet<string>();

        // 質感の継承: 継承先では継承元選択欄（質感は読み取り専用で内部表示）、
        // 継承元（SpiderSilk）では継承しているマテリアルの一覧を表示
        var role = SpiderSilkLook.GetRole(((Material)materialEditor.target).shader);
        if (role == SpiderSilkLook.Role.Inheritor)
        {
            SpiderSilkLookPanel.DrawInheritor(materialEditor, map);
            foreach (var p in SpiderSilkLook.Props) drawn.Add(p.Name);
        }
        else if (role == SpiderSilkLook.Role.Source)
            SpiderSilkLookPanel.DrawSourceSummary(materialEditor);

        foreach (var cat in Categories)
        {
            if (cat.Require != null && !map.ContainsKey(cat.Require)) continue;
            if (cat.SilkLook && role == SpiderSilkLook.Role.Inheritor) continue;

            // このマテリアルに実在するプロパティだけ集める（先のカテゴリで表示済みのものは飛ばす）。
            // [HideInInspector] の値は出さない（巣の _SwayAnimWaves など、そのシェーダーでは効かない値）
            var list = new List<MaterialProperty>();
            foreach (var name in cat.Props)
                if (!drawn.Contains(name) && map.TryGetValue(name, out var mp) &&
                    (mp.flags & MaterialProperty.PropFlags.HideInInspector) == 0)
                    list.Add(mp);
            if (list.Count == 0) continue;

            foreach (var mp in list) drawn.Add(mp.name);

            string label = cat.SilkLook
                ? cat.Title + (role == SpiderSilkLook.Role.Source ? "（蜘蛛の巣・繭・繭デカール・蜘蛛の巣ドレープ・糸の網へ継承）" : "")
                : cat.Title + (cat.Common ? "（共通）" : "（固有）");
            bool open = cat.SilkLook ? DrawSectionFoldout(label, SpiderSilkLookPanel.LookColor) : DrawSectionFoldout(label, cat.Common);
            if (open)
            {
                EditorGUI.indentLevel++;
                foreach (var mp in list)
                    DrawPropertyNoDecorators(materialEditor, mp);
                EditorGUI.indentLevel--;
                EditorGUILayout.Space(2);
            }
        }

        SpiderGooSheetBakePanel.Draw(materialEditor);
        SpiderSilkNetMaterial.DrawPanel(materialEditor);
        SpiderWebLilToonBakePanel.Draw(materialEditor);

        // カテゴリ表に無い新規プロパティの取りこぼし防止
        var leftovers = new List<MaterialProperty>();
        foreach (var p in properties)
            if (!drawn.Contains(p.name) &&
                (p.flags & MaterialProperty.PropFlags.HideInInspector) == 0)
                leftovers.Add(p);

        if (leftovers.Count > 0 && DrawSectionFoldout("その他（未分類）", false))
        {
            EditorGUI.indentLevel++;
            foreach (var mp in leftovers)
                DrawPropertyNoDecorators(materialEditor, mp);
            EditorGUI.indentLevel--;
        }

        EditorGUILayout.Space(6);
        if (DrawSectionFoldout("詳細設定", false))
        {
            EditorGUI.indentLevel++;
            materialEditor.RenderQueueField();
            materialEditor.EnableInstancingField();
            materialEditor.DoubleSidedGIField();
            EditorGUI.indentLevel--;
        }
    }

    // インスペクタで値が変わったとき（Unity が全ターゲットについて呼ぶ）。
    // 蜘蛛糸の質感が変われば継承先へ、継承先の継承元が変われば値の書き写しを依頼する
    public override void ValidateMaterial(Material material)
    {
        base.ValidateMaterial(material);
        SyncKeywords(material);
        SpiderSilkLook.NotifyChanged(material);
    }

    // 別のシェーダーからこのシェーダーへ切り替えたときも、数値に合わせてキーワードを付け直す
    public override void AssignNewShaderToMaterial(Material material, Shader oldShader, Shader newShader)
    {
        base.AssignNewShaderToMaterial(material, oldShader, newShader);
        SyncKeywords(material);
    }

    // -------------------------------------------------------------------------
    // 数値プロパティとシェーダーキーワードの同期
    //   _SurfaceStyle（0=繭の帯 / 1=蜘蛛の巣ドレープ）は実行時分岐を避けるため SC_SURFACE_NET で、
    //   _WrapMode は TS_FAR / TS_BUNDLE で切り替える。
    //   OnGUI・ValidateMaterial・AssignNewShaderToMaterial・SpiderShaderPreset.Apply から呼ばれる。
    //   スクリプトから数値を変更した際も、本メソッドを呼ぶかキーワードを揃えること。
    //   戻り値: キーワードを変更したら true（呼び出し側で SetDirty する）
    // -------------------------------------------------------------------------
    public const string SurfaceNetKeyword     = "SC_SURFACE_NET";
    public const string BodyWrapFarKeyword    = "TS_FAR";
    public const string BodyWrapBundleKeyword = "TS_BUNDLE";

    private static bool SyncKeywordFlag(Material material, string keyword, bool enable)
    {
        if (material.IsKeywordEnabled(keyword) == enable) return false;
        if (enable) material.EnableKeyword(keyword);
        else        material.DisableKeyword(keyword);
        return true;
    }

    public static bool SyncKeywords(Material material)
    {
        // 糸の網: 配列から枚数と種類を入れ、_DrapeEnable とキーワード _NET_DRAPE をそろえる
        if (SpiderSilkNetMaterial.IsNet(material)) return SpiderSilkNetMaterial.SyncNet(material);
        if (material == null) return false;
        bool changed = false;
        if (material.HasProperty("_SurfaceStyle"))
        {
            bool net = material.GetFloat("_SurfaceStyle") > 0.5f;
            changed |= SyncKeywordFlag(material, SurfaceNetKeyword, net);
        }
        if (material.HasProperty("_WrapMode"))
        {
            int mode = Mathf.RoundToInt(material.GetFloat("_WrapMode"));
            changed |= SyncKeywordFlag(material, BodyWrapFarKeyword, mode == 1);
            changed |= SyncKeywordFlag(material, BodyWrapBundleKeyword, mode == 2);
        }
        return changed;
    }

    // -------------------------------------------------------------------------
    // シェーダー側の [Header(...)] は標準インスペクタ向けフォールバック。
    // 本 GUI では折りたたみ見出しと二重になるため、内部 API（MaterialPropertyHandler）を
    // リフレクションで参照し、[Toggle] / [Enum] の propertyDrawer のみを呼んで [Header] 等を省く。
    // 反射不可の環境では ShaderProperty() にフォールバックする。
    // -------------------------------------------------------------------------
    private static readonly Dictionary<string, string> PropTooltips = new Dictionary<string, string>
    {
        { "_EvenGirthEndsAt", "アニメで動かす _EvenGirth の終値と同じ値にする。0 で無効" },
        { "_WrapFrontOnly", "巻く箱の軸よりカメラ側にある面だけ巻く（腕を組んだときに奥の胸へ貼らない）。目安は -0.2〜-0.3、-1 で無効" },
    };

    private static bool         _handlerReflectionFailed;
    private static MethodInfo   _getHandler;
    private static PropertyInfo _propertyDrawer;

    internal static void DrawPropertyNoDecorators(MaterialEditor editor, MaterialProperty prop)
    {
        PropTooltips.TryGetValue(prop.name, out var tooltip);
        if (!_handlerReflectionFailed && _getHandler == null)
        {
            try
            {
                var t = typeof(MaterialEditor).Assembly.GetType("UnityEditor.MaterialPropertyHandler");
                _getHandler     = t?.GetMethod("GetHandler",
                    BindingFlags.NonPublic | BindingFlags.Static);
                _propertyDrawer = t?.GetProperty("propertyDrawer",
                    BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance);
                if (_getHandler == null || _propertyDrawer == null)
                    _handlerReflectionFailed = true;
            }
            catch { _handlerReflectionFailed = true; }
        }

        if (!_handlerReflectionFailed)
        {
            try
            {
                var shader  = ((Material)editor.target).shader;
                var handler = _getHandler.Invoke(null, new object[] { shader, prop.name });
                var drawer  = (handler != null)
                    ? _propertyDrawer.GetValue(handler, null) as MaterialPropertyDrawer
                    : null;

                if (drawer != null)
                {
                    // [Toggle] / [Enum] 等の本体ドロワーだけを直接呼ぶ（装飾は呼ばない）
                    float h = drawer.GetPropertyHeight(prop, prop.displayName, editor);
                    Rect  r = EditorGUILayout.GetControlRect(true, h);
                    drawer.OnGUI(r, prop, new GUIContent(prop.displayName, tooltip ?? string.Empty), editor);
                }
                else
                {
                    // ドロワー無し: 型どおりの既定描画（装飾は適用されない）
                    editor.DefaultShaderProperty(prop, prop.displayName);
                    if (!string.IsNullOrEmpty(tooltip))
                    {
                        try
                        {
                            Rect lr = GUILayoutUtility.GetLastRect();
                            lr.width = Mathf.Min(lr.width, EditorGUIUtility.labelWidth);
                            GUI.Label(lr, new GUIContent(string.Empty, tooltip), GUIStyle.none);
                        }
                        catch (ExitGUIException) { throw; }
                        catch { }
                    }
                }
                return;
            }
            // オブジェクトピッカーを開いたときなどに Unity が投げる「描画の打ち切り」は通す
            catch (ExitGUIException) { throw; }
            catch { _handlerReflectionFailed = true; }
        }

        // フォールバック（[Header] も一緒に描かれる）
        editor.ShaderProperty(prop, new GUIContent(prop.displayName, tooltip ?? string.Empty));
    }

    // -------------------------------------------------------------------------
    // プリセット（SpiderShaderPreset）用グループ分け
    //   上のカテゴリ表を共有し、未分類の表示プロパティは「その他（未分類）」へまとめる。
    //   非表示項目はカテゴリの Hidden に明示したもののみ保存する。
    // -------------------------------------------------------------------------
    internal const string OtherPresetGroup = "その他（未分類）";

    // [HideInInspector] ではないが Udon が実行時に上書きする値（保存しても意味がない）
    private static readonly HashSet<string> RuntimeOnlyProps = new HashSet<string>
    {
        "_PullCount", "_DrapeCount",
        "_ClipLine",
        "_BakedShape", "_BakedDetail", "_BakedUVSpan", "_BakedSliceCount", "_BakedWetParams",
        "_BakedCoverage", "_BakedTexelSize", "_BakedDistanceRange", "_BakedRadiusRange",
        // 糸の網: 配列から自動で入る値と、部品ごとに MaterialPropertyBlock で入れる種
        "_NetKind", "_NetSliceCount", "_NetDataVersion", "_NetBakeRange", "_NetSeed",
    };

    internal class PresetGroup
    {
        public string       Title;
        public PresetPart   Part;
        public List<string> Props = new List<string>();
    }

    // prop がプリセットのどのグループに入るか。false = プリセットの対象外
    internal static bool TryGetPresetGroup(Shader shader, string prop, out string group, out PresetPart part)
    {
        group = null;
        part  = PresetPart.Look;
        if (shader == null || RuntimeOnlyProps.Contains(prop)) return false;
        // 継承先シェーダーの質感は継承元の SpiderSilk マテリアルが決める（プリセット対象外）
        if (SpiderSilkLook.IsInheritedProperty(shader, prop)) return false;
        int index = shader.FindPropertyIndex(prop);
        if (index < 0) return false;

        // インスペクタと同じく、Require を満たす最初のカテゴリに属する
        bool hidden = (shader.GetPropertyFlags(index) & ShaderPropertyFlags.HideInInspector) != 0;
        foreach (var cat in Categories)
        {
            if (cat.Require != null && shader.FindPropertyIndex(cat.Require) < 0) continue;
            if ((!hidden && Array.IndexOf(cat.Props, prop) >= 0) ||
                (cat.Hidden != null && Array.IndexOf(cat.Hidden, prop) >= 0))
            {
                group = cat.Title;
                part  = cat.Part;
                return true;
            }
        }

        if (hidden) return false;
        group = OtherPresetGroup;
        return true;
    }

    // シェーダーが持つグループを、インスペクタの並び順で返す（保存ウィンドウ用）
    internal static List<PresetGroup> GetPresetGroups(Shader shader)
    {
        var groups = new List<PresetGroup>();
        if (shader == null) return groups;
        var byTitle = new Dictionary<string, PresetGroup>();

        foreach (var cat in Categories)
        {
            if (byTitle.ContainsKey(cat.Title)) continue;
            byTitle[cat.Title] = new PresetGroup { Title = cat.Title, Part = cat.Part };
        }
        byTitle[OtherPresetGroup] = new PresetGroup { Title = OtherPresetGroup };

        int n = shader.GetPropertyCount();
        for (int i = 0; i < n; i++)
        {
            string prop = shader.GetPropertyName(i);
            if (TryGetPresetGroup(shader, prop, out var title, out _))
                byTitle[title].Props.Add(prop);
        }

        foreach (var cat in Categories)
            if (byTitle.TryGetValue(cat.Title, out var g) && g.Props.Count > 0 && !groups.Contains(g))
                groups.Add(g);
        if (byTitle[OtherPresetGroup].Props.Count > 0) groups.Add(byTitle[OtherPresetGroup]);
        return groups;
    }

    // lilToon などと同系の「モジュールタイトル」風フォールドアウト。
    // 開閉状態は EditorPrefs に保存（セッションをまたいで維持）。
    private static GUIStyle _sectionStyle;

    private static readonly Color CommonColor = new Color(0.70f, 0.88f, 1.00f);  // 共通＝青系
    private static readonly Color OwnColor    = new Color(1.00f, 0.87f, 0.70f);  // 固有＝オレンジ系

    private static bool DrawSectionFoldout(string title, bool common)
    {
        return DrawSectionFoldout(title, common ? CommonColor : OwnColor);
    }

    // prefKey: 開閉状態を覚えるキー（見出しに数などが入って変わるときは固定のキーを渡す）
    internal static bool DrawSectionFoldout(string title, Color color, string prefKey = null)
    {
        if (_sectionStyle == null)
        {
            _sectionStyle = new GUIStyle("ShurikenModuleTitle")
            {
                font          = EditorStyles.boldLabel.font,
                fontSize      = 12,
                border        = new RectOffset(15, 7, 4, 4),
                fixedHeight   = 22,
                contentOffset = new Vector2(20f, -2f),
            };
        }

        string key   = "SpiderCocoonGUI_" + (prefKey ?? title);
        bool   state = EditorPrefs.GetBool(key, true);

        var rect = GUILayoutUtility.GetRect(16f, 22f, _sectionStyle);
        var prev = GUI.backgroundColor;
        GUI.backgroundColor = color;
        GUI.Box(rect, title, _sectionStyle);
        GUI.backgroundColor = prev;

        var e = Event.current;
        var toggleRect = new Rect(rect.x + 4f, rect.y + 2f, 13f, 13f);
        if (e.type == EventType.Repaint)
            EditorStyles.foldout.Draw(toggleRect, false, false, state, false);
        if (e.type == EventType.MouseDown && rect.Contains(e.mousePosition))
        {
            state = !state;
            EditorPrefs.SetBool(key, state);
            e.Use();
        }
        return state;
    }
}
