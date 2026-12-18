// =============================================================================
// SpiderWeb.shader — 蜘蛛の巣シェーダー (VRChat / Unity 6000.0 / Built-in RP)
//
//  用途: 平面・曲面の UV 空間に、縦糸（放射スポーク）と横糸（渦巻きリング）を
//        距離場で手続き生成する（実体は CGINC/SpiderWeb_Core.cginc）。
//  座標・形状規約: ハブのみ _HubOffsetX/Y で偏心し、外周円と縦糸終端は固定。
//        揺らぎは実スポーク角基準で区間判定し、縦糸上で 0 の sagCurve で連結を保つ。
//        扇形（_FanEnable）で _FanMeshRim ON 時は UV2.x の外周距離を使用。
//  主要機能: 質感 21 項目は SpiderSilk から継承（SpiderSilk_Look.cginc / Editor/SpiderSilkLook.cs）。
//        縦横粘液（_SpokeGoo / _RingGoo）、緯糸揺れ（SpiderSilk_Motion.cginc）、
//        接触追従変形（SpiderCocoon_Pull.cginc、MPB 配列 16 スロット）、
//        被覆変形（SpiderWeb_Drape.cginc、最大 20 カプセル、接触追従より優先）、近接表示（SW_REVEAL）。
//  パス構成（Queue: Transparent）:
//    Pass 0 DEPTHSOLID : 芯（SW_DEPTH_SOLID_ALPHA 以上）の深度書込（ColorMask 0, ZWrite On, Cull Off）
//    Pass 1 FORWARD    : 全画素の半透明描画（ZWrite Off, Cull Off）
//  前提: 深度テクスチャ不要。細かな変形には細分化メッシュ（WebPlane 等）が必要。
// =============================================================================
Shader "mecaota/SpiderWeb"
{
    Properties
    {
        // ※ 質感（Look）21 個（_Goo の色・陰影・光沢・粘液感 / トゥーン / リム）は 8 シェーダー
        //   （蜘蛛糸・蜘蛛の巣・繭・繭メッシュ・繭デカール・体に沿う繭・蜘蛛の巣ドレープ・糸の網）で
        //   名前・型・範囲・既定値を完全一致させる（一覧: Editor/SpiderSilkLook.cs、宣言: CGINC/SpiderSilk_Look.cginc）。
        //   蜘蛛糸以外の 7 シェーダーではこの値を「継承元の蜘蛛糸マテリアル」から受け継ぐ。
        // カテゴリ分けは CustomEditor（SpiderCocoonShaderGUI）が担当。
        // [Header] は標準インスペクタ向けのフォールバック表示。
        // ※ ShaderLab の属性引数は ASCII のみ（日本語を書くとパースエラー）。
        [Header(Web Shape)]
        _HubOffsetX ("中心結節点オフセット X (Hub Offset X)", Range(-1, 1)) = 0
        _HubOffsetY ("中心結節点オフセット Y (Hub Offset Y)", Range(-1, 1)) = 0
        _WebRadius ("巣の半径 (Web Radius)", Range(0.05, 1.5)) = 0.45
        _Thickness ("糸の太さ (Thread Width)", Range(0.0005, 0.02)) = 0.0025
        [IntRange] _RadialCount ("縦糸の本数 放射 (Radial Count)", Range(3, 36)) = 14
        [IntRange] _RingCount   ("横糸の本数 渦巻 (Ring Count)", Range(1, 30)) = 9
        _Sag ("垂れ下がり具合 (Sag)", Range(0, 1)) = 0.4
        [ToggleUI] _SpokeExtend ("縦糸をメッシュ端まで延長 (Extend Spokes)", Float) = 0

        [Header(Fan Web)]
        [ToggleUI] _FanEnable ("扇形の巣 (Fan Web)", Float) = 0
        _FanAngle ("扇の開き角度 (Fan Angle)", Range(15, 330)) = 90
        _FanRotation ("扇の向き (Fan Rotation)", Range(-180, 180)) = 45
        // 扇形の外周をメッシュの UV2.x（ハブ→外周の UV 距離）から取る。
        // 木の幹に張り付く巣のメッシュ（TreeWebFanBuilder が生成）用。OFF は UV 正方形の端
        [ToggleUI] _FanMeshRim ("外周をメッシュUV2から取得 (Rim From Mesh)", Float) = 0

        [Header(Sticky Silk)]
        _SpokeWidth ("支持糸の太さ倍率 (Spoke Width)", Range(0.25, 3)) = 1
        _RingWidth ("横糸の太さ倍率 (Ring Width)", Range(0.25, 3)) = 1
        _Organic ("自然な太細の偏り (Organic Width)", Range(0, 1)) = 0
        _JunctionSize ("交点の粘着だまり (Sticky Junction)", Range(0, 4)) = 0

        // ---- 粘液の質感（蜘蛛糸・繭と同じ塗り） ----
        // 粘液感を下げると太り・玉・膜・ツヤ・透けが一緒に弱まる（0 で乾いた細い糸）
        [Header(Goo Shape)]
        _GooAmount    ("粘液感 0で乾いた糸 (Goo Amount)", Range(0, 1))     = 1
        _GooThick     ("粘液の太さ倍率 (Goo Thickness)", Range(0.5, 4))    = 1.6
        _GooBeads     ("粘着玉の大きさ (Glue Beads)", Range(0, 1))         = 0.5
        _GooBeadFreq  ("粘着玉の細かさ UV毎 (Bead Freq)", Float)           = 30
        _GooWebFill   ("すき間を埋める膜 (Membrane Fill)", Range(0, 1))     = 0.35
        // 縦糸の粘液量。交点は維持したまま太り・玉・膜・ツヤのみ弱まる（0 で横糸のみ粘着）。
        _RingGoo ("横糸の粘液感 (Ring Goo)", Range(0, 1)) = 1
        _SpokeGoo     ("縦糸の粘液感 0で乾いた直線 (Spoke Goo)", Range(0, 1)) = 1
        _GooWebScale  ("膜のまだらの細かさ UV毎 (Membrane Noise)", Float)   = 7

        [Header(Goo Shading)]
        _GooColor           ("明部の色 (Goo Color)", Color)                  = (0.88, 0.87, 0.94, 1)
        _GooShadowColor     ("影部の色 (Goo Shadow)", Color)                 = (0.6, 0.58, 0.72, 1)
        _GooShade           ("影の広さ (Shadow Area)", Range(-0.5, 0.5))      = 0.12
        _GooOutlineColor    ("輪郭線の色 a=濃さ (Outline Color)", Color)      = (0.33, 0.32, 0.45, 0.85)
        _GooOutline         ("輪郭線の太さ (Outline Width)", Range(0, 0.5))    = 0.14
        _GooOpacity         ("不透明度 (Opacity)", Range(0, 1))              = 0.92
        _GooClarity         ("中心の透け (Clarity)", Range(0, 1))            = 0.25

        [Header(Goo Gloss)]
        _GooGlossColor      ("ハイライト色 a=濃さ (Gloss Color)", Color)      = (1, 1, 1, 1)
        _GooGloss           ("ハイライトの強さ (Gloss)", Range(0, 1))         = 1
        _GooGlossWidth      ("ハイライトの太さ (Gloss Width)", Range(0.01, 0.6)) = 0.14
        _GooGlossOffset     ("ハイライトを光源側へ (Gloss Offset)", Range(-1, 1)) = 0.3
        _GooGlossBreak      ("ハイライトの途切れ (Gloss Break)", Range(0, 1))  = 0.3

        [Header(Render State)]
        [ToggleUI] _HideBackFibers ("裏面の糸を隠す (Hide Back Fibers)", Float) = 0

        [Header(Irregularity)]
        _Irregular ("揺らぎの強さ (Irregularity)", Range(0, 1)) = 0.35
        _Seed      ("揺らぎシード (Seed)", Float) = 0

        [Header(Sway Animation)]
        [ToggleUI] _SwayAnimEnable ("緯糸の揺れ有効 (Ring Sway Enable)", Float) = 0
        _SwayAnimAmount ("揺れ幅 (Sway Amount)", Range(0, 0.05)) = 0.012
        _SwayAnimSpeed  ("揺れの速さ (Sway Speed)", Range(0, 10)) = 1.5
        // 巣では効かない（横糸は弧全体を動かすため）。インスペクタには出さない
        [HideInInspector] _SwayAnimWaves  ("波の細かさ (Sway Waves)", Range(0, 10)) = 2.0
        _SwayAnimAnchor ("端の固定幅 0で固定なし (Edge Anchor)", Range(0, 0.5)) = 0.15

        [Header(Thread Design)]
        _ThreadJitter    ("太さの乱雑性 (Thickness Jitter)", Range(0, 1)) = 0.3
        _ThreadFuzz      ("幅の揺らぎ (Fuzz Amount)", Range(0, 1)) = 0.2
        _ThreadFuzzScale ("揺らぎの細かさ (Fuzz Scale)", Float) = 8.0

        [Header(Toon Shading)]
        _ToonSteps      ("トゥーン段階数 (Toon Steps)", Range(1, 8)) = 1
        _ToonSmooth     ("段差の柔らかさ (Toon Smooth)", Range(0.001, 0.5)) = 0.03
        _AmbientBoost   ("環境光の底上げ (Ambient Boost)", Range(0, 1)) = 0.35
        _LightInfluence ("シーン光の反映度 (Light Influence)", Range(0, 1)) = 0.35

        [Header(Rim Light)]
        _RimColor    ("リムライト色 (Rim Color)", Color) = (0.8, 0.9, 1.0, 1)
        _RimPower    ("リム幅 / 鋭さ (Rim Power)", Range(0.5, 16)) = 4.0
        _RimStrength ("リム強さ (Rim Strength)", Range(0, 4)) = 0.3
        _RimFloor    ("リムの下限/全体発光 (Rim Floor)", Range(0, 1)) = 0.05


        // 接触追従の変形。捕縛点・追従先は Udon（SurfaceContactDeformer）が
        // MaterialPropertyBlock の配列で毎フレーム渡す
        [Header(Contact Deform)]
        [ToggleUI] _PullEnable ("接触追従の変形 有効 (Pull Enable)", Float) = 0
        _PullRadius     ("引っ張り半径 m (Pull Radius)", Range(0.05, 2)) = 0.5
        _PullFalloff    ("減衰の鋭さ (Pull Falloff)", Range(0.25, 4)) = 1.5
        _PullStrength   ("引っ張り強さ (Pull Strength)", Range(0, 1)) = 1
        _PullMaxStretch ("千切れ開始距離 m 0で無効 (Max Stretch)", Range(0, 5)) = 0
        _PullTearFade   ("千切れフェード幅 m (Tear Fade)", Range(0.01, 2)) = 0.3
        // _PullAnchors[16] / _PullTargets[16] は Udon が MPB.SetVectorArray で渡す（_PullCount = 有効数）。
        _PullCount      ("有効スロット数 Udonが設定 (Pull Count)", Float) = 0

        // 投げつけた網が体に覆いかぶさる変形（CGINC/SpiderWeb_Drape.cginc）。
        // 体の形（ボーンから作るカプセル）・網の中心/向きは Udon（CaptureNetDrape）が
        // MaterialPropertyBlock で毎フレーム渡す。WebPlane メッシュ専用（UV で網の位置を決める）
        [Header(Body Drape)]
        [ToggleUI] _DrapeEnable ("体に覆いかぶさる変形 有効 (Drape Enable)", Float) = 0
        _DrapeGap    ("体からの浮き m (Surface Gap)", Range(0, 0.1)) = 0.025
        _DrapeSmooth ("部位間のなじみ幅 m (Blend Width)", Range(0.005, 0.3)) = 0.06
        _DrapeWrap   ("背中側へ巻き込む量 (Wrap Behind)", Range(0, 1)) = 1
        _DrapeCling  ("同じ高さの部位に巻きつく強さ (Cling)", Range(1, 6)) = 3
        _DrapeTail   ("巻き込んだ余りの伸び (Tail Stretch)", Range(0, 1)) = 0.3
        _DrapeSag    ("余りの重力たるみ (Sag)", Range(0, 2)) = 0.2
        _DrapeTurns  ("体に巻きつく最大の周回数 0で従来 (Wrap Turns)", Range(0, 3)) = 0
        _DrapeLayer  ("1周ごとの重なりの厚み m (Layer Thickness)", Range(0, 0.05)) = 0.012
        _DrapeBunch  ("巻ききれない余りのふくらみ m/m (Bunch)", Range(0, 0.2)) = 0.03
        _DrapeStretchFade ("伸びすぎた所を薄くする倍率 (Stretch Fade)", Range(1, 10)) = 3
        // _DrapeFollow / _DrapeCurA/B / _DrapeSkinX/Y/Z は CaptureNetDrape が MaterialPropertyBlock で渡す。
        _DrapeFollowBlend ("姿勢追従: 部位の境目のなじみ幅 m (Follow Blend)", Range(0.005, 0.2)) = 0.05
        _DrapeFollowPush  ("姿勢追従: 体へのめり込みを押し戻す (Follow Push)", Range(0, 1)) = 1
        _DrapeFollowHang     ("姿勢追従: 体から離れた余りを重力で垂らす (Follow Hang)", Range(0, 1)) = 1
        _DrapeFollowHangDist ("姿勢追従: 重力で垂れきる体からの距離 m (Hang Distance)", Range(0.02, 1)) = 0.25
        _DrapeCount  ("有効カプセル数 Udonが設定 (Capsule Count)", Float) = 0

        [Toggle(SW_REVEAL)] _RevealEnable ("近接表示 有効 (Reveal Enable)", Float) = 0
        _RevealNear ("完全に見える距離 m (Reveal Near)", Range(0, 50)) = 3.5
        _RevealFar ("見えなくなる距離 m (Reveal Far)", Range(0.1, 100)) = 8
        _RevealNoise ("境界のばらつき m (Reveal Noise)", Range(0, 5)) = 1.5
        _RevealNoiseScale ("ばらつきの細かさ 1/m (Reveal Noise Scale)", Range(0.05, 4)) = 0.6
        _ClipLine ("下端 ワールドY 左,右 Udonが設定 (Clip Line)", Vector) = (-100000, -100000, 0, 0)

        // エディタ専用: 質感の継承元 GUID 記録（xyz = 先頭 18 桁を 24bit ずつ、w = 0:なし / 2:リンク）。HLSL 未使用。
        [HideInInspector] _SilkLookLink ("Silk Look Link (editor only)", Vector) = (0, 0, 0, 0)
    }

    SubShader
    {
        Tags
        {
            // 蜘蛛糸（Transparent-10）は先に描画されるため、奥の糸は透け、手前の糸の芯は深度テストで保護される。
            "Queue"           = "Transparent"
            "RenderType"      = "Transparent"
            "IgnoreProjector" = "True"
            "VRCFallback"     = "Hidden"
        }

        // ---- 2 パス構成（芯のみ深度書込し、半透明部が奥の巣を消すのを防ぐ） ----
        //   Pass 0 DEPTHSOLID : 不透明度 SW_DEPTH_SOLID_ALPHA 以上の芯のみ深度書込
        //   Pass 1 FORWARD    : ZWrite Off で全画素描画（ZTest LEqual で芯の奥を遮蔽）
        CGINCLUDE
            // 巣の計算本体は lilToon 焼き込み（Editor/Shaders/SpiderWebBaker.shader）と共通化のため分離。
            #include "CGINC/SpiderWeb_Core.cginc"
        ENDCG

        Pass
        {
            Name "DEPTHSOLID"
            Tags { "LightMode" = "ForwardBase" }
            ColorMask 0
            ZWrite On
            Cull Off

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment fragDepth
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SW_REVEAL
            ENDCG
        }

        Pass
        {
            Name "FORWARD"
            // ForwardBase タグ: メインライト・環境光を確実にバインドする
            Tags { "LightMode" = "ForwardBase" }

            Blend SrcAlpha OneMinusSrcAlpha
            // 深度は Pass 0 が芯だけ書いたので、ここでは書かない（半透明が奥を隠さない）
            ZWrite Off
            Cull Off   // 両面描画（薄い巣は裏からも見える）

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment frag
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SW_REVEAL
            ENDCG
        }
    }

    Fallback Off
    CustomEditor "SpiderCocoonShaderGUI"
}
