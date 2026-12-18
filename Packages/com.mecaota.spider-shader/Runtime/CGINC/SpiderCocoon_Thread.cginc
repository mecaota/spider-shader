#ifndef SPIDERCOCOON_THREAD_INCLUDED
#define SPIDERCOCOON_THREAD_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Thread.cginc
// 円柱上の平行糸レイヤーを 1 層分手続き的に評価する。
//
// 座標前提（円柱メッシュ）:
//   uv.x = 軸方向（高さ、シームなし）
//   uv.y = 円周方向（0/1 がシーム）
// 糸位相 t = uv.x * cx + uv.y * cy（整数位置が糸中心、半整数付近が隙間）:
//   cy : 円周方向の巻き本数（シーム連続性のため整数）
//   cx : 軸方向のシアー = tan(角度)（uv.x はシームなしのため任意の連続値可）
// 出力: alpha（隙間=0, 中心=1）, outSigned（糸横断位置 [-1, +1]）, outRim（縁ほど 1）
// ---------------------------------------------------------------------------

// 太さ乱雑性入力のゲイン（微小スライダー値でもコントラストを確保）
#define SC_JITTER_GAIN 2.5
#define SC_FUZZ_GAIN   2.5

// 糸の太さ倍率（個体差 Jitter × 長さ方向うねり Fuzz）。
// SC_EvalFiberEx（平行糸）・SpiderCocoon_Goo（帯）・SpiderWeb_Core（放射/リング糸）で共用。
//   idxMod    : 糸インデックス（ラップ座標系では巡回済みの値を渡す）
//   seed      : 乱数系列オフセット
//   fuzzCoord : 糸に沿った座標
float SC_ThreadWidthMul(float idxMod, float seed, float fuzzCoord)
{
    float jit   = SC_Hash11Signed(idxMod + seed);
    float fuzzN = SC_ValueNoise1(fuzzCoord * _ThreadFuzzScale + (idxMod + seed) * 7.0); // 0..1
    return (1.0 + _ThreadJitter * SC_JITTER_GAIN * jit)
         * (1.0 + _ThreadFuzz   * SC_FUZZ_GAIN   * (fuzzN * 2.0 - 1.0));
}

// fuzzCoord  : 糸に沿った座標（ラップ座標系ではシームで折り返した値を渡し太さ段差を防ぐ）
// wrapPeriod : ハッシュ巡回周期（ラップ軸の係数: メッシュ版=cy、円筒版=|cx|、閉リング cx=0 は大周期で素通し）
float SC_EvalFiberEx(float2 uv, float cx, float cy, float2 posOffset,
                     float seed, float thickMul, float2 aaUV, float fuzzCoord,
                     float wrapPeriod,
                     out float outSigned, out float outRim)
{
    float2 p = uv + posOffset;                 // レイヤー位置オフセット

    // 糸の位相。cy（uv.y 係数）が整数の限り uv.y の 0/1 境界は連続（シームレス）。
    float t   = p.x * cx + p.y * cy;
    float idx = round(t);                      // 最近接の糸インデックス
    float s   = t - idx;                       // 符号付き距離 -0.5..+0.5
    float dt  = abs(s);

    // 太さ（t 空間での半幅）。周期は常に 1 なので _ThreadThickness=糸間隔に対する割合。
    float hw = _ThreadThickness * 0.5 * thickMul;

    // 円周シーム跨ぎでも連続するよう wrapPeriod で巡回。
    // HLSL の fmod は負数で負値を返し巡回が壊れるためフロア剰余を使用（例: -1 mod 24 = 23）。
    float period = max(abs(wrapPeriod), 1.0);
    float idxMod = idx - period * floor(idx / period);
    hw = max(hw * SC_ThreadWidthMul(idxMod, seed, fuzzCoord), 1e-4);

    // 解析的 AA 幅（動的ループ内の fwidth 回避のため aaUV は呼び出し側で事前算出）。
    // UV シーム（1→0 ジャンプ）での fwidth 暴走による縦線滲みを防ぐため hw で上限クランプ。
    float aa = (abs(cx) * aaUV.x + abs(cy) * aaUV.y) + 1e-5;
    aa = min(aa, hw);

    float alpha = 1.0 - smoothstep(hw - aa, hw + aa, dt);

    outSigned = clamp(s / hw, -1.0, 1.0);
    outRim    = saturate(dt / hw);
    return alpha;
}

#endif // SPIDERCOCOON_THREAD_INCLUDED
