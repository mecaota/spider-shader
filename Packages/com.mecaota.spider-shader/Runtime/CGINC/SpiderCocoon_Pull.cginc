// =============================================================================
// SpiderCocoon_Pull.cginc — 接触追従の頂点変形（SpiderWeb / Cocoon / SpiderWebDrape 共用）
//
// Udon（SurfaceContactDeformer）が MaterialPropertyBlock で渡す最大 SC_PULL_MAX (16) スロットの
// 捕縛点 _PullAnchors[i].xyz (.w=有効フラグ) → 追従先 _PullTargets[i].xyz 変位に応じ、
// 半径 _PullRadius 内の頂点を距離減衰付きでワールド空間変位させる（重み和正規化で重複牽引を抑制）。
//
// 制約・前提:
//   - 配列 uniform は Properties 非記述（MPB 専用）。Unity 仕様で初回配列長が固定されるため
//     スクリプト側は常に SC_PULL_MAX 要素の配列を渡すこと。
//   - ワールド空間演算のためバッチング非依存。滑らかな変形には細分化メッシュが必要。
// =============================================================================
#ifndef SPIDERCOCOON_PULL_INCLUDED
#define SPIDERCOCOON_PULL_INCLUDED

#define SC_PULL_MAX 16

float  _PullEnable;
float  _PullRadius;
float  _PullFalloff;
float  _PullStrength;
float  _PullMaxStretch;
float  _PullTearFade;
float  _PullCount;
float4 _PullAnchors[SC_PULL_MAX];
float4 _PullTargets[SC_PULL_MAX];

// 有効判定（機能 ON かつ有効スロット数 > 0）
bool SC_PullActive()
{
    return (_PullEnable > 0.5) && (_PullCount > 0.5);
}

// 1 スロット分の重み付き変位（xyz=重み付き変位, w=重み, A.w=スロット有効フラグ）
float4 SC_PullTerm(float3 p, float4 A, float4 T)
{
    float3 delta = T.xyz - A.xyz;                       // 捕縛点 → 手足の現在位置
    float  t = 1.0 - smoothstep(0.0, _PullRadius, distance(p, A.xyz));
    float  w = (t > 0.0) ? _PullStrength * pow(t, _PullFalloff) : 0.0; // t=0 の pow を避ける
    if (_PullMaxStretch > 0.0)                          // 千切れ: 伸びすぎたら糸が戻る
        w *= saturate(1.0 - (length(delta) - _PullMaxStretch) / max(_PullTearFade, 1e-3));
    return float4(delta * w, w) * A.w;
}

// 全スロット合成（重み和が 1 を超える場合のみ正規化し多重牽引を抑止）
float3 SC_PullOffset(float3 p)
{
    float4 s = 0;
    int n = min((int)_PullCount, SC_PULL_MAX);
    [loop]
    for (int i = 0; i < n; i++)
    {
        s += SC_PullTerm(p, _PullAnchors[i], _PullTargets[i]);
    }
    return s.xyz / max(1.0, s.w);
}

// ワールド座標 wp・法線 N・接線 T を変位後へ更新（法線・接線は ±eps の中心差分で再計算）。
// B0 = cross(N0, T0) のため無変形時は元の法線と一致。
void SC_PullDeform(inout float3 wp, inout float3 N, inout float3 T)
{
    float3 N0 = N, T0 = T;
    float3 B0  = cross(N0, T0);
    float  eps = max(0.01, _PullRadius * 0.05);
    float3 pD  = wp + SC_PullOffset(wp);
    float3 pTp = wp + T0 * eps, pTm = wp - T0 * eps;
    float3 pBp = wp + B0 * eps, pBm = wp - B0 * eps;
    float3 dT  = (pTp + SC_PullOffset(pTp)) - (pTm + SC_PullOffset(pTm));
    float3 dB  = (pBp + SC_PullOffset(pBp)) - (pBm + SC_PullOffset(pBm));
    float3 Nn  = cross(dT, dB);
    wp = pD;
    N  = (dot(Nn, Nn) > 1e-12) ? normalize(Nn) : N0;   // 退化時は元の法線
    T  = (dot(dT, dT) > 1e-12) ? normalize(dT) : T0;   // tangent 無しメッシュの保険
}

#endif // SPIDERCOCOON_PULL_INCLUDED
