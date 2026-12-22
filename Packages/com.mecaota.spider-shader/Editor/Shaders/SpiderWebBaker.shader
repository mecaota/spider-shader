// =============================================================================
// SpiderWebBaker.shader — 蜘蛛の巣ベイカーシェーダー (Editor 専用 / Hidden)
//
//  用途: Editor/SpiderWebLilToonBaker.cs が mecaota/SpiderWeb の模様をテクスチャへ焼く内部シェーダー。
//  仕組み: SW_BAKE を定義し SpiderWeb_Core.cginc を再利用（視線は面正面、光は _BakeLightDir 固定）。
//          光影響・揺れ・変形は C# 側で 0 に設定し、UV 平面展開（vertBake）で UV2 や 0..1 外の UV も保持。
//  パス構成:
//    Pass 0 BAKE    : sRGB 変換して 8bit RenderTexture へ出力
//    Pass 1 MIPREAD : 指定ミップ段を補間なしで読み出し（被覆率実測用）
// =============================================================================
Shader "Hidden/mecaota/SpiderWebBaker"
{
    SubShader
    {
        Cull Off ZWrite Off ZTest Always Blend Off

        CGINCLUDE
            // 焼き込み用切替（SpiderWeb_Core.cginc で視線・光向きを固定）
            #define SW_BAKE 1
            float4 _BakeLightDir;   // 焼くときの太陽向き（ワールド）
            #define SW_BAKE_LIGHT_DIR normalize(_BakeLightDir.xyz)
            #include "../../Runtime/CGINC/SpiderWeb_Core.cginc"

            // レンダラーの Transform（_BakeTangentSign は鏡写しスケールで -1）
            float4x4 _BakeObjectToWorld;
            float4x4 _BakeWorldToObject;
            float _BakeTangentSign;

            float4 _BakeUVRect;   // xy = UV 最小、zw = 範囲サイズ

            // GL.LoadOrtho 前提で頂点位置を UV へ展開
            web_v2f vertBake(web_appdata v)
            {
                web_v2f o;
                UNITY_INITIALIZE_OUTPUT(web_v2f, o);
                float2 p = (v.uv - _BakeUVRect.xy) / _BakeUVRect.zw;
                o.pos = UnityObjectToClipPos(float3(p, 0.0));
                o.uv = v.uv;
                // 扇形の巣の外周（_FanMeshRim のときだけ UV2.x を使う。巣のシェーダーと同じ）
                o.fanRim = (_FanMeshRim > 0.5) ? v.uv2.x : 0.0;
                // 法線は逆転置でワールド変換
                o.worldPos = mul(_BakeObjectToWorld, float4(v.vertex.xyz, 1.0)).xyz;
                o.worldNormal = normalize(mul(v.normal, (float3x3)_BakeWorldToObject));
                o.worldTangent = float4(normalize(mul((float3x3)_BakeObjectToWorld, v.tangent.xyz)), v.tangent.w * _BakeTangentSign);
                return o;
            }

            float4 fragBake(web_v2f i) : SV_Target
            {
                // 表向き固定。糸の無い画素は fragCore が discard
                fixed4 c = fragCore(i, 1.0, false);
                float3 rgb = saturate(c.rgb);
                // 8bit sRGB（PNG）出力向けにガンマ変換
                return float4(LinearToGammaSpaceExact(rgb.r), LinearToGammaSpaceExact(rgb.g),
                              LinearToGammaSpaceExact(rgb.b), saturate(c.a));
            }

            // Pass 1: ミップ段読み出し（出力画素中心 = テクセル中心のため補間なし）
            sampler2D _MainTex;
            float _BakeReadLod;
            float4 fragMipRead(v2f_img i) : SV_Target
            {
                return tex2Dlod(_MainTex, float4(i.uv, 0.0, _BakeReadLod));
            }
        ENDCG

        Pass
        {
            Name "BAKE"
            CGPROGRAM
            #pragma target 3.5
            #pragma vertex vertBake
            #pragma fragment fragBake
            ENDCG
        }

        Pass
        {
            Name "MIPREAD"
            CGPROGRAM
            #pragma target 3.5
            #pragma vertex vert_img
            #pragma fragment fragMipRead
            ENDCG
        }
    }
    Fallback Off
}
