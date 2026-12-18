#ifndef SPIDERCOCOON_LIGHTING_INCLUDED
#define SPIDERCOCOON_LIGHTING_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Lighting.cginc
// 各糸の断面法線摂動・トゥーンランプ・シルエットリムライト・袋繭陰影。
// 前提 include: Lighting.cginc（_LightColor0）／SpiderCocoon_Common.cginc
// ---------------------------------------------------------------------------

// 糸断面（円柱）に沿って法線を曲げる。
//   N, T, B      : 面法線（VFACE 反転済み）・ワールド接線/従法線
//   cx, cy       : 糸位相の勾配（ワールド横断方向 = T*cx + B*cy）
//   signedAcross : 糸横断の符号付き位置 [-1, +1]（中心 0）
//   strength     : 曲げ量 [0, 1]（縁で最大 ±90°×strength）
float3 SC_PerturbNormal(float3 N, float3 T, float3 B,
                        float cx, float cy, float signedAcross, float strength)
{
    // 糸横断方向（位相 t の勾配 (cx, cy) をワールドへ変換）
    float3 acrossDir = T * cx + B * cy;
    float  al = length(acrossDir);
    acrossDir = (al > 1e-5) ? acrossDir / al : B;

    // N を acrossDir 方向へ角度 bend 回転
    float  bend = signedAcross * (SC_HALF_PI * strength);
    return normalize(N * cos(bend) + acrossDir * sin(bend));
}

// トゥーンランプ: [0, 1] を steps 段に量子化し境界を softness で補間。
float SC_ToonRamp(float x, float steps, float softness)
{
    float scaled = saturate(x) * steps;
    float lo     = floor(scaled);
    float fr     = scaled - lo;
    float e      = smoothstep(0.5 - softness, 0.5 + softness, fr);
    return (lo + e) / steps;
}

// 糸 1 本分のトゥーン陰影（SpiderCocoon_Compose.cginc / SpiderSilk 乾いた糸モード用）。
// 面法線×光源を主軸とし、各糸の曲げ法線を _FiberNormalStrength で混合する。
//   N, T, B      : 面の基底（VFACE 反転済み）
//   cx, cy       : 糸位相の勾配（T*cx + B*cy = ワールド横断方向）
//   signedAcross : 糸横断の符号付き位置 [-1, +1]（中心 0）
//   rimEdge      : 糸の縁ほど 1（ファイバー縁影用）
//   L, ambient   : 正規化済みライト方向・環境光
// 前提: Lighting.cginc（_LightColor0）先行 include。
float3 SC_ShadeFiberToon(float3 N, float3 T, float3 B, float cx, float cy,
                         float signedAcross, float rimEdge,
                         float3 L, float3 ambient)
{
    float3 fiberN  = SC_PerturbNormal(N, T, B, cx, cy, signedAcross, _FiberNormalStrength);
    float  ndlFace = dot(N, L);
    float  ndlFib  = dot(fiberN, L);
    float  ndl     = lerp(ndlFace, ndlFib, _FiberNormalStrength);
    float  toon    = SC_ToonRamp(ndl * 0.5 + 0.5, _ToonSteps, _ToonSmooth); // half-lambert で裏面の黒潰れを防止

    // 下地色: 明部は _ThreadColor、影部は _ShadowColor。ライト強度に依存せず向きのみで陰影化
    float3 col = _ThreadColor.rgb * lerp(_ShadowColor.rgb, float3(1.0, 1.0, 1.0), toon);
    // シーン光・環境光を _LightInfluence で上乗せ
    col *= 1.0 + (_LightColor0.rgb * toon + ambient) * _LightInfluence;
    // ファイバー縁の減光
    col = lerp(col, col * _RimShadowColor.rgb, rimEdge * _RimShadowStrength);
    return col;
}

// リムライト（フレネル）＋下限発光（_RimFloor により正面中央の抜けを防止）。
// デカール glue の径方向法線が視線と逆向きの場合に fres=1 へ張り付くのを防ぐため abs(dot(N, V)) を使用
// （メッシュ版の VFACE 反転済み法線では挙動不変）。
float3 SC_RimLight(float3 N, float3 V)
{
    float fres   = pow(1.0 - saturate(abs(dot(N, V))), _RimPower);
    float amount = max(fres, _RimFloor);   // _RimFloor で正面中央にも最低発光を確保
    return _RimColor.rgb * amount * _RimStrength;
}

// 袋繭（CocoonBodyWrap）用の方向付き陰影補正。
// N, V, keyDir は正規化済みワールド空間ベクトル。
float3 SC_BodyWrapShade(float3 rgb, float3 N, float3 V, float3 keyDir)
{
    return rgb * (0.68 + 0.29 * saturate(dot(N, V)) + 0.28 * dot(N, keyDir));
}

#endif // SPIDERCOCOON_LIGHTING_INCLUDED
