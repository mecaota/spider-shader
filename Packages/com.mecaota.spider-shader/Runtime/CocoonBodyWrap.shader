// =============================================================================
// CocoonBodyWrap.shader — 体の輪郭に沿う袋繭シェーダー (VRChat / Unity 6000.0 / Built-in RP)
//
//  用途: Udon（SpiderCocoonBodyWrapDriver / SpiderCocoonBoneBundleDriver）が MPB で渡す
//        ボーン座標から筒メッシュを変形し、体・束ねた手足の輪郭に沿う繭を描画。
//  座標規約: 標準体格メートル基準のオブジェクト空間。質感 21 項目は SpiderSilk から継承。
//  モード（_WrapMode: TS_FAR / TS_BUNDLE）: 0 = Body Wrap、1 = Body Wrap Far、2 = Bone Bundle。
//  パス構成（Queue: Transparent+5, DisableBatching: True）:
//    Pass 0 FORWARD : ステンシル比較付きの本体描画（SpiderCocoon_BodyWrap.cginc / _Goo.cginc）
//  前提: 深度テクスチャ不要。DisableBatching 必須、Batching Static・GPU Instancing は OFF 運用。
// =============================================================================
Shader "mecaota/CocoonBodyWrap"
{
    Properties
    {
        // ※ 質感（Look）21 個は SpiderSilk.shader と名前・型・範囲・既定値を完全一致させる。
        // ※ ShaderLab の属性引数は ASCII のみ。
        [Header(Wrap Mode)]
        [Enum(Body Wrap,0,Body Wrap Far,1,Bone Bundle,2)] _WrapMode ("袋繭モード (Wrap Mode)", Float) = 0

        [Header(Thread Design)]
        _ThreadThickness    ("糸の太さ (Thickness)", Range(0.01, 1.0))     = 0.35
        _ThreadJitter       ("太さの乱雑性 (Thickness Jitter)", Range(0, 1))= 0.3
        _ThreadFuzz         ("幅の揺らぎ (Fuzz Amount)", Range(0, 1))       = 0.2
        _ThreadFuzzScale    ("揺らぎの細かさ (Fuzz Scale)", Float)          = 8.0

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

        [Header(Goo Shape)]
        _GooAmount          ("粘液感 0で乾いた糸 (Goo Amount)", Range(0, 1))       = 1
        _GooThick           ("粘液の太さ倍率 (Goo Thickness)", Range(0.5, 4))      = 1.6
        _GooBeads           ("糊の玉の大きさ (Glue Beads)", Range(0, 1))           = 0.15
        _GooBeadFreq        ("糊の玉の細かさ 糸方向UV毎 (Bead Freq)", Float)        = 14
        _GooFlat            ("帯の平たさ (Ribbon Flatness)", Range(0, 0.95))      = 0.45
        _GooFiberMix        ("帯の中の筋の濃さ (Fiber Lines)", Range(0, 1))         = 0.5
        _GooFiberLines      ("帯1本あたりの筋の本数 (Lines Per Ribbon)", Range(1, 8)) = 4
        _GooOverlapShadow   ("重なりの影 (Overlap Shadow)", Range(0, 1))           = 0.6
        _GooWebFill         ("隣の糸との間の膜 (Membrane Fill)", Range(0, 1))       = 0.5
        _GooWebScale        ("膜のまだらの細かさ UV毎 (Membrane Noise)", Float)     = 6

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

        [Header(Winding Animation)]
        [ToggleUI] _WindEnable ("巻きアニメ有効 (Winding Animation)", Float) = 0
        _WindProgress       ("巻きの進み具合 (Winding Progress)", Range(0, 1)) = 1

        [Header(Render State)]
        [IntRange] _GlueStencilRef      ("glue を描く画素のステンシル値 0=従来 32=繭プロジェクター (Glue Stencil Ref)", Range(0, 255)) = 0
        [IntRange] _GlueStencilReadMask ("glue のステンシル比較ビット 208=ジャック+糸+蜘蛛の体 240=+受け手 (Glue Stencil ReadMask)", Range(0, 255)) = 208

        // エディタ専用: 質感の継承元（蜘蛛糸マテリアル）の目印。描画には使わない（HLSL では宣言しない）。
        [HideInInspector] _SilkLookLink ("Silk Look Link (editor only)", Vector) = (0, 0, 0, 0)
    }

    SubShader
    {
        // オブジェクト空間からの頂点変形を使うため DisableBatching が必須。
        Tags
        {
            "Queue"           = "Transparent+5"
            "RenderType"      = "Transparent"
            "IgnoreProjector" = "True"
            "DisableBatching" = "True"
        }

        Pass
        {
            Name "FORWARD"
            Tags { "LightMode" = "ForwardBase" }

            Cull   Back
            ZWrite Off
            Blend  SrcAlpha OneMinusSrcAlpha
            Stencil
            {
                Ref      [_GlueStencilRef]
                ReadMask [_GlueStencilReadMask]
                Comp     Equal
            }

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment frag
            #pragma target   3.5
            #pragma multi_compile_instancing
            #pragma multi_compile_local _ TS_FAR TS_BUNDLE

            #ifdef TS_FAR
                #define TS_NORMAL_FORWARD
            #endif

            #include "CGINC/SpiderCocoon_Core.cginc"
            #include "CGINC/SpiderCocoon_BodyWrap.cginc"

            struct appdata_bw
            {
                float4 vertex : POSITION;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f_bw
            {
                float4 pos    : SV_POSITION;
                float3 local  : TEXCOORD0;
                float3 world  : TEXCOORD1;
                float3 normal : TEXCOORD2;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            v2f_bw vert(appdata_bw v)
            {
                v2f_bw o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f_bw, o);
                UNITY_TRANSFER_INSTANCE_ID(v, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

                float3 pos;
                #ifdef TS_BUNDLE
                    TS_BundleHullVertex(v.vertex.xyz, pos, o.normal);
                    o.local = v.vertex.xyz;
                #else
                    TS_WrapMapped(v.vertex.y, v.vertex.xz, pos, o.normal, o.local);
                #endif

                o.pos   = UnityObjectToClipPos(float4(pos, 1.0));
                o.world = mul(unity_ObjectToWorld, float4(pos, 1.0)).xyz;
                return o;
            }

            fixed4 frag(v2f_bw i) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);

                float3 N   = normalize(i.normal);
                float3 V   = normalize(_WorldSpaceCameraPos - i.world);
                float3 key = UnityObjectToWorldDir(float3(-0.75, 0.66, 0.0));

                #ifdef TS_BUNDLE
                    return TS_BundleShade(i.local, i.world, N, V, key);
                #else
                    fixed4 silk = SC_ShadeCocoonAt(i.local, i.world, N);
                    silk.rgb = SC_BodyWrapShade(silk.rgb, N, V, key);
                    return silk;
                #endif
            }
            ENDCG
        }
    }

    Fallback Off
    CustomEditor "SpiderCocoonShaderGUI"
}
