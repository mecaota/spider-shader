// =============================================================================
// CocoonMesh.shader — 通常メッシュ向けの繭シェーダー (VRChat / Unity 6000.0 / Built-in RP)
//
//  用途: MeshRenderer の表面そのものにオブジェクト空間で粘液の帯・巻きアニメを描画。
//  座標規約: オブジェクト空間 Y×_AxisScale でデカール箱ローカル（y ∈ [-0.5, 0.5]）へ整合。
//            上下の平らなふた面は描画しない。質感 21 項目は SpiderSilk から継承。
//  パス構成（Queue: Transparent, DisableBatching: True）:
//    Pass 0 FORWARD_INNER : 筒の内壁（Cull Front）を内向き法線・逆層順で先に描画
//    Pass 1 FORWARD       : 筒の外側（Cull Back）を後から描画
//  前提: 深度テクスチャ不要。Batching Static OFF 必須（DisableBatching 指定済み）。
// =============================================================================
Shader "mecaota/CocoonMesh"
{
    Properties
    {
        // 0.5 = 標準 Cylinder/Capsule（半高 1）、1.0 = 単位箱（y ∈ [-0.5, 0.5]）内のメッシュ
        [Header(Mesh Mapping)]
        _AxisScale          ("軸スケール 0.5=標準Cylinder 1=単位箱 (Axis Scale)", Float) = 0.5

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

        // エディタ専用: 質感の継承元（蜘蛛糸マテリアル）の目印。描画には使わない（HLSL では宣言しない）。
        [HideInInspector] _SilkLookLink ("Silk Look Link (editor only)", Vector) = (0, 0, 0, 0)
    }

    SubShader
    {
        Tags
        {
            "Queue"           = "Transparent"
            "RenderType"      = "Transparent"
            "DisableBatching" = "True"
            "IgnoreProjector" = "True"
        }

        CGINCLUDE
            #include "CGINC/SpiderCocoon_Core.cginc"

            float _AxisScale;

            struct appdata_cm
            {
                float4 vertex : POSITION;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f_cm
            {
                float4 pos      : SV_POSITION;
                float3 localPos : TEXCOORD0;
                float3 worldPos : TEXCOORD1;
                float3 objPos   : TEXCOORD2;
                UNITY_VERTEX_INPUT_INSTANCE_ID
                UNITY_VERTEX_OUTPUT_STEREO
            };

            v2f_cm vert(appdata_cm v)
            {
                v2f_cm o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f_cm, o);
                UNITY_TRANSFER_INSTANCE_ID(v, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

                o.pos      = UnityObjectToClipPos(v.vertex);
                // デカールの箱ローカル規約（y ∈ [-0.5, 0.5], 半径 0.5）へ合わせる
                o.localPos = v.vertex.xyz * float3(1.0, _AxisScale, 1.0);
                o.worldPos = mul(unity_ObjectToWorld, v.vertex).xyz;
                o.objPos   = v.vertex.xyz;
                return o;
            }

            // inner = 1 で筒の内壁(裏面)を描く。陰影は内向きの法線、帯の向きは外側の見た目にそろえる、層は逆の順
            fixed4 ShadeCocoonMesh(v2f_cm i, float inner)
            {
                UNITY_SETUP_INSTANCE_ID(i);
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
                // 円筒マッピングでは上下を向いた平らなふたに帯を描けないので、描かない。
                // _AxisScale を掛ける前の座標で、頂点の法線ではなく面そのものの向きを見る。
                // normalize しないので、真横から見て外積が 0 でも NaN にならない(そのときは描く)
                float3 c = cross(ddy(i.objPos), ddx(i.objPos));
                if (c.y * c.y > 0.9998 * dot(c, c)) discard;

                float  axisScale = max(_AxisScale, 1e-4);
                float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
                // localPos.y に _AxisScale を掛けたぶん軸ベクトルを割り戻し、箱ローカルと一致させる
                float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21) / axisScale;
                float3 colZ = float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22);

                float3 N = SC_CylRadialNormalEx(i.localPos, colX, colY, colZ);
                if (inner > 0.5) return SC_ShadeCocoonInnerAtEx(i.localPos, i.worldPos, N, colX, colY, 1.0);
                return SC_ShadeCocoonAtEx(i.localPos, i.worldPos, N, colX, colY, 1.0);
            }

            fixed4 fragOuter(v2f_cm i) : SV_Target { return ShadeCocoonMesh(i, 0.0); }
            fixed4 fragInner(v2f_cm i) : SV_Target { return ShadeCocoonMesh(i, 1.0); }
        ENDCG

        // 1 パス目: 筒の内壁(裏面)。ふたを描かないので、開いた端から内側が見える。
        // 先に内側、後に外側を描くと、ZWrite Off の半透明でも重なりの順が正しくなる
        Pass
        {
            Name "FORWARD_INNER"
            Tags { "LightMode" = "ForwardBase" }

            Cull   Front
            ZWrite Off
            Blend  SrcAlpha OneMinusSrcAlpha

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment fragInner
            #pragma target   3.5
            #pragma multi_compile_instancing
            ENDCG
        }

        // 2 パス目: 筒の外側(表面)
        Pass
        {
            Name "FORWARD"
            Tags { "LightMode" = "ForwardBase" }

            Cull   Back
            ZWrite Off
            Blend  SrcAlpha OneMinusSrcAlpha

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment fragOuter
            #pragma target   3.5
            #pragma multi_compile_instancing
            ENDCG
        }
    }

    Fallback Off
    CustomEditor "SpiderCocoonShaderGUI"
}
