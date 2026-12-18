// =============================================================================
// SpiderGooSheet_BakeSource.cginc — 蜘蛛の巣ドレープ用粘液シートの焼き込み評価（Editor 専用）
//
// 座標変換:
//   q = uv - 0.5 を _SheetRotation 基底 (dirA, dirB) へ射影し (a, b) を得る。
//   帯座標: x = a * _SheetAlongScale (+ 帯・シード位相), y = frac(b / _SheetBandWidth)。
//   STG_GooField の出力距離は帯幅 = 1 単位のため _SheetBandWidth を乗じて UV 単位へ戻す。
// 仕様変更時は Editor/SpiderGooSheetBaker.cs の GeneratorVersion も更新すること。
// =============================================================================
#ifndef SPIDER_GOO_SHEET_BAKE_SOURCE_INCLUDED
#define SPIDER_GOO_SHEET_BAKE_SOURCE_INCLUDED
#include "UnityCG.cginc"
#include "Lighting.cginc"
#include "../../Runtime/CGINC/SpiderCocoon_Noise.cginc"
#include "../../Runtime/CGINC/SpiderCocoon_Common.cginc"
#include "../../Runtime/CGINC/SpiderCocoon_Thread.cginc"
#include "../../Runtime/CGINC/SpiderCocoon_Lighting.cginc"
#include "../../Runtime/CGINC/SpiderGoo_Shading.cginc"
#include "../../Runtime/CGINC/SpiderThread_Goo.cginc"

float _SheetBandWidth, _SheetRotation, _SheetAlongScale;
float _Seed;

struct SGS_Pattern
{
    float d;             // 負なら粘液の内側（メッシュ UV 単位）
    float radius;        // 断面の半径（同上）
    float2 direction;    // 塗り用の外向き（UV 平面内）
    float spokeness;     // 焼き込み画像の互換用（常に 1。濡れ具合は粘液感そのまま）
    float glossNoise;    // ハイライトの途切れ用
};

SGS_Pattern SGS_Evaluate(float2 uv)
{
    float2 q = uv - 0.5;
    float s, c;
    sincos(radians(_SheetRotation), s, c);
    float2 dirA = float2(c, s);               // 帯に沿った向き
    float2 dirB = float2(-s, c);              // 帯を横切る向き
    float a = dot(q, dirA);
    float b = dot(q, dirB);
    float band = max(_SheetBandWidth, 1e-4);
    float alongMul = max(_SheetAlongScale, 0.05);
    // 帯を幅 band で密に並べ、帯ごとに x 位相をオフセット
    float i = floor(b / band);
    float y = b / band - i;
    float x = a * alongMul + i * 61.7 + _Seed * 7.1;
    float d, r;
    float2 g;
    // 帯内の縦横比: (x 1 あたり 1/alongMul UV) / (y 1 あたり band UV)
    STG_GooField(float2(x, y), 1.0 / (alongMul * band), 0.0, d, g, r);

    SGS_Pattern p;
    p.d = d * band;
    p.radius = max(r * band, 1e-5);
    // 帯座標系の勾配をメッシュ UV 平面へ逆変換
    float2 gg = g.x * dirA + g.y * dirB;
    p.direction = (dot(gg, gg) > 1e-8) ? normalize(gg) : dirB;
    p.spokeness = 1.0;
    p.glossNoise = SC_ValueNoise1(x * _GooBeadFreq * 0.6 + 3.3);
    return p;
}
#endif
