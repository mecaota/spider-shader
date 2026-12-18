#ifndef SPIDERGOO_SHADING_INCLUDED
#define SPIDERGOO_SHADING_INCLUDED

// ---------------------------------------------------------------------------
// SpiderGoo_Shading.cginc
// 粘液シェーディング共通実装（`CocoonProjector` を除く全 8 シェーダーおよび焼き込み用）。
//
// 呼び出し側が生成した符号付き距離場 d（負=粘液内側）を受け取り、丸断面法線・陰影・仕上げを担当:
//   1. STG_GooProfile   : 輪郭深さ q から丸断面の法線 Nt を構築
//   2. STG_GooBaseColor : トゥーン陰影（明部/影部）＋シーン光
//   3. STG_GooFinish*   : リム・ハイライト筋・輪郭線・透過・AA
//
// 前提 include: SpiderCocoon_Noise → Common → Thread → Lighting
// ---------------------------------------------------------------------------

// 質感 21 項目（_GooAmount 等）は全 8 シェーダー共通。宣言は SpiderSilk_Look.cginc に集約（ガードで重複防止）。
#include "SpiderSilk_Look.cginc"

// 2D -> 2D 決定論的ハッシュ [0, 1)
float2 STG_Hash22(float2 p)
{
    float3 p3 = frac(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return frac((p3.xx + p3.yz) * p3.zy);
}

// 2D バリューノイズ [0, 1)
float STG_ValueNoise2(float2 p)
{
    float2 i = floor(p);
    float2 f = p - i;
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = STG_Hash22(i).x;
    float b = STG_Hash22(i + float2(1.0, 0.0)).x;
    float c = STG_Hash22(i + float2(0.0, 1.0)).x;
    float d = STG_Hash22(i + float2(1.0, 1.0)).x;
    return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
}

// 周期指定可能な 2D バリューノイズ [0, 1)（period > 0.5 の軸を整数格子で巡回しシーム連続化）
float STG_ValueNoise2Wrap(float2 p, float2 period)
{
    float2 i  = floor(p);
    float2 f  = p - i;
    float2 u  = f * f * (3.0 - 2.0 * f);
    float2 i1 = i + 1.0;
    if (period.x > 0.5) { i.x -= period.x * floor(i.x / period.x); i1.x -= period.x * floor(i1.x / period.x); }
    if (period.y > 0.5) { i.y -= period.y * floor(i.y / period.y); i1.y -= period.y * floor(i1.y / period.y); }
    float a = STG_Hash22(i).x;
    float b = STG_Hash22(float2(i1.x, i.y)).x;
    float c = STG_Hash22(float2(i.x, i1.y)).x;
    float d = STG_Hash22(i1).x;
    return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
}

// 多項式 smooth-min（Inigo Quilez 式）。k 以内で丸く融合させ粘液の膜を形成。出力 h は a 側重み。
// 片側が巨大 sentinel（1e6 等）のとき lerp(b, a, h) では桁落ちで小さい値が潰れるため、min(a,b) からの減算式を使用。
float STG_SMin(float a, float b, float k, out float h)
{
    k = max(k, 1e-5);
    h = saturate(0.5 + 0.5 * (b - a) / k);
    float m = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - m * m * k * 0.25;
}

// ワールド空間ライト方向（無光環境での _WorldSpaceLightPos0 == 0 による normalize NaN 回避）
float3 STG_GooLightDir()
{
    return (dot(_WorldSpaceLightPos0.xyz, _WorldSpaceLightPos0.xyz) > 1e-6)
         ? normalize(_WorldSpaceLightPos0.xyz) : float3(0.0, 1.0, 0.0);
}

struct STG_GooSurface
{
    float  q;      // 断面を横切る位置（0=束の中心, 1=輪郭）
    float  core;   // 断面の厚み（中心 1, 輪郭 0）
    float3 outW;   // 輪郭の外向き（ワールド）
    float3 Nt;     // 丸い断面の法線（ワールド）
};

// 丸断面プロファイル構築。
//   d    : 符号付き距離（負=内側）  r : 束の半径（d と同単位）
//   g    : 輪郭外向き方向（T/B 平面内、正規化済み）
//   N    : 面法線（視線側）          T, B : ワールド接線基底
STG_GooSurface STG_GooProfile(float d, float r, float2 g, float3 N, float3 T, float3 B)
{
    STG_GooSurface s;
    s.q    = saturate(1.0 + d / max(r, 1e-4));
    s.core = sqrt(saturate(1.0 - s.q * s.q));
    s.outW = normalize(T * g.x + B * g.y);
    s.Nt   = normalize(N * s.core + s.outW * s.q);
    return s;
}

// 輪郭外向きをワールドベクトルで直接指定する版（層ごとに糸向きが異なる場合用）
STG_GooSurface STG_GooProfileW(float d, float r, float3 outW, float3 N)
{
    STG_GooSurface s;
    s.q    = saturate(1.0 + d / max(r, 1e-4));
    s.core = sqrt(saturate(1.0 - s.q * s.q));
    s.outW = outW;
    s.Nt   = normalize(N * s.core + s.outW * s.q);
    return s;
}

// トゥーン陰影（_ToonSteps=1 で 2 階調）
float3 STG_GooBaseColor(STG_GooSurface s, float3 N, float3 L)
{
    float  toon = SC_ToonRamp(dot(s.Nt, L) * 0.5 + 0.5 - _GooShade, _ToonSteps, _ToonSmooth);
    float3 col  = lerp(_GooShadowColor.rgb, _GooColor.rgb, toon);
    // _LightInfluence=0 で完全発光、1 でシーン光・環境光（1.0 基準の乗算で白飛びを抑制）
    float3 ambient = ShadeSH9(float4(N, 1.0)) + _AmbientBoost;
    float3 lit     = clamp(_LightColor0.rgb * toon + ambient, 0.25, 1.35);
    return col * lerp(float3(1.0, 1.0, 1.0), lit, _LightInfluence);
}

// 粘液仕上げ（リム・ハイライト・輪郭線・透過・AA）。戻り値は straight alpha。
// ループ内評価や事前ベイク読取（Cocoon / CocoonDecal / SpiderSilkNet 等）向けに AA 幅を引数で渡す版。
//   col        : STG_GooBaseColor の結果
//   extraAlpha : 追加不透明度（内部繊維など、不要時は 0）
//   d          : 距離場（AA 用）
//   glossNoise : ハイライト途切れ用ノイズ [0, 1]
//   detail     : 細糸での輪郭線・ハイライト減衰 [0, 1]
//   aaD / aaQ  : d / q の 1px あたり変化量
//   wet        : 濡れ度 [0, 1]（部位ごとに粘液感が異なる SpiderWeb 向け）
//   alphaOnly  : true で不透明度のみ算出（深度パス向け RGB 省略）
fixed4 STG_GooFinishAAWetEx(float3 col, float extraAlpha, STG_GooSurface s, float d,
                            float3 N, float3 V, float3 L, float glossNoise, float detail,
                            float aaD, float aaQ, float wet, bool alphaOnly)
{
    wet = saturate(wet);

    // ---- ハイライトの筋（不透明度にも寄与するため alphaOnly でも算出） ----
    // ハーフベクトル H の断面投影から反射ピークを算出し、_GooGlossOffset で光源側へ寄せる。
    // 横光時に筋が縁の輪郭線内へ沈むのを防ぐため断面内側 55% へ圧縮。
    float3 H     = normalize(L + V);
    float  hN    = dot(H, N);
    float  hA    = dot(H, s.outW);
    float  peak  = hA / max(length(float2(hN, hA)), 1e-4);          // 外向き側の位置 -1..1
    float  lsd   = dot(L, s.outW);
    float  gw    = _GooGlossWidth;
    peak = clamp(peak + _GooGlossOffset * lsd, -1.0, 1.0) * 0.55;
    float  aaq   = aaQ + 1e-4;
    float  gloss = 1.0 - smoothstep(gw - aaq, gw + aaq, abs(s.q - peak));
    gloss *= smoothstep(_GooGlossBreak - 0.1, _GooGlossBreak + 0.1, glossNoise * 1.1);
    gloss *= _GooGloss * _GooGlossColor.a * detail * wet;

    // ---- 輪郭線（不透明度にも効くため alphaOnly でも算出） ----
    float ol = smoothstep(1.0 - _GooOutline - aaq, 1.0 - _GooOutline + aaq, s.q)
             * step(1e-4, _GooOutline) * detail;

    if (!alphaOnly)
    {
        // ---- リム（濡れた縁のツヤ。共通リム設定を断面法線で評価）----
        col += SC_RimLight(s.Nt, V);
        col = lerp(col, _GooGlossColor.rgb, saturate(gloss));
        col = lerp(col, _GooOutlineColor.rgb, ol * _GooOutlineColor.a);
    }

    // ---- 不透明度 ----
    // 中心（core 大）ほど透過し縁ほど濃くする粘液表現。ハイライト・輪郭部は不透明寄り
    float a = _GooOpacity * (1.0 - _GooClarity * wet * s.core);
    a = max(a, saturate(gloss) * _GooOpacity);
    a = lerp(a, max(a, _GooOutlineColor.a * _GooOpacity), ol);
    a = max(a, extraAlpha * _GooOpacity);

    // 輪郭のアンチエイリアス（1px 程度ぼかす）
    float aa = aaD + 1e-5;
    a *= 1.0 - smoothstep(-aa, aa, d);

    return fixed4(col, a);
}

fixed4 STG_GooFinishAAWet(float3 col, float extraAlpha, STG_GooSurface s, float d,
                          float3 N, float3 V, float3 L, float glossNoise, float detail,
                          float aaD, float aaQ, float wet)
{
    return STG_GooFinishAAWetEx(col, extraAlpha, s, d, N, V, L, glossNoise, detail,
                                aaD, aaQ, wet, false);
}

// STG_GooFinishAAWet が返し得る不透明度の上限値（深度パス・早期棄却用）。
//   alpha = _GooOpacity * (1 - _GooClarity * wet * core) とツヤ・輪郭・extraMax の max から上界を算出。
//   extraMax: 呼び出し側が渡す extraAlpha の上限（未使用時は 0）
float STG_GooAlphaCeiling(float extraMax)
{
    return abs(_GooOpacity) * max(max(1.0, abs(1.0 - _GooClarity)),
                                  max(abs(_GooOutlineColor.a), abs(extraMax)));
}

// 濡れ度に _GooAmount を用いる標準版
fixed4 STG_GooFinishAA(float3 col, float extraAlpha, STG_GooSurface s, float d,
                       float3 N, float3 V, float3 L, float glossNoise, float detail,
                       float aaD, float aaQ)
{
    return STG_GooFinishAAWet(col, extraAlpha, s, d, N, V, L, glossNoise, detail,
                              aaD, aaQ, _GooAmount);
}

// fwidth で AA 幅を算出する版（濡れ度指定あり、ループ外距離場向け）
fixed4 STG_GooFinishWet(float3 col, float extraAlpha, STG_GooSurface s, float d,
                        float3 N, float3 V, float3 L, float glossNoise, float detail,
                        float aaMax, float wet)
{
    return STG_GooFinishAAWet(col, extraAlpha, s, d, N, V, L, glossNoise, detail,
                              min(fwidth(d) * 0.6, aaMax), fwidth(s.q), wet);
}

// fwidth で AA 幅を算出する版（ループ外距離場向け。aaMax で不連続境界の fwidth 暴走滲みを抑制）
fixed4 STG_GooFinish(float3 col, float extraAlpha, STG_GooSurface s, float d,
                     float3 N, float3 V, float3 L, float glossNoise, float detail,
                     float aaMax)
{
    return STG_GooFinishAA(col, extraAlpha, s, d, N, V, L, glossNoise, detail,
                           min(fwidth(d) * 0.6, aaMax), fwidth(s.q));
}

#endif // SPIDERGOO_SHADING_INCLUDED
