// =============================================================================
// CocoonDecal.shader — 繭デカールシェーダー (VRChat / Unity 6000.0 / Built-in RP)
//
//  用途: 胴を囲むボックスに貼るスクリーンスペース深度デカール。_CameraDepthTexture から
//        体表のワールド座標を復元し、ボックス内接円筒内なら手続き糸を描画する（Transform のみで動作）。
//  座標・ステレオ規約: 画面 UV は片目ローカル 0..1（ComputeNonStereoScreenPos）で統一し、
//        深度読取時のみ SC_DEPTH_UV を適用。ミラーは斜交投影用の SC_EyeDepthOblique で視線深度を復元。
//  主要機能: 質感 21 項目は SpiderSilk から継承（SpiderSilk_Look.cginc / Editor/SpiderSilkLook.cs）。
//        糸の厚み膨張（_GlueThickness）、グループ統合・まとめ繭（SpiderCocoon_Group / GroupShell）、
//        巻きアニメ（_WindEnable / _WindProgress）、表面模様切替（SC_SURFACE_NET）、
//        均一太さの筒（_EvenGirth / _EvenGirthEndsAt）、本人頭近傍の視界ジャック（_JackHead）。
//  パス構成（Queue: Transparent, DisableBatching: True）:
//    Pass 0 VISIONJACKDEPTH  : 視界ジャック内壁の芯の深度書込
//    Pass 1 VISIONJACK       : 視界ジャック内壁の色・ステンシル（_StencilRef）描画
//    Pass 2 (無名)           : 通常カメラの体表 glue（厚み膨張・筒合成）。ミラー等は頂点縮退
//    Pass 3 (無名)           : ミラー専用の体表 glue（SC_EyeDepthOblique、ハードウェア Z 遮蔽）
//    Pass 4 GROUP_SHELL_DEPTH: グループまとめ繭（レイマーチ）の芯の深度書込
//    Pass 5 GROUP_SHELL      : グループまとめ繭の色描画
//    Pass 6 EVEN_GIRTH       : 繭プロジェクター併用時の目印外画素への筒描画
//  前提: PC 専用（screen-space depth 必須、Quest 非対応）。影付きリアルタイム Directional Light 必須。
//        DisableBatching 必須。ステンシル既定 Ref/ReadMask = 0/208（Projector 併用時は 32/240）。
// =============================================================================
Shader "mecaota/CocoonDecal"
{
    Properties
    {
        // ※ 質感（Look）21 個（_Goo の色・陰影・光沢・粘液感 / トゥーン / リム）は 8 シェーダー
        //   （蜘蛛糸・蜘蛛の巣・繭・繭メッシュ・繭デカール・体に沿う繭・蜘蛛の巣ドレープ・糸の網）で
        //   名前・型・範囲・既定値を完全一致させる（一覧: Editor/SpiderSilkLook.cs、宣言: CGINC/SpiderSilk_Look.cginc）。
        //   蜘蛛糸以外の 7 シェーダーではこの値を「継承元の蜘蛛糸マテリアル」から受け継ぐ。
        // カテゴリ分けは CustomEditor（SpiderCocoonShaderGUI）が担当。
        // [Header] は標準インスペクタ向けのフォールバック表示（カスタム GUI では二重表示しない）。
        // ※ ShaderLab の属性引数は ASCII のみ（日本語を書くとパースエラー）。
        [Header(Thread Design)]
        _ThreadThickness    ("糸の太さ (Thickness)", Range(0.01, 1.0))     = 0.35
        _ThreadJitter       ("太さの乱雑性 (Thickness Jitter)", Range(0, 1))= 0.3
        _ThreadFuzz         ("幅の揺らぎ (Fuzz Amount)", Range(0, 1))       = 0.2

        [Header(Winding Layout)]
        _WindingCount       ("巻き数 (Winding Count)", Float)               = 24
        _ThreadDensity      ("糸の密度倍率 (Density Mult)", Float)          = 1.0
        _FiberAngle         ("基準の糸の角度 (Base Fiber Angle deg)", Range(-89, 89)) = 0

        [Header(Toon Shading)]
        _ToonSteps          ("トゥーン段階数 (Toon Steps)", Range(1, 8))    = 1
        _ToonSmooth         ("段差の柔らかさ (Toon Smooth)", Range(0.001, 0.5)) = 0.03
        _AmbientBoost       ("環境光の底上げ (Ambient Boost)", Range(0, 1)) = 0.35
        _LightInfluence     ("シーン光の反映度 (Light Influence)", Range(0, 1)) = 0.35

        [Header(Rim Light)]
        _RimColor           ("リムライト色 (Rim Color)", Color)            = (0.8, 0.9, 1.0, 1)
        _RimPower           ("リム幅 / 鋭さ (Rim Power)", Range(0.5, 16))   = 4.0
        _RimStrength        ("リム強さ (Rim Strength)", Range(0, 4))        = 0.3
        _RimFloor           ("リムの下限/全体発光 (Rim Floor)", Range(0, 1)) = 0.05


        [Header(Layer Stack)]
        _LayerCount         ("レイヤー枚数 (Layer Count)", Range(1, 8))     = 3
        _LayerAngleStep     ("レイヤー角度ステップ (Angle Step deg)", Range(-45, 45)) = 8
        _LayerPosStepX      ("レイヤー位置ステップ X 円周 (Pos Step X)", Float) = 0.02
        _LayerPosStepY      ("レイヤー位置ステップ Y 軸 (Pos Step Y)", Float) = 0.0
        _LayerThicknessFalloff ("奥レイヤーの減衰 (Thickness Falloff)", Range(0, 1)) = 0.0

        // ---- 粘液の質感（蜘蛛糸・蜘蛛の巣と同じ塗り） ----
        // 粘液感を下げると太り・玉・膜・ツヤ・透けが一緒に弱まる（0 で乾いた細い糸）
        [Header(Goo Shape)]
        _GooAmount    ("粘液感 0で乾いた糸 (Goo Amount)", Range(0, 1))       = 1
        _GooThick     ("粘液の太さ倍率 (Goo Thickness)", Range(0.5, 4))      = 1.6
        _GooBeads     ("糊の玉の大きさ (Glue Beads)", Range(0, 1))           = 0.15
        _GooFlat      ("帯の平たさ (Ribbon Flatness)", Range(0, 0.95))      = 0.45
        _GooFiberMix  ("帯の中の筋の濃さ (Fiber Lines)", Range(0, 1))         = 0.5
        _GooFiberLines("帯1本あたりの筋の本数 (Lines Per Ribbon)", Range(1, 8)) = 4
        _GooOverlapShadow ("重なりの影 (Overlap Shadow)", Range(0, 1))       = 0.6
        _GooWebFill   ("隣の糸との間の膜 (Membrane Fill)", Range(0, 1))       = 0.5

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

        [Header(Projection Fit)]
        _ProjectRange       ("投影の許容距離 (Project Range m)", Range(0, 0.5)) = 0.1

        [Header(Glue Thickness)]
        _GlueThickness      ("糸の厚み m 輪郭の外への膨張 (Glue Thickness)", Range(0, 0.2)) = 0.06

        // 0 = 体に沿う、1 = 最太部に合わせた両端が丸い筒（カプセル）で包む。
        // 位置・半径は駆動スクリプトが _EvenGirthA / _EvenGirthB で渡す（未指定時はボックス内接円柱を使用）。
        [Header(Even Girth)]
        _EvenGirth          ("太さをそろえる 0=体に沿う 1=均一な繭 (Even Girth)", Range(0, 1)) = 0
        _EvenGirthEndsAt    ("太さをそろえる終値 0で無効 (Even Girth Ends At)", Range(0, 1)) = 0
        [HideInInspector] _EvenGirthA ("Even Girth Bottom xyz (script)", Vector) = (0, 0, 0, 0)
        [HideInInspector] _EvenGirthB ("Even Girth Top xyz w=Radius (script)", Vector) = (0, 0, 0, 0)

        // グループ統合・全身繭では Udon（CocoonGroupLinker 等）が部位（最大 16）と接続部位の組を MPB で渡す。
        // プロパティ名 Bridge は既存マテリアルおよび Udon 参照互換のため変更しない。
        [Header(Group Volume)]
        _GroupBulge ("まとめ描きの膨らみ m (Group Bulge)", Range(0, 0.12)) = 0.045
        _GroupBridgeSpan ("繭同士の接続部位を作る距離 m (Group Connection Span)", Range(0, 0.5)) = 0.1
        _GroupRadiusScale ("まとめ繭の半径フィット (Group Radius Fit)", Range(0.25, 1)) = 0.75
        _GroupAxisBlend ("軸をつなぐ滑らかさ m (Axis Blend)", Range(0.025, 0.4)) = 0.12
        _GroupShellBlend ("部位間の一体感 (Group Shell Blend)", Range(0, 4)) = 0.8
        _GroupMarchSteps ("まとめ繭のレイマーチ最大歩数 (Shell March Steps)", Range(32, 160)) = 80
        // 深度テクスチャ上で完全に隠れた 2x2 画素をレイマーチ前に捨てる（既定 ON）。
        // 深度バッファで前を隠さない物（Queue <= 2500 の ShadowCaster 付き ZWrite Off や alpha-to-coverage）や
        // MSAA で 1px 未満の隙間越しの箇所が欠ける場合は OFF にする。
        [ToggleUI] _GroupDepthCut ("隠れたまとめ繭を quad 単位で捨てる (Shell Depth Cut)", Float) = 1
        // _GroupBridgePairs[k].w > 0 の接続部位の半高倍率（w = 0 の組と木の繭には非適用）。
        _GroupBridgeHeightScale ("絞った繭同士の接続部位の高さ倍率 (Connection Height Scale)", Range(0, 1.5)) = 1

        [Header(Edge Fray)]
        _GooEdgeFray        ("巻きの端のほつれ幅 m (Edge Fray)", Range(0, 0.2)) = 0.03

        // 巻きアニメ（CGINC/SpiderCocoon_Goo.cginc）。実行時は Udon が MPB で進み具合を渡す（OFF で完成形）。
        [Header(Winding Animation)]
        [ToggleUI] _WindEnable ("巻きアニメ有効 (Winding Animation)", Float) = 0
        _WindProgress ("巻きの進み具合 (Winding Progress)", Range(0, 1)) = 1

        // 体表 glue と全身殻の表面模様（CGINC/SpiderCocoon_Sheet.cginc）。キーワード SC_SURFACE_NET で切替。
        // スクリプトから変更する際は _SurfaceStyle とキーワードを同期すること（未定義時は 0 扱い）。
        // 0 = 繭の帯、1 = 蜘蛛の巣ドレープ風（長さ単位 m、玉のみ名前衝突回避で _SheetBeads / _SheetBeadFreq）。
        [Header(Surface Style)]
        [Enum(Cocoon Bands,0,Sticky Net,1)] _SurfaceStyle ("表面の模様 0=繭の帯 1=蜘蛛の巣ドレープ (Surface Style)", Float) = 0
        _SheetBandWidth     ("粘液の帯の幅 m (Band Width)", Range(0.02, 0.5)) = 0.12
        _SheetRotation      ("帯の向き 角度 0=体の周りを水平 (Band Rotation)", Range(0, 180)) = 10
        _SheetAlongScale    ("帯に沿った模様の細かさ (Along Scale)", Range(0.1, 10)) = 3
        _SheetSeed          ("模様のシード (Sheet Seed)", Float) = 0
        [IntRange] _SheetLayers ("重ねる膜の枚数 (Layers)", Range(1, 3)) = 2
        _SheetLayerTwist    ("層ごとの回転 角度 (Layer Twist)", Range(0, 180)) = 8
        _SheetLayerShift    ("2枚目以降の模様のずれ m (Pattern Shift)", Range(0, 0.3)) = 0.08
        _SheetLayerOpacity  ("層ごとの不透明度倍率 (Layer Opacity)", Range(0.3, 1)) = 0.95
        // > 0 で継ぎ目なしのらせん巻き（外殻 2 パスのみ有効。現在は正かゼロかのみ判定）。
        _SheetSeamBlend     ("継ぎ目なしの巻き方 ドライバーが入れる 0=切 (Seamless Wrap)", Range(0, 90)) = 0
        [IntRange] _GooStrands ("束の本数 (Strands)", Range(1, 4))           = 3
        _GooWidth           ("束の太さ 帯幅比 (Strand Width)", Range(0.02, 1)) = 0.24
        _GooSpread          ("束の並ぶ幅 (Spread)", Range(0, 1))             = 0.6
        _GooWobble          ("蛇行の振れ幅 (Wobble)", Range(0, 0.5))          = 0.16
        _GooWobbleFreq      ("蛇行の細かさ uv.x毎 (Wobble Freq)", Float)      = 0.7
        _SheetBeads         ("くびれと玉 (Beads)", Range(0, 1))              = 0.55
        _SheetBeadFreq      ("玉の細かさ uv.x毎 (Bead Freq)", Float)          = 2.2
        _GooMerge           ("融合の粘り (Merge)", Range(0, 1))              = 0.35
        _GooWeb             ("束の間の膜の量 (Web Amount)", Range(0, 1))      = 0.6
        _GooWebCell         ("穴の間隔 uv.x単位 (Hole Spacing)", Float)       = 0.3
        _GooWebRows         ("幅方向の穴の列数 (Hole Rows)", Range(1, 8))     = 2.5
        _GooWebHole         ("穴の開き具合 (Hole Size)", Range(0, 1))         = 0.85

        // 輪の中に入り込んだ別の部位（腕の内側・隣の腿など）を巻かない。巻いている骨の
        // 軸から見て、体表の向き（法線）が外向きの度合いがこの値未満の面を除く。-1 で無効
        [Header(Facing Cull)]
        _WrapFacing         ("他の部位を除く面の向き -1で無効 (Facing Cull)", Range(-1, 1)) = -1
        _WrapFrontOnly      ("軸より手前の面だけ巻く -1で無効 (Wrap Front Only)", Range(-1, 1)) = -1

        [Header(Vision Jack)]
        [Toggle] _VisionJackEnable ("視界ジャック有効 (Vision Jack)", Float) = 1
        [Toggle] _VisionJackInMirror ("ミラー内でも発火 (In Mirror)", Float) = 0
        _JackRadius         ("ジャック内壁の半径倍率 (Jack Radius Scale)", Range(0.2, 2)) = 0.7
        // 駆動スクリプトが _JackHead を渡した時のみ、本人向けの球内壁（下向きを開口）または _EvenGirth の筒内壁へ切替。
        // 未指定（w = 0）時は従来の紡錘形内壁（_JackRadius 倍率）。
        [HideInInspector] _JackHead ("Jack Head xyz w=Gate Radius (script)", Vector) = (0, 0, 0, 0)

        [Header(Render State)]
        // ジャック壁の目印に使うステンシルビット。他のステンシル利用シェーダー
        // （アバター等）と衝突する場合にワールド側で付け替えられるようにする。
        // 本体とデカールの両マテリアルで同じ値に揃えること。
        [IntRange] _StencilRef ("ステンシル ビット (Stencil Bit)", Range(0, 255)) = 128
        // 体表 glue（Pass 2/3）のステンシル条件: (stencil & ReadMask) == Ref。
        //   既定 0 / 208 = ジャック(128)・蜘蛛糸の芯(64)・蜘蛛の体(16)がいずれも立っていない画素に描画
        //   （ZTest Always の glue が手前の糸・蜘蛛の脚を上塗りしないため）。
        //   Projector 併用時は 32 / 240 = 受け手ビット(32)が立ち、128/64/16 が立っていない画素のみに限定（床・壁漏れ防止）。
        //   ビット変更時は本体・デカール・糸・マスク・蜘蛛の体の各マテリアルで揃えること。
        [IntRange] _GlueStencilRef      ("glue を描く画素のステンシル値 0=従来 32=繭プロジェクター (Glue Stencil Ref)", Range(0, 255)) = 0
        [IntRange] _GlueStencilReadMask ("glue のステンシル比較ビット 208=ジャック+糸+蜘蛛の体 240=+受け手 (Glue Stencil ReadMask)", Range(0, 255)) = 208

        // エディタ専用: 質感の継承元 GUID 記録（xyz = 先頭 18 桁を 24bit ずつ、w = 0:なし / 2:リンク）。HLSL 未使用。
        [HideInInspector] _SilkLookLink ("Silk Look Link (editor only)", Vector) = (0, 0, 0, 0)
    }

    SubShader
    {
        // DisableBatching 必須: バッチングされると unity_ObjectToWorld が単位行列相当になり、
        // ローカル空間の円筒判定・発火判定がすべて壊れるため。
        Tags { "Queue" = "Transparent" "RenderType" = "Transparent" "IgnoreProjector" = "True" "DisableBatching" = "True" }

        CGINCLUDE
        #include "UnityCG.cginc"
        #include "Lighting.cginc"

        #include "CGINC/SpiderCocoon_Noise.cginc"
        #include "CGINC/SpiderCocoon_Common.cginc"
        // 繭本体などと共有の uniform のうち、デカールでは固定値にするもの（Common の uniform は使われずに消える）
        #define _ThreadFuzzScale 8.0
        #define _GooWebScale     6.0
        #define _JackStretch     1.0
        #include "CGINC/SpiderCocoon_Thread.cginc"
        #include "CGINC/SpiderCocoon_Lighting.cginc"
        #include "CGINC/SpiderGoo_Shading.cginc"
        // 表面の模様「蜘蛛の巣ドレープ」（_SurfaceStyle）を使えるようにする。Goo の後に Sheet を読む
        #define SC_COCOON_SHEET_STYLE
        #define _GooBeadFreq 14.0
        #include "CGINC/SpiderCocoon_Goo.cginc"
        // Sheet が _GooBeadFreq を別の uniform に付け替えるので、ここで外す
        #undef _GooBeadFreq
        #include "CGINC/SpiderCocoon_Sheet.cginc"
        #include "CGINC/SpiderCocoon_VisionJack.cginc"

        UNITY_DECLARE_SCREENSPACE_TEXTURE(_CameraDepthTexture);

        // ※ _JackRadius は共通化に伴い Common.cginc 側で宣言
        static const float _RadiusFit = 0.5;
        static const float _HeightFit = 0.5;
        float _ProjectRange;
        float _GlueThickness;
        // 捕まった本人の視界（実際の繭の内側）。_JackHead は駆動スクリプトが渡す（xyz = 本人の頭、w = 発火の半径 m）
        static const float _JackHoodRadius = 0.15;
        static const float _JackHoodOpen   = 55.0;
        float4 _JackHead;

        // 近接した繭を 1 つの繭として描く（CocoonGroupLinker が MPB で指示する）
        #include "CGINC/SpiderCocoon_Group.cginc"

        static const float _GroundDetectScale = 0.05;
        static const float _GroundNormalY     = 0.8;

        // 深度の LOD0 サンプル（動的ループ内でも安全な明示 LOD 版）
        #if defined(UNITY_STEREO_INSTANCING_ENABLED) || defined(UNITY_STEREO_MULTIVIEW_ENABLED)
            #define SC_SAMPLE_DEPTH_LOD(uv) (UNITY_SAMPLE_TEX2DARRAY_LOD(_CameraDepthTexture, float3((uv).x, (uv).y, (float)unity_StereoEyeIndex), 0).r)
        #else
            #define SC_SAMPLE_DEPTH_LOD(uv) (tex2Dlod(_CameraDepthTexture, float4((uv).x, (uv).y, 0, 0)).r)
        #endif

        // VR ステレオ規約（全パス統一）:
        //   1) 画面 UV は常に片目ローカル（0..1）で保持し、NDC 復元や隣接オフセットもこの空間で計算する。
        //   2) _CameraDepthTexture 参照時のみ SC_DEPTH_UV() で Single-Pass(double-wide) 用へ変換する。
        //      Instanced/mono では恒等変換（配列スライスは SC_SAMPLE_DEPTH_LOD が処理）。
        #define SC_DEPTH_UV(uv) UnityStereoTransformScreenSpaceTex(uv)

        // 片目ローカルUVでの 1px サイズ。
        // Single-Pass(double-wide) の _ScreenParams.x は「両目合計」の幅を返すため、
        // unity_StereoScaleOffset の scale（=0.5）で片目ぶんへ換算する。
        float2 SC_EyeTexelSize()
        {
            float2 ts = 1.0 / _ScreenParams.xy;
        #if defined(UNITY_SINGLE_PASS_STEREO)
            ts.x /= unity_StereoScaleOffset[unity_StereoEyeIndex].x;
        #endif
            return ts;
        }

        // 斜交（oblique）投影対応の視線深度復元。
        // ミラーカメラは鏡面に沿った「斜めの近クリップ面」を使うため、通常の
        // LinearEyeDepth（_ZBufferParams）では深度を正しく復元できない。
        // 射影行列の疎な構造を利用し、生深度とNDC座標から視線前方距離を解析的に逆算する。
        //   clip = P・view,  view.z = -w,  clip.w = w
        //   view.x = w(ndc.x + P02)/P00,  view.y = w(ndc.y + P12)/P11
        //   z行: ndcZ・w = P20・x + P21・y + P22・z + P23  →  w = P23 / (ndcZ - K)
        float SC_EyeDepthOblique(float2 uv, float rawDepth)
        {
            float2 ndc = float2(uv.x * 2.0 - 1.0, (uv.y * 2.0 - 1.0) * _ProjectionParams.x);
            #if defined(UNITY_REVERSED_Z)
                float ndcZ = rawDepth;
            #else
                float ndcZ = rawDepth * 2.0 - 1.0;
            #endif
            float K = UNITY_MATRIX_P._m20 * (ndc.x + UNITY_MATRIX_P._m02) / UNITY_MATRIX_P._m00
                    + UNITY_MATRIX_P._m21 * (ndc.y + UNITY_MATRIX_P._m12) / UNITY_MATRIX_P._m11
                    - UNITY_MATRIX_P._m22;
            float denom = ndcZ - K;
            denom = (abs(denom) < 1e-8) ? 1e-8 : denom;
            return UNITY_MATRIX_P._m23 / denom;
        }

        // 画面上の任意 UV の深度から view 空間座標を厳密復元（斜交投影対応。
        // SC_EyeDepthOblique と同じ代数で、xy 成分まで求める版）
        float3 SC_ViewPosAt(float2 uv, float rawDepth)
        {
            float2 ndc = float2(uv.x * 2.0 - 1.0, (uv.y * 2.0 - 1.0) * _ProjectionParams.x);
            #if defined(UNITY_REVERSED_Z)
                float ndcZ = rawDepth;
            #else
                float ndcZ = rawDepth * 2.0 - 1.0;
            #endif
            // 途中 return すると VR ステレオバリアントで FXC が未初期化警告を出すため末尾で 1 回だけ返す。
            float3 viewPos;
            if (unity_OrthoParams.w > 0.5)
            {
                float x = (ndc.x - UNITY_MATRIX_P._m03) / UNITY_MATRIX_P._m00;
                float y = (ndc.y - UNITY_MATRIX_P._m13) / UNITY_MATRIX_P._m11;
                float z = (ndcZ - UNITY_MATRIX_P._m20 * x - UNITY_MATRIX_P._m21 * y
                           - UNITY_MATRIX_P._m23) / UNITY_MATRIX_P._m22;
                viewPos = float3(x, y, z);
            }
            else
            {
                float K = UNITY_MATRIX_P._m20 * (ndc.x + UNITY_MATRIX_P._m02) / UNITY_MATRIX_P._m00
                        + UNITY_MATRIX_P._m21 * (ndc.y + UNITY_MATRIX_P._m12) / UNITY_MATRIX_P._m11
                        - UNITY_MATRIX_P._m22;
                float denom = ndcZ - K;
                denom = (abs(denom) < 1e-8) ? 1e-8 : denom;
                float w = UNITY_MATRIX_P._m23 / denom;
                viewPos = float3(w * (ndc.x + UNITY_MATRIX_P._m02) / UNITY_MATRIX_P._m00,
                                 w * (ndc.y + UNITY_MATRIX_P._m12) / UNITY_MATRIX_P._m11,
                                 -w);
            }
            return viewPos;
        }

        // 隣接 4 点の深度を厳密復元して世界法線を求める。
        // ddx/ddy は浅い角度で外積の向きが暴れるため使わず、輪郭段差は深度差の小さい側を選んで回避する。
        bool SC_SurfaceNormalW(float2 uv, float rawDepth0, float stepW, out float3 nW)
        {
            nW = float3(0.0, 1.0, 0.0);
            float3 p0 = SC_ViewPosAt(uv, rawDepth0);
            float  z0 = -p0.z;

            // 画素数固定だと近距離で微細な起伏（肩・しわ等）を床と誤判定するため、世界約 _GroundDetectScale (m) 基準にする。
            float2 px;
            px.x = 0.5 * abs(UNITY_MATRIX_P._m00) * stepW / max(z0, 0.05);
            px.y = 0.5 * abs(UNITY_MATRIX_P._m11) * stepW / max(z0, 0.05);
            px = max(px, 2.0 * SC_EyeTexelSize());   // 最低2px（片目ローカル基準）
            px = min(px, 0.1);                       // 近距離で間隔が画面を覆うほど暴走しない上限

            // 片目 0..1 外のサンプルは深度クランプ＋NDC 外挿で偽の点（dz≈0）を作るため、dz を無限大扱いにして除外する。
            float2 uvMax = 1.0 - SC_EyeTexelSize();  // 1.0丁度は隣の目の先頭テクセルに触れる

            // X 方向: オフセット軸のみ範囲検査（非オフセット軸まで検査すると端の 1px 帯が常に false になる）。
            float2 uvR = uv + float2(px.x, 0.0);
            float2 uvL = uv - float2(px.x, 0.0);
            bool   inR = (uvR.x <= uvMax.x);
            bool   inL = (uvL.x >= 0.0);
            float3 pR = SC_ViewPosAt(uvR, SC_SAMPLE_DEPTH_LOD(SC_DEPTH_UV(uvR)));
            float3 pL = SC_ViewPosAt(uvL, SC_SAMPLE_DEPTH_LOD(SC_DEPTH_UV(uvL)));
            float dzR = inR ? abs(-pR.z - z0) : 1e9;
            float dzL = inL ? abs(-pL.z - z0) : 1e9;
            float3 dX = (dzR <= dzL) ? (pR - p0) : (p0 - pL);

            // Y方向も同様
            float2 uvU = uv + float2(0.0, px.y);
            float2 uvD = uv - float2(0.0, px.y);
            bool   inU = (uvU.y <= uvMax.y);
            bool   inD = (uvD.y >= 0.0);
            float3 pU = SC_ViewPosAt(uvU, SC_SAMPLE_DEPTH_LOD(SC_DEPTH_UV(uvU)));
            float3 pD = SC_ViewPosAt(uvD, SC_SAMPLE_DEPTH_LOD(SC_DEPTH_UV(uvD)));
            float dzU = inU ? abs(-pU.z - z0) : 1e9;
            float dzD = inD ? abs(-pD.z - z0) : 1e9;
            float3 dY = (dzU <= dzD) ? (pU - p0) : (p0 - pD);

            // 両側とも大きな深度跳び＝輪郭画素 → 水平面ではない扱い
            float maxStep = 0.10 + 0.05 * z0 + stepW * 2.0; // 距離とサンプル間隔に応じた許容段差
            if (min(dzR, dzL) > maxStep) return false;
            if (min(dzU, dzD) > maxStep) return false;

            // view 空間の法線 → 世界空間へ（V の回転部の転置＝逆変換）
            float3 nV = cross(dX, dY);
            // 法線構成不可時に (0,1,0) にすると床誤判定で画面端に糸抜け帯（VR でチラつき）が出るため false を返す。
            if (dot(nV, nV) < 1e-14) return false;
            nW = mul(nV, (float3x3)UNITY_MATRIX_V);
            nW = normalize(nW + float3(0.0, 1e-6, 0.0));
            return true;
        }

        // 床・天井か（法線が作れない輪郭・画面端は「水平面ではない」扱い）
        bool SC_IsHorizontalSurface(float2 uv, float rawDepth0)
        {
            float3 nW;
            if (!SC_SurfaceNormalW(uv, rawDepth0, _GroundDetectScale, nW)) return false;
            return abs(nW.y) > _GroundNormalY;
        }

        // 体表の向きと軸からの前後で「輪の中に入り込んだ別の部位」を除く（_WrapFacing / _WrapFrontOnly。-1 で無効）
        bool SC_WrapFacingOKAt(float2 uv, float rawDepth, float3 worldPos, float3 c, float3 ax)
        {
            if (!SCG_FrontSideOKAt(worldPos, c, ax)) return false;
            if (_WrapFacing <= -0.999) return true;
            float3 nW;
            // 細い手首でも向きが取れるよう、床判定より細かい間隔（約 1cm）で復元する。
            // 向きが取れない輪郭の画素は残す（除くと縁が欠ける）
            if (!SC_SurfaceNormalW(uv, rawDepth, 0.01, nW)) return true;
            if (dot(nW, _WorldSpaceCameraPos - worldPos) < 0.0) nW = -nW;   // 見えている面はカメラを向く
            return SCG_FacingOKAt(worldPos, nW, c, ax);
        }

        // 視界ジャック（包まれ演出）の発火判定。vert/frag で同一のこの関数を使い、
        // 判定を一致させる。実体は共通実装（SpiderCocoon_VisionJack.cginc）で、
        // 中央カメラ位置により左右の目で必ず同じ結果になる。
        // ※ SC_CylRadialNormal / SC_ShadeCocoonAt は
        //    SpiderCocoon_Goo.cginc にある（繭と共通）。
        // 駆動スクリプトが本人の頭の位置を渡しているとき（_JackHead.w が 0 でない）は、箱の円柱ではなく
        // 「カメラが本人の頭の近く（w m 以内）にあるか」で決める。捕まった本人の目だけが入るので、
        // 覗き込んだ他の人の視界はジャックされない（w < 0 は「この画面では出さない」）
        bool SC_DecalJackActive()
        {
            if (abs(_JackHead.w) > 1e-5)
            {
                if (_JackHead.w < 0.0 || _VisionJackEnable < 0.5) return false;
                if (SC_IsInMirror() && _VisionJackInMirror < 0.5) return false;
                return distance(SC_MonoCameraPos(), _JackHead.xyz) < _JackHead.w;
            }
            return SC_VisionJackActiveEx(_RadiusFit, _HeightFit);
        }

        // Pass 2 の早い棄却用: 視線半直線（z <= zMax、ローカル座標）と円柱・箱の交差判定。
        // 交差しない画素は床判定（4 タップ）と糸の厚みループ（24 タップ）の前に捨てられる。
        // 数値誤差で縁の画素を捨てないよう SC_EARLY_MARGIN だけ広げる。
        #define SC_EARLY_MARGIN 0.001   // ローカル座標での余裕（箱が 1 m 前後なら約 1 mm）

        // 半直線と、軸が Y の円柱（xz 半径 R、高さ ±Hh）
        bool SC_RayHitsCylinder(float3 o, float3 d, float zMax, float R, float Hh)
        {
            float zLo = -1e9, zHi = zMax * 1.001 + 0.01;   // 表面の深度にも少し余裕を持たせる
            // 高さ（Y の板）
            if (abs(d.y) > 1e-7)
            {
                float t1 = (-Hh - o.y) / d.y, t2 = (Hh - o.y) / d.y;
                zLo = max(zLo, min(t1, t2)); zHi = min(zHi, max(t1, t2));
            }
            else if (abs(o.y) > Hh) return false;
            // 遠距離での桁落ちを避けるため、二次方程式を直接解かず最近接位置 tc 基準で求める。
            float a = dot(d.xz, d.xz);
            if (a > 1e-12)
            {
                float  tc = -dot(o.xz, d.xz) / a;
                float2 q  = o.xz + d.xz * tc;               // 視線が円の中心に一番近づく点
                float  h2 = R * R - dot(q, q);
                if (h2 < 0.0) return false;                 // 円に届かない
                float  hw = sqrt(h2 / a);
                zLo = max(zLo, tc - hw); zHi = min(zHi, tc + hw);
            }
            else if (dot(o.xz, o.xz) > R * R) return false;
            return zLo <= zHi;
        }

        // 半直線と、原点中心の箱（半サイズ hb）
        bool SC_RayHitsBox(float3 o, float3 d, float zMax, float3 hb)
        {
            float zLo = -1e9, zHi = zMax * 1.001 + 0.01;
            [unroll]
            for (int a = 0; a < 3; ++a)
            {
                if (abs(d[a]) > 1e-7)
                {
                    float t1 = (-hb[a] - o[a]) / d[a], t2 = (hb[a] - o[a]) / d[a];
                    zLo = max(zLo, min(t1, t2)); zHi = min(zHi, max(t1, t2));
                }
                else if (abs(o[a]) > hb[a]) return false;
            }
            return zLo <= zHi;
        }

        // 糸の厚みのループ（Pass 2）の 8 方向。sincos を毎回計算せず定数で持つ
        static const float2 SC_GLUE_DIRS[8] =
        {
            float2( 1.0,         0.0        ), float2( 0.70710678,  0.70710678),
            float2( 0.0,         1.0        ), float2(-0.70710678,  0.70710678),
            float2(-1.0,         0.0        ), float2(-0.70710678, -0.70710678),
            float2( 0.0,        -1.0        ), float2( 0.70710678, -0.70710678)
        };

        bool SC_HasDepth(float rawDepth)
        {
        #if defined(UNITY_REVERSED_Z)
            return rawDepth > 1e-7;
        #else
            return rawDepth < 1.0 - 1e-7;
        #endif
        }

        #include "CGINC/SpiderCocoon_GroupShell.cginc"

        // ---- 太さをそろえる筒（_EvenGirth、カプセル） ----
        // 体の繭と筒の交点を画素ごとに比較し手前を描く（0=無効、1=体全体が筒内）。
        // _EvenGirthEndsAt > _EvenGirth の間は終値半径 rc で球中心を内寄せし、途中で頭上に飛び出すのを防ぐ。
        // 筒は式で交点を求めるため体輪郭の外にも描けるが、ボックス外ではほつれて切る。グループまとめ描きでは無効。
        float  _EvenGirth;
        float  _EvenGirthEndsAt;
        static const float _EvenGirthMargin = 0.02;
        float4 _EvenGirthA;       // xyz = 筒の下端（ワールド）
        float4 _EvenGirthB;       // xyz = 筒の上端、w = 体の一番太い所の半径 m（0 以下 = 渡されていない）
        float  _GlueStencilRef;   // 繭プロジェクターと組んでいるか（0 でない）を頂点で見る（パス 6）

        // 筒（カプセル）の軸の両端 a・b と半径 r。使わないときは false。
        // eyeA・eyeB は「捕まった本人の目が筒の中か」を決めるための両端（今の半径 r ぶんだけ内側）。a・b は太る途中に
        // rc - r だけ短いので、a・b で決めると本人の目（頭の上の方）が筒の外になってしまう。
        // 太る途中でなければ（_EvenGirthEndsAt が _EvenGirth 以下）a・b と同じ
        bool SC_GirthCapsule(out float3 a, out float3 b, out float r, out float3 eyeA, out float3 eyeB)
        {
            a = float3(0.0, 0.0, 0.0);
            b = a;
            r = 0.0;
            eyeA = a;
            eyeB = a;
            if (_EvenGirth <= 0.001 || SCG_Lead() || SCG_Hidden()) return false;
            float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
            float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
            float3 colZ = float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22);
            float3 lo, hi;
            float  R;
            bool   fromBones = _EvenGirthB.w > 0.0;
            if (fromBones)
            {
                lo = _EvenGirthA.xyz;
                hi = _EvenGirthB.xyz;
                R  = _EvenGirthB.w;
            }
            else
            {
                // 駆動スクリプトの値が無いとき: この箱の円柱（円筒半径・円筒高さ）
                float3 c = float3(unity_ObjectToWorld._m03, unity_ObjectToWorld._m13, unity_ObjectToWorld._m23);
                lo = c - colY * _HeightFit;
                hi = c + colY * _HeightFit;
                R  = _RadiusFit * 0.5 * (length(colX) + length(colZ));
            }
            float k  = saturate(_EvenGirth);
            float kc = max(k, saturate(_EvenGirthEndsAt));
            float T  = max(_GlueThickness, 0.0);
            float rk = max(R + _EvenGirthMargin, 0.0) + T;
            r        = k * rk;
            float rc = kc * rk;
            // 両端の球の中心は太り終わった半径 rc で決め、細い途中で端が頭の上へ飛び出すのを防ぐ
            float3 ab = hi - lo;
            float  L  = length(ab);
            float3 u  = (L > 1e-5) ? ab / L : normalize(colY);
            lo -= u * (kc * T);
            hi += u * (kc * T);
            L  += 2.0 * kc * T;
            if (!fromBones)
            {
                // 箱の円柱から作った筒は、箱の半幅・半分の高さから、ほつれ幅ぶん内側に収める
                // （そのままだと 1 に近づけたとき筒が箱からはみ出し、箱で切れて消えてしまう）
                float fray  = max(_GooEdgeFray, 0.0);
                float halfL = clamp(0.5 * L, 0.0, max(0.5 * length(colY) - fray, 0.0));
                float3 mid  = 0.5 * (lo + hi);
                float cap   = 0.5 * min(length(colX), length(colZ)) - fray;
                r  = min(r, cap);
                rc = min(rc, cap);
                lo = mid - u * halfL;
                hi = mid + u * halfL;
                L  = 2.0 * halfL;
            }
            float inset = min(rc, 0.5 * L);
            a = lo + u * inset;
            b = hi - u * inset;
            float insetEye = min(r, 0.5 * L);
            eyeA = lo + u * insetEye;
            eyeB = hi - u * insetEye;
            return r > 1e-4;
        }

        // 視線と球の手前の交点までの距離（rd は正規化）。当たらない・始点が中なら負
        float SC_RaySphereNear(float3 ro, float3 rd, float3 c, float r)
        {
            float3 oc = ro - c;
            float  b  = dot(oc, rd);
            float  h  = b * b - (dot(oc, oc) - r * r);
            return (h > 0.0) ? -b - sqrt(h) : -1.0;
        }

        // 視線とカプセルの手前の交点までの距離（rd は正規化）。当たらない・始点が中なら負。
        // カプセル = 筒の側面と両端の球。外から入る点は、それぞれに入る点のうち一番手前（筒の平らな端は球の中なので見なくてよい）
        float SC_RayCapsuleNear(float3 ro, float3 rd, float3 pa, float3 pb, float r)
        {
            float  t    = 1e9;
            float3 ba   = pb - pa;
            float  baba = dot(ba, ba);
            if (baba > 1e-8)
            {
                float3 oa   = ro - pa;
                float  bard = dot(ba, rd);
                float  baoa = dot(ba, oa);
                float  qa   = baba - bard * bard;   // 視線が軸と平行に近いと 0 になる（そのときは端の球だけで決まる）
                float  qb   = baba * dot(rd, oa) - baoa * bard;
                float  qc   = baba * dot(oa, oa) - baoa * baoa - r * r * baba;
                float  h    = qb * qb - qa * qc;
                if (qa > 1e-6 * baba && h >= 0.0)
                {
                    float ts = (-qb - sqrt(h)) / qa;
                    float y  = baoa + ts * bard;    // 軸に沿った位置（0〜baba が筒の側面）
                    if (ts > 0.0 && y > 0.0 && y < baba) t = ts;
                }
            }
            float t0 = SC_RaySphereNear(ro, rd, pa, r);
            float t1 = SC_RaySphereNear(ro, rd, pb, r);
            if (t0 > 0.0) t = min(t, t0);
            if (t1 > 0.0) t = min(t, t1);
            return (t < 1e8) ? t : -1.0;
        }

        // 点 p から線分 a〜b までの距離
        float SC_SegmentDist(float3 p, float3 a, float3 b)
        {
            float3 ba = b - a;
            float3 pa = p - a;
            float  h  = saturate(dot(pa, ba) / max(dot(ba, ba), 1e-8));
            return length(pa - ba * h);
        }

        // 視線と筒の交点深度 m（無ければ 1e6）。
        // カメラ内判定は両目中点（SC_MonoCameraPos）で統一。本人カメラのみ eyeA〜eyeB の長い方でも内側扱いとする。
        float SC_GirthDepth(float3 rayPerZ, float3 a, float3 b, float r, float3 eyeA, float3 eyeB)
        {
            float3 cam = SC_MonoCameraPos();
            if (SC_SegmentDist(cam, a, b) < r) return 1e6;
            bool ownCam = _JackHead.w > 1e-5 && distance(cam, _JackHead.xyz) < _JackHead.w;
            if (ownCam && SC_SegmentDist(cam, eyeA, eyeB) < r) return 1e6;
            float len = max(length(rayPerZ), 1e-6);
            float t   = SC_RayCapsuleNear(_WorldSpaceCameraPos, rayPerZ / len, a, b, r);
            if (t <= 0.0) return 1e6;
            // 箱の外へは描かない（ほかの描き方と同じ約束。筒が箱からはみ出すと、そこは切れて見える）
            float3 p = _WorldSpaceCameraPos + rayPerZ * (t / len);
            if (any(abs(mul(unity_WorldToObject, float4(p, 1.0)).xyz) > 0.5)) return 1e6;
            return t / len;
        }

        // 筒（軸 a〜b）の上の点 p を、体の繭と同じ巻き座標・同じ帯で塗る。透明（α ≒ 0）でも捨てない
        // （筒の隙間・ほつれた所では、呼ぶ側が奥の体の繭を描けるように）。
        // 陰影の向きは筒の面の向き（軸の線分の一番近い点から外向き）なので、丸い両端も丸く見える。
        // ほつれは箱の面の近くだけ（筒が箱からはみ出して切れる所を、硬い切り口でなく糸のほつれにする）
        fixed4 SC_GirthColor(float3 p, float3 a, float3 b, float3 colX, float3 colY, float3 colZ)
        {
            float3 lp     = mul(unity_WorldToObject, float4(p, 1.0)).xyz;
            float3 q      = (abs(lp) - 0.5) * float3(length(colX), length(colY), length(colZ));   // 箱の面までの距離 m（負 = 内側）
            float  edge01 = SCG_Edge01(max(q.x, max(q.y, q.z)));
            float3 ba     = b - a;
            float  h      = saturate(dot(p - a, ba) / max(dot(ba, ba), 1e-8));
            float3 n      = p - (a + ba * h);
            float3 N      = (dot(n, n) > 1e-10) ? normalize(n) : normalize(colY);
            return SC_ShadeCocoonAtExUnclipped(lp, p, N, colX, colY, edge01);
        }

        // 筒の奥に描くものが無いとき用: 透明なら捨てる
        fixed4 SC_ShadeGirthAt(float3 p, float3 a, float3 b, float3 colX, float3 colY, float3 colZ)
        {
            fixed4 c = SC_GirthColor(p, a, b, colX, colY, colZ);
            if (c.a <= 0.001) discard;
            return c;
        }

        // ---- 本人向けの視界ジャック内壁（_JackHead） ----
        // 筒の中なら筒内壁、それ以外は両目中点を中心とする半径 _JackHoodRadius の球内壁（下向き _JackHoodOpen° を開口）。
        // 中心は両目中点で立体視を一致させ、模様は体の繭と同じボックス巻き座標を使う。_JackHead.w == 0 時は紡錘形。
        #define SC_JACK_HOOD_FADE_DEG 15.0   // 下の開きの縁をぼかす幅（度）

        // 内側の点 ro から、カプセル（線分 pa〜pb、半径 r）の外へ出る点までの距離（rd は正規化）。出ないときは負
        float SC_RayCapsuleFar(float3 ro, float3 rd, float3 pa, float3 pb, float r)
        {
            float3 ba   = pb - pa;
            float3 oa   = ro - pa;
            float  baba = dot(ba, ba);
            float  bard = dot(ba, rd);
            float  baoa = dot(ba, oa);
            float  qa   = baba - bard * bard;   // 視線が軸と平行に近いと 0 になる（そのときは進む向きの端の球から出る）
            float  qb   = baba * dot(rd, oa) - baoa * bard;
            float  qc   = baba * dot(oa, oa) - baoa * baoa - r * r * baba;
            float  h    = qb * qb - qa * qc;
            bool   top  = bard > 0.0;
            if (qa > 1e-6 * baba && h >= 0.0)
            {
                float ts = (-qb + sqrt(h)) / qa;    // 無限に長い筒から出る点
                float y  = baoa + ts * bard;        // その点の軸に沿った位置（0〜baba なら筒の側面から出る）
                if (y > 0.0 && y < baba) return ts;
                top = y >= baba;                    // 側面の外なら、そちら側の端の球から出る
            }
            float3 oc = top ? (ro - pb) : oa;
            float  b  = dot(rd, oc);
            float  hs = b * b - (dot(oc, oc) - r * r);
            return (hs > 0.0) ? -b + sqrt(hs) : -1.0;
        }

        // 視界ジャックの壁の当たり。worldDir はカメラ→画素のワールドレイ（頂点から補間）。
        // outDepth = 壁の深度（Zバッファ値）、lp / wp = 壁の点（箱のローカル / ワールド）、nOut = 塗りに使う外向きの法線、
        // fade = 頭の周りの内壁の下の開きの縁で薄める倍率（0..1。ほかの形は 1）
        void SC_DecalJackWall(float3 worldDir, out float outDepth, out float3 lp, out float3 wp,
                              out float3 nOut, out float fade)
        {
            // 早い return を使わず、out の値は先に全部決めておく（D3D の「初期化していないかもしれない変数」の警告を出さないため）
            fade     = 1.0;
            outDepth = UNITY_NEAR_CLIP_VALUE;
            lp       = float3(0.0, 0.0, 0.0);
            wp       = _WorldSpaceCameraPos;
            nOut     = float3(0.0, 1.0, 0.0);
            if (abs(_JackHead.w) <= 1e-5)
            {
                float3 nIn;
                SC_VisionJackWallHit(worldDir, _RadiusFit * _JackRadius, _HeightFit * _JackStretch, outDepth, lp, wp, nIn);
                nOut = -nIn;
            }
            else
            {
                float3 rd  = normalize(worldDir);
                float3 eye = SC_MonoCameraPos();
                float3 ga, gb, eyeA, eyeB;
                float  gr;
                float  t = -1.0;
                bool   tube = SC_GirthCapsule(ga, gb, gr, eyeA, eyeB) && SC_SegmentDist(eye, ga, gb) < gr;
                if (tube) t = SC_RayCapsuleFar(_WorldSpaceCameraPos, rd, ga, gb, gr);
                if (t > 0.0)
                {
                    // 太さをそろえた筒の内側の面。法線は軸から外向き
                    wp = _WorldSpaceCameraPos + rd * t;
                    float3 ba = gb - ga;
                    float  hh = saturate(dot(wp - ga, ba) / max(dot(ba, ba), 1e-8));
                    float3 n  = wp - (ga + ba * hh);
                    nOut = dot(n, n) > 1e-12 ? normalize(n) : -rd;
                }
                else
                {
                    // 頭の周りの内壁: 目（両目の中点）を中心にした球の奥側の面。目は球の中なので必ず当たる
                    float  R  = max(_JackHoodRadius, 0.02);
                    float3 oc = _WorldSpaceCameraPos - eye;
                    float  b  = dot(rd, oc);
                    t  = -b + sqrt(max(b * b - (dot(oc, oc) - R * R), 0.0));
                    wp = _WorldSpaceCameraPos + rd * t;
                    nOut = normalize(wp - eye);
                    // 体を見下ろす向き（体の軸の真下から _JackHoodOpen 度まで）は開ける。縁はぼかす
                    float3 up      = normalize(float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21));
                    float  fromDown = degrees(acos(clamp(-dot(nOut, up), -1.0, 1.0)));
                    fade = smoothstep(_JackHoodOpen, _JackHoodOpen + SC_JACK_HOOD_FADE_DEG, fromDown);
                }
                lp = mul(unity_WorldToObject, float4(wp, 1.0)).xyz;
                // 深度は SC_VisionJackWallHit と同じ変換（カメラの真横〜後ろは最前面）
                outDepth = SC_ClipDepth(wp);
            }
        }

        struct appdata_d
        {
            float4 vertex : POSITION;
            UNITY_VERTEX_INPUT_INSTANCE_ID
        };

        struct v2f_d
        {
            float4 pos      : SV_POSITION;
            float4 screenPos: TEXCOORD0;
            float3 worldDir : TEXCOORD1; // カメラ→頂点のワールドレイ
            UNITY_VERTEX_INPUT_INSTANCE_ID
            UNITY_VERTEX_OUTPUT_STEREO
        };

        v2f_d SC_VertTransform(appdata_d v, bool jack)
        {
            v2f_d o;
            UNITY_SETUP_INSTANCE_ID(v);
            UNITY_INITIALIZE_OUTPUT(v2f_d, o);
            UNITY_TRANSFER_INSTANCE_ID(v, o);
            UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

            float4 vtx = v.vertex;
            // ジャック中はボックスを大きく膨らませる。壁が近クリップ面より
            // 手前に来てフラグメントが消え、画面に穴が開くのを防ぐため。
            if (jack) vtx.xyz *= 100.0;
            // グループの代表は「まとめた繭」を包む大きさまで箱を広げる
            else if (SCG_Lead()) vtx.xyz *= SCG_BoxHalf() * 2.0;

            float3 worldVtx = mul(unity_ObjectToWorld, vtx).xyz;
            o.pos       = UnityObjectToClipPos(vtx);
            // ★ 必ず非ステレオ版を使う: Single-Pass(double-wide) で ComputeScreenPos を使うと
            //   SC_DEPTH_UV との二重変換で左右の深度読取と NDC 復元がズレてチラつく。
            o.screenPos = ComputeNonStereoScreenPos(o.pos);
            o.worldDir  = worldVtx - _WorldSpaceCameraPos;
            // 代表に描画を任せた繭は、ジャック以外では頂点を縮退させて何も描かない
            if (!jack && SCG_Hidden()) o.pos = float4(0.0, 0.0, 0.0, 0.0);
            return o;
        }

        v2f_d SC_VertBase(appdata_d v, out bool jack)
        {
            UNITY_SETUP_INSTANCE_ID(v);
            jack = SC_DecalJackActive();
            return SC_VertTransform(v, jack);
        }

        // Pass 0/1（ジャック専用）用の頂点シェーダー。
        // 非ジャック時は頂点を縮退させ、フラグメントを一切発生させない。
        // （Pass 0 は深度、Pass 1 はステンシルを書くため、フラグメント側の discard に
        //   頼らず頂点段階で完全に無効化し、通常時の描画へ影響ゼロを保証する。
        //   これにより視界ジャック以外はレンダーキューを完全に遵守する。）
        v2f_d vertJack(appdata_d v)
        {
            v2f_d o;
            UNITY_SETUP_INSTANCE_ID(v);
            UNITY_INITIALIZE_OUTPUT(v2f_d, o);
            UNITY_TRANSFER_INSTANCE_ID(v, o);
            UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
            if (!SC_DecalJackActive())
            {
                o.pos = float4(0.0, 0.0, 0.0, 0.0);
                return o;
            }
            return SC_VertTransform(v, true);
        }
        // Pass 2 用: ミラー内・非代表・まとめ繭ありの代表は画素不変のため頂点縮退させる。
        v2f_d vertGlue(appdata_d v)
        {
            bool jack;
            v2f_d o = SC_VertBase(v, jack);
            if (SC_IsInMirror() || SCG_Hidden() || (SCG_Lead() && _GroupBulge > 0.0005 && !jack))
                o.pos = float4(0.0, 0.0, 0.0, 0.0);
            return o;
        }
        // Pass 3（鏡専用の glue）用。鏡の外・鏡の中のジャック・まとめ繭ありの代表・代表に任せた繭は頂点で潰す
        v2f_d vertGlueMirror(appdata_d v)
        {
            bool jack;
            v2f_d o = SC_VertBase(v, jack);
            if (!SC_IsInMirror() || jack || SCG_Hidden() || (SCG_Lead() && _GroupBulge > 0.0005))
                o.pos = float4(0.0, 0.0, 0.0, 0.0);
            return o;
        }
        // Only grouped shells rasterize this additional pass.
        v2f_d vertGroupShell(appdata_d v)
        {
            bool jack;
            v2f_d o = SC_VertBase(v, jack);
            if (!SCG_Lead() || _GroupBulge <= 0.0005 || jack)
                o.pos = float4(0, 0, 0, 0);
            return o;
        }
        // Pass 6（太さをそろえた繭のうち、繭プロジェクターの目印が無い画素）用。
        // 太さをそろえない・繭プロジェクターと組んでいない（目印を見ない。Pass 2 / 3 が全部の画素で筒も描く）・
        // まとめ描きの繭は、頂点で三角形を潰す
        v2f_d vertGirth(appdata_d v)
        {
            bool jack;
            v2f_d o = SC_VertBase(v, jack);
            if (_EvenGirth <= 0.001 || _GlueStencilRef < 0.5 || SCG_Lead() || SCG_Hidden())
                o.pos = float4(0.0, 0.0, 0.0, 0.0);
            return o;
        }

        // 視線深度 1 m あたりのワールドレイ（Pass 2 / 3 / 6 共用）
        float3 SC_RayPerZ(float3 worldDir)
        {
            float3 camFwd = -UNITY_MATRIX_V[2].xyz;
            return worldDir / max(dot(worldDir, camFwd), 1e-5);
        }

        // ボックスのワールド軸列・スケール・投影許容距離の上限（Pass 2 / 3 共用）
        void SC_FitLimits(out float3 colX, out float3 colY, out float3 colZ,
                          out float sxz, out float sy, out float limR, out float limH)
        {
            colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
            colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
            colZ = float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22);
            sxz  = 0.5 * (length(colX) + length(colZ));
            sy   = length(colY);
            // ★ 許容距離を足しても「このボックスの外」へは絶対に出さない（box ローカルの半幅は 0.5）。
            limR = min(_RadiusFit + _ProjectRange / max(sxz, 1e-4), 0.5);
            limH = min(_HeightFit + _ProjectRange / max(sy, 1e-4), 0.5);
        }

        // 体表 glue の最終シェーディング（ほつれ・グループ共通巻き軸・帯着色。Pass 2 / 3 共用）
        fixed4 SC_FinishGlueCocoon(float3 localPos, float3 worldPos, float3 colX, float3 colY,
                                   float edgeDist, bool grouped)
        {
            float  edge01    = SCG_Edge01(edgeDist);
            float3 wrapLocal = SCG_WrapLocal(localPos);   // 代表はグループ共通の軸で巻く
            float3 shadeN    = SC_CylRadialNormal(wrapLocal);
            if (grouped) SCG_AxisWrap(worldPos, wrapLocal, colX, colY);
            return SC_ShadeCocoonAtEx(wrapLocal, worldPos, shadeN, colX, colY, edge01);
        }
        ENDCG

        // ================= Pass 0/1: 視界ジャック＝包まれ演出 =================
        // Pass 0 は濃い芯（不透明度 0.9 以上）の深度のみ記録し、Pass 1 が色とステンシル [_StencilRef] を描画。
        // ZTest LEqual により壁より手前の自分の体等は見えたまま、後続 glue はステンシルで上塗りを防ぐ。
        Pass
        {
            Name "VISIONJACKDEPTH"
            // ForwardBase タグ: メインライト・環境光を確実にバインドする
            // （無いと直前の描画の残り値でライティングされ、描画順で見た目が揺れる）
            Tags { "LightMode" = "ForwardBase" }

            ColorMask 0
            ZWrite On
            ZTest  LEqual
            Cull   Front

            CGPROGRAM
            #pragma vertex   vertJack
            #pragma fragment fragJackDepth
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 表面の模様（_SurfaceStyle = 1 で蜘蛛の巣ドレープ。インスペクタが揃える）

            fixed4 fragJackDepth(v2f_d i, out float outDepth : SV_Depth) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                outDepth = UNITY_NEAR_CLIP_VALUE;   // 仮値（discard 経路では書き込まれない）

                if (!SC_DecalJackActive()) discard;

                // 芯（不透明度 0.9 以上）の画素だけ深度を書く。色と光は計算しない（深度だけのパス）。
                // 不透明度の式と 0.9 の境目は色パス（Pass 1）と同じなので、書く範囲は従来と同じ。
                // 壁の形は SC_DecalJackWall（従来の紡錘形 / 頭の周りの内壁 / 太さをそろえた筒の内側）。
                // 頭の周りの内壁の下の開きの縁（fade < 1）は、色パスと同じく不透明度に fade を掛けて比べる
                float3 lp, wp, nOut;
                float  fade;
                SC_DecalJackWall(i.worldDir, outDepth, lp, wp, nOut, fade);
                if (fade < SC_JACK_DEPTH_SOLID_ALPHA) discard;   // 掛けても 0.9 に届かない（開きの中と縁）
                float need = SC_JACK_DEPTH_SOLID_ALPHA / fade;
                if (SC_CocoonAlphaAt(lp, wp, nOut, need) < need) discard;
                return 0;
            }
            ENDCG
        }

        // Pass 1: 内壁の色とステンシルを書く。芯と同じ深度も LEqual で通る。
        Pass
        {
            Name "VISIONJACK"
            // ForwardBase タグ: メインライト・環境光を確実にバインドする
            // （無いと直前の描画の残り値でライティングされ、描画順で見た目が揺れる）
            Tags { "LightMode" = "ForwardBase" }

            ZWrite Off
            ZTest  LEqual
            Cull   Front
            Blend  SrcAlpha OneMinusSrcAlpha
            Stencil
            {
                Ref       [_StencilRef]
                ReadMask  [_StencilRef]
                WriteMask [_StencilRef]
                Comp      Always
                Pass      Replace
            }

            CGPROGRAM
            #pragma vertex   vertJack
            #pragma fragment fragJack
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 表面の模様（_SurfaceStyle = 1 で蜘蛛の巣ドレープ。インスペクタが揃える）

            fixed4 fragJack(v2f_d i, out float outDepth : SV_Depth) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                outDepth = UNITY_NEAR_CLIP_VALUE;   // 仮値（discard 経路では書き込まれない）

                if (!SC_DecalJackActive()) discard;

                // 壁の形は深度パスと同じ SC_DecalJackWall。塗りは従来の SC_ShadeCocoonAt と同じ（箱の巻き座標・ほつれ無し）
                float3 lp, wp, nOut;
                float  fade;
                SC_DecalJackWall(i.worldDir, outDepth, lp, wp, nOut, fade);
                if (fade <= 0.001) discard;  // 下の開きの中は塗りを計算しない（体を見下ろす向きは軽くなる）
                float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
                float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
                fixed4 c = SC_ShadeCocoonAtExUnclipped(lp, wp, nOut, colX, colY, 1.0);
                c.a *= fade;
                if (c.a <= 0.001) discard;   // 糸の隙間・下の開き（色・深度・ステンシルとも書かない）
                return c;
            }
            ENDCG
        }

        // ================= Pass 2: 通常カメラ（glue＋糸の厚み） =================
        Pass
        {
            // ForwardBase タグ: これが無いとメインライト（_WorldSpaceLightPos0 /
            // _LightColor0）と環境光(SH)がバインドされず、直前の描画の残り値で
            // ライティングされて描画順しだいで不自然になる。
            Tags { "LightMode" = "ForwardBase" }

            ZWrite Off
            ZTest  Always
            Cull   Front
            Blend  SrcAlpha OneMinusSrcAlpha
            // ジャック(128)・蜘蛛糸の芯(64)・蜘蛛の体(16)の画素は避ける（ZTest Always による上塗り防止）。
            // Projector 併用時は _GlueStencilRef=32 / _GlueStencilReadMask=240。
            Stencil
            {
                Ref      [_GlueStencilRef]
                ReadMask [_GlueStencilReadMask]
                Comp     Equal
            }

            CGPROGRAM
            #pragma vertex   vertGlue
            #pragma fragment fragMain
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 表面の模様（_SurfaceStyle = 1 で蜘蛛の巣ドレープ。インスペクタが揃える）

            fixed4 fragMain(v2f_d i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);                       // unity_ObjectToWorld を per-instance に
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                float2 screenUV = i.screenPos.xy / max(i.screenPos.w, 1e-5);

                // ==== 通常: 深度→体表 glue。輪郭は糸の厚みぶん外へ膨張 ====
                // （視界ジャックは Pass 0/1 が担当）
                // ミラー（Pass 3 が担当）・まとめ繭ありのグループの代表（GROUP_SHELL が担当）・
                // 代表に任せた繭は、頂点シェーダー vertGlue で三角形を潰すので、ここへは来ない。

                float3 camFwd = -UNITY_MATRIX_V[2].xyz;

                float2 duv = SC_DEPTH_UV(screenUV);
                float rawDepth = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_CameraDepthTexture, duv).r;
                bool hasDepth = SC_HasDepth(rawDepth);

                float3 rayPerZ = SC_RayPerZ(i.worldDir);

                // 太さをそろえた繭（筒）の手前の面の深さ（筒を使わない・当たらないときは 1e6）
                float3 girA, girB, girEyeA, girEyeB;
                float  girR;
                float  zGirth = 1e6;
                [branch] if (SC_GirthCapsule(girA, girB, girR, girEyeA, girEyeB)) zGirth = SC_GirthDepth(rayPerZ, girA, girB, girR, girEyeA, girEyeB);
                if (!hasDepth && zGirth > 1e5) discard;   // 投影先の表面も筒も無い（空）なら描かない

                // 許容距離 _ProjectRange（ワールドm）: 円筒より近い距離にあるメッシュ
                // 表面には「そこにもメッシュがあるかのように」投影する（腕・肩対策）。
                float3 colX, colY, colZ;
                float  sxz, sy, limR, limH;
                SC_FitLimits(colX, colY, colZ, sxz, sy, limR, limH);

                // 空（深度が無い）の画素は筒だけ
                if (!hasDepth) return SC_ShadeGirthAt(_WorldSpaceCameraPos + rayPerZ * zGirth, girA, girB, colX, colY, colZ);

                float  eyeZ    = LinearEyeDepth(rawDepth);
                float3 worldPos = _WorldSpaceCameraPos + rayPerZ * eyeZ;
                float3 localPos = mul(unity_WorldToObject, float4(worldPos, 1.0)).xyz;
                // 筒が見えている面より手前にあるか（奥なら、筒は手前の物に隠れている）
                bool   girthFront = zGirth < eyeZ;

                // グループの代表（CocoonGroupLinker）は、自分の円筒の代わりに
                // 「くっついた仲間それぞれの円筒の和」の中を巻く
                // （代表に任せた繭 SCG_Hidden は頂点 vertGlue で潰してある）
                bool   grouped = SCG_Lead();
                float3 boxHalf = SCG_BoxHalf();
                float  T       = _GlueThickness;

                // 早い棄却: 視線の表面より手前区間が円柱（代表は箱）と交わらない画素は、床判定・厚みループ前に捨てる。
                float3 rayO = mul(unity_WorldToObject, float4(_WorldSpaceCameraPos, 1.0)).xyz;
                float3 rayD = mul((float3x3)unity_WorldToObject, rayPerZ);   // 視線深度 1 m あたりのローカルの進み
                bool reach;
                if (grouped)
                {
                    reach = SC_RayHitsBox(rayO, rayD, eyeZ, boxHalf + SC_EARLY_MARGIN);
                }
                else
                {
                    // 厚みがあるときは、糸の面が円柱から厚みぶんはみ出せる（下の shellIn と同じ広げ方）
                    float rCyl = (T < 0.0005) ? limR : min(limR + T / max(sxz, 1e-4), 0.5);
                    float hCyl = (T < 0.0005) ? limH : min(limH + T / max(sy, 1e-4), 0.5);
                    reach = SC_RayHitsCylinder(rayO, rayD, eyeZ, rCyl + SC_EARLY_MARGIN, hCyl + SC_EARLY_MARGIN);
                }
                if (!reach)
                {
                    // 体の繭は描けない。筒だけは視線が円柱を外れても描けることがある
                    if (!girthFront) discard;
                    return SC_ShadeGirthAt(_WorldSpaceCameraPos + rayPerZ * zGirth, girA, girB, colX, colY, colZ);
                }

                // 円柱・グループ境界を床判定（深度 4 タップ + SC_ViewPosAt×4）より先に調べ、範囲外の背景では床判定を省く
                float3 boxW    = float3(unity_ObjectToWorld._m03, unity_ObjectToWorld._m13, unity_ObjectToWorld._m23);
                float3 boxAx   = colY / max(sy, 1e-6);
                float3 ownerC  = boxW;
                float3 ownerAx = boxAx;
                bool   onGlue  = false;
                float  groupSdm = 0.0;
                if (grouped)
                {
                    if (all(abs(localPos) <= boxHalf))
                    {
                        groupSdm = SCG_GroupSDAndAxis(worldPos, ownerC, ownerAx);
                        onGlue   = groupSdm <= _ProjectRange;
                    }
                }
                else
                {
                    onGlue = (abs(localPos.y) <= limH) && (length(localPos.xz) <= limR);
                }
                // 床・天井の判定: 面の向き（厳密復元した法線が水平面か）で行う。
                // 高さ不問なので、アバター搭載・段差・ジャンプ中でも床を識別できる。
                // 印の上は本人の体なので、水平面も巻く（床・天井ゾーンは糸を glue しない）。
                [branch] if (onGlue && _GlueStencilRef < 0.5)
                {
                    if (SC_IsHorizontalSurface(screenUV, rawDepth)) onGlue = false;
                }
                // 輪の中に入り込んだ別の部位の面は巻かない（_WrapFacing / _WrapFrontOnly）
                if (onGlue) onGlue = SC_WrapFacingOKAt(screenUV, rawDepth, worldPos, ownerC, ownerAx);

                bool shellHit = false;
                float zHit = eyeZ;   // 体の繭を描く面の深さ（筒と比べる）

                if (T < 0.0005)
                {
                    // 厚み無し: 従来どおり体表そのものへ glue
                    shellHit = onGlue;
                }
                else
                {
                    // ==== 糸の厚み: glue する面を基準メッシュから厚みぶん外側へ ====
                    // 体表を「厚み T のシェル（膨張面）」に持ち上げ、その面へ glue する。
                    //  - この画素の表面そのもの      → T 手前へ持ち上げ（前面が浮く）
                    //  - 近傍の段差（輪郭のすぐ外）  → 横距離 d に応じ sqrt(T²-d²) 手前へ
                    //    （輪郭が丸く外へ張り出す。足の間隔が 2T 以内なら左右が融合）
                    // 前面と輪郭が1つの連続したシェルになるため、分離したコピー
                    // （分身）のようには見えない。
                    float zShell = 1e6;

                    if (onGlue) zShell = eyeZ - T;      // 前面の持ち上げ

                    float  zBox   = max(dot(boxW - _WorldSpaceCameraPos, camFwd), 0.05);
                    // 片目アスペクト比は射影行列から取得（double-wide の _ScreenParams だと左右で狂う）。
                    float  aspect = abs(UNITY_MATRIX_P._m11 / UNITY_MATRIX_P._m00);
                    float  zStep  = max(T * 0.3, 0.02);   // 段差（輪郭）とみなす深度差

                    // 近傍探索（reach == true の画素のみここまで来る）
                    bool   frontOnly = _WrapFrontOnly > -0.999;
                    float3 frontVc   = float3(0.0, 0.0, 0.0);
                    float  frontTh   = -1.0;
                    [branch] if (frontOnly && !grouped)
                    {
                        frontOnly = SCG_FrontSideSetup(boxW, boxAx, frontVc, frontTh);
                    }
                    [loop]
                    for (int ri = 1; ri <= 3; ++ri)
                    {
                        float d    = T * (float)ri / 3.0;                   // 横方向の距離（世界）
                        float lift = sqrt(max(T * T - d * d, 0.0));         // その距離での持ち上げ量
                        float rr   = 0.5 * UNITY_MATRIX_P._m11 * d / zBox;  // 画面 UV での半径

                        // 8 方向は定数表（SC_GLUE_DIRS）。ループを展開して sincos を省く
                        [unroll]
                        for (int di = 0; di < 8; ++di)
                        {
                            float cA = SC_GLUE_DIRS[di].x, sA = SC_GLUE_DIRS[di].y;
                            // 画面外は端へクランプ（二値棄却の左右差によるチラつき回避）。上限 1-1px は隣の目への越境防止。
                            float2 uvS = screenUV + float2(cA / aspect, sA) * rr;
                            uvS = clamp(uvS, 0.0, 1.0 - SC_EyeTexelSize());

                            float rdN = SC_SAMPLE_DEPTH_LOD(SC_DEPTH_UV(uvS));
                            if (!SC_HasDepth(rdN)) continue;
                            float zN = LinearEyeDepth(rdN);
                            if (zN >= eyeZ - zStep) continue;               // 段差（輪郭）のみ対象

                            // 近傍表面が glue 対象（円筒内）かを確認。
                            // 近傍点は「そのピクセル(uvS)のレイ」上で厳密復元する。
                            // 中心ピクセルのレイ×近傍の深度で代用すると、点が横に
                            // 最大 _GlueThickness ぶんずれ、円筒境界での採否が狂う。
                            float3 vq = SC_ViewPosAt(uvS, rdN);
                            float3 pq = mul(UNITY_MATRIX_I_V, float4(vq, 1.0)).xyz;
                            if (grouped)
                            {
                                // 仲間の円筒の中の表面も「盛る対象」＝輪郭がつながって太る
                                float3 mc, maxis;
                                if (SCG_GroupSDAndAxis(pq, mc, maxis) > _ProjectRange) continue;
                                [branch] if (frontOnly)
                                {
                                    if (!SCG_FrontSideOKAt(pq, mc, maxis)) continue;
                                }
                            }
                            else
                            {
                                float3 lq = mul(unity_WorldToObject, float4(pq, 1.0)).xyz;
                                if (abs(lq.y) > limH) continue;
                                if (length(lq.xz) > limR) continue;
                                [branch] if (frontOnly)
                                {
                                    if (!SCG_FrontSideTest(pq, boxW, boxAx, frontVc, frontTh)) continue;
                                }
                            }

                            zShell = min(zShell, zN - lift);
                        }
                    }

                    if (zShell < 1e5 && zShell < eyeZ)
                    {
                        float3 p  = _WorldSpaceCameraPos + rayPerZ * zShell;
                        float3 lp = mul(unity_WorldToObject, float4(p, 1.0)).xyz;
                        // シェルは厚みぶんだけ円筒からはみ出せる（ただし box の外は不可）
                        float exR = T / max(sxz, 1e-4);
                        float exH = T / max(sy, 1e-4);
                        float pGroupSdm = 0.0;
                        bool  shellIn;
                        if (grouped)
                        {
                            shellIn = all(abs(lp) <= boxHalf);
                            if (shellIn)
                            {
                                pGroupSdm = SCG_GroupSD(p);
                                shellIn   = pGroupSdm <= _ProjectRange + T;
                            }
                        }
                        else
                        {
                            shellIn = abs(lp.y) <= min(limH + exH, 0.5) && length(lp.xz) <= min(limR + exR, 0.5);
                        }
                        if (shellIn)
                        {
                            localPos = lp;
                            worldPos = p;
                            groupSdm = pGroupSdm;
                            shellHit = true;
                            zHit     = zShell;
                        }
                    }
                }

                // 筒が体の繭より手前なら筒を描く（筒の中に入った体の繭は隠れ、筒から出た所だけ体の繭が見える）。
                // 床・天井のテクスチャより手前の筒も筒が勝つ。筒が透明な所（隙間・ほつれ）は、奥の体の繭や床を描く
                if (girthFront && (!shellHit || zGirth < zHit))
                {
                    fixed4 gc = SC_GirthColor(_WorldSpaceCameraPos + rayPerZ * zGirth, girA, girB, colX, colY, colZ);
                    if (gc.a > 0.001) return gc;
                }

                if (!shellHit) discard;

                // 巻きの境界（単独は自分の円筒、代表は仲間の円筒の和）でほつれさせる。
                // 帯はグループ共通の巻き座標なので、繭をまたいで同じ向きに走る
                float sdm = grouped ? groupSdm
                          : max((length(localPos.xz) - limR) * sxz, (abs(localPos.y) - limH) * sy);
                return SC_FinishGlueCocoon(localPos, worldPos, colX, colY,
                                           sdm - (grouped ? _ProjectRange : 0.0) - T, grouped);
            }
            ENDCG
        }

        // ================= Pass 3: ミラー専用（体表 glue・ハードウェアZで正しく遮蔽） =================
        Pass
        {
            // ForwardBase タグ: Pass 2 と同じくメインライト・環境光のバインドに必要
            Tags { "LightMode" = "ForwardBase" }

            ZWrite Off
            ZTest  LEqual
            Cull   Back
            Blend  SrcAlpha OneMinusSrcAlpha
            // ジャック（bit128）と手前の蜘蛛糸の芯（bit64）の画素には描かない（Pass 2 と同じ Ref / ReadMask 設定）
            Stencil
            {
                Ref      [_GlueStencilRef]
                ReadMask [_GlueStencilReadMask]
                Comp     Equal
            }

            CGPROGRAM
            #pragma vertex   vertGlueMirror
            #pragma fragment fragMirror
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 表面の模様（_SurfaceStyle = 1 で蜘蛛の巣ドレープ。インスペクタが揃える）

            fixed4 fragMirror(v2f_d i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                // ミラーは vertGlueMirror で限定。既知の制限: _VisionJackInMirror=1 発火中は
                // 鏡内で壁越し体表の glue は描かれない（既定 0 では発生しない）。
                // ミラーの斜交投影は LinearEyeDepth 不可のため SC_EyeDepthOblique で復元し、ZTest LEqual で遮蔽する。
                float2 screenUV = i.screenPos.xy / max(i.screenPos.w, 1e-5);
                float2 duv = SC_DEPTH_UV(screenUV);
                float rawDepth = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_CameraDepthTexture, duv).r;
                bool hasDepth = SC_HasDepth(rawDepth);

                float3 rayPerZ = SC_RayPerZ(i.worldDir);

                // 太さをそろえた繭（筒）。Pass 2 と同じ
                float3 girA, girB, girEyeA, girEyeB;
                float  girR;
                float  zGirth = 1e6;
                [branch] if (SC_GirthCapsule(girA, girB, girR, girEyeA, girEyeB)) zGirth = SC_GirthDepth(rayPerZ, girA, girB, girR, girEyeA, girEyeB);
                if (!hasDepth && zGirth > 1e5) discard;   // 投影先の表面も筒も無ければ描かない

                // 円筒＋許容距離の中の表面のみ glue（床・天井ゾーンは除外）
                float3 colX, colY, colZ;
                float  sxz, sy, limR, limH;
                SC_FitLimits(colX, colY, colZ, sxz, sy, limR, limH);

                // 筒が見えている面より手前なら筒を描く（鏡の中の体の繭には厚みが無いので、見えている面と比べるだけでよい）
                // 筒が透明な所（隙間・ほつれ）は、奥の体の繭を描く
                float  eyeZ = hasDepth ? SC_EyeDepthOblique(screenUV, rawDepth) : 1e6;
                if (zGirth < eyeZ)
                {
                    fixed4 gc = SC_GirthColor(_WorldSpaceCameraPos + rayPerZ * zGirth, girA, girB, colX, colY, colZ);
                    if (gc.a > 0.001) return gc;
                    if (!hasDepth) discard;
                }

                float3 wp = _WorldSpaceCameraPos + rayPerZ * eyeZ;
                float3 gl = mul(unity_WorldToObject, float4(wp, 1.0)).xyz;

                // 円柱（代表は仲間の円筒の和）の外は描かない。床判定（深度 4 タップ）より安いので先に調べる
                // （どれも discard するだけの条件なので、順番を入れ替えても結果は同じ）
                float  sdmM;
                float3 ownerCM  = float3(unity_ObjectToWorld._m03, unity_ObjectToWorld._m13, unity_ObjectToWorld._m23);
                float3 ownerAxM = colY / max(sy, 1e-6);
                if (SCG_Lead())
                {
                    // Pass 2 と同じ「仲間の円筒の和」の中だけを巻く
                    if (any(abs(gl) > SCG_BoxHalf())) discard;
                    sdmM = SCG_GroupSDAndAxis(wp, ownerCM, ownerAxM);
                    if (sdmM > _ProjectRange) discard;
                    sdmM -= _ProjectRange;
                }
                else
                {
                    if (abs(gl.y) > limH) discard;
                    if (length(gl.xz) > limR) discard;
                    sdmM = max((length(gl.xz) - limR) * sxz, (abs(gl.y) - limH) * sy);
                }
                // 印の上は本人の体なので、水平面も巻く
                [branch] if (_GlueStencilRef < 0.5)
                {
                    if (SC_IsHorizontalSurface(screenUV, rawDepth)) discard;   // 床・天井は描かない
                }
                if (!SC_WrapFacingOKAt(screenUV, rawDepth, wp, ownerCM, ownerAxM)) discard;   // 入り込んだ別の部位は巻かない
                return SC_FinishGlueCocoon(gl, wp, colX, colY, sdmM, SCG_Lead());
            }
            ENDCG
        }

        // Group volume: a world-space axis-derived shell, including empty-background
        // silhouette pixels. Actual displaced depth handles walls and mirrors.
        // 視界ジャック（Pass 0/1）と同じく、深度パスと色パスに分ける。
        //   GROUP_SHELL_DEPTH: 色は塗らず、濃い所（不透明度 SCG_SHELL_DEPTH_ALPHA 以上）だけ深度を書く
        //   GROUP_SHELL      : 深度は書かずに塗る。薄い所は奥の巣や糸を隠さない
        // ※ まとめ繭の形を探す計算（レイマーチ）を両パスで 1 回ずつ行うので、そのぶん重くなる。
        Pass
        {
            Name "GROUP_SHELL_DEPTH"
            Tags { "LightMode" = "ForwardBase" }
            ColorMask 0
            ZWrite On
            ZTest LEqual
            Cull Front
            // ステンシルは色パスと同じ（ジャックの画素だけ避ける）
            Stencil { Ref [_StencilRef] ReadMask [_StencilRef] Comp NotEqual }
            CGPROGRAM
            #pragma vertex vertGroupShell
            #pragma fragment fragGroupShellDepth
            #pragma target 3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 色パスと同じ模様で不透明度を求める（インスペクタが揃える）
            fixed4 fragGroupShellDepth(v2f_d i, out float depth : SV_Depth) : SV_Target
            {
                SCS_SeamlessPass = true;   // 部位の繭は継ぎ目の無いらせんで巻ける（_SheetSeamBlend。CGINC/SpiderCocoon_Sheet.cginc）
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
                // i.pos.xy = SV_Position（画素の中心）。隠れた quad を捨てる判定（SCG_QuadHidden）に使う
                fixed4 col = SCG_ShadeGroupShell(i.screenPos.xy / max(i.screenPos.w, 1e-5), i.worldDir, i.pos.xy, true, depth);
                clip(col.a - SCG_SHELL_DEPTH_ALPHA);
                return 0;
            }
            ENDCG
        }

        Pass
        {
            Name "GROUP_SHELL"
            Tags { "LightMode" = "ForwardBase" }
            // 深度は GROUP_SHELL_DEPTH が濃い所だけ書いた。同じ深度を出すので LEqual で通る
            ZWrite Off
            ZTest LEqual
            Cull Front
            Blend SrcAlpha OneMinusSrcAlpha
            // ジャックの画素だけ避ける。糸の芯（bit64）は避けない: まとめ繭は実深度で ZTest するので
            // 手前の糸には負け、奥の糸（先に描画済み）には半透明で重なって透かす
            Stencil { Ref [_StencilRef] ReadMask [_StencilRef] Comp NotEqual }
            CGPROGRAM
            #pragma vertex vertGroupShell
            #pragma fragment fragGroupShell
            #pragma target 3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 表面の模様（_SurfaceStyle = 1 で蜘蛛の巣ドレープ。インスペクタが揃える）
            fixed4 fragGroupShell(v2f_d i, out float depth : SV_Depth) : SV_Target
            {
                SCS_SeamlessPass = true;   // 部位の繭は継ぎ目の無いらせんで巻ける（_SheetSeamBlend。CGINC/SpiderCocoon_Sheet.cginc）
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
                // i.pos.xy = SV_Position（画素の中心）。隠れた quad を捨てる判定（SCG_QuadHidden）に使う
                return SCG_ShadeGroupShell(i.screenPos.xy / max(i.screenPos.w, 1e-5), i.worldDir, i.pos.xy, false, depth);
            }
            ENDCG
        }

        // Pass 6: 繭プロジェクター併用時（_GlueStencilRef 32）に目印外の画素へ筒を描く。
        // 深度比較で遮蔽判定し、通常・ミラー両対応（SC_EyeDepthOblique）。非併用時は頂点縮退。
        Pass
        {
            Name "EVEN_GIRTH"
            Tags { "LightMode" = "ForwardBase" }
            ZWrite Off
            ZTest  Always
            Cull   Front
            Blend  SrcAlpha OneMinusSrcAlpha
            Stencil
            {
                Ref      0
                ReadMask [_GlueStencilReadMask]
                Comp     Equal
            }
            CGPROGRAM
            #pragma vertex   vertGirth
            #pragma fragment fragGirth
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma shader_feature_local SC_SURFACE_NET   // 表面の模様（_SurfaceStyle = 1 で蜘蛛の巣ドレープ。インスペクタが揃える）
            fixed4 fragGirth(v2f_d i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                float3 girA, girB, girEyeA, girEyeB;
                float  girR;
                if (!SC_GirthCapsule(girA, girB, girR, girEyeA, girEyeB)) discard;
                float3 rayPerZ = SC_RayPerZ(i.worldDir);
                float  zGirth  = SC_GirthDepth(rayPerZ, girA, girB, girR, girEyeA, girEyeB);
                if (zGirth > 1e5) discard;

                // 筒より手前に物（柱・他の人・床）が見えていれば描かない
                float2 screenUV = i.screenPos.xy / max(i.screenPos.w, 1e-5);
                float  rawDepth = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_CameraDepthTexture, SC_DEPTH_UV(screenUV)).r;
                bool hasDepth = SC_HasDepth(rawDepth);
                if (hasDepth && SC_EyeDepthOblique(screenUV, rawDepth) <= zGirth) discard;

                float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
                float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
                float3 colZ = float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22);
                return SC_ShadeGirthAt(_WorldSpaceCameraPos + rayPerZ * zGirth, girA, girB, colX, colY, colZ);
            }
            ENDCG
        }
    }

    Fallback Off
    CustomEditor "SpiderCocoonShaderGUI"
}
