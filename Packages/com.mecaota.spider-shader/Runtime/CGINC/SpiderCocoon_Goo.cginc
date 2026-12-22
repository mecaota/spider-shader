#ifndef SPIDERCOCOON_GOO_INCLUDED
#define SPIDERCOCOON_GOO_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Goo.cginc
// 繭系（Cocoon / CocoonMesh / CocoonDecal / CocoonBodyWrap）の「粘液の帯」合成・円筒マッピング。
// 塗りは SpiderGoo_Shading.cginc と共用し、帯間膜・内部繊維・層間影を評価する。
//
// 座標（t 空間）: 糸位相 t = uv.x * cx + uv.y * cy。糸中心は整数、周期 1（距離場も t 単位）。
// 前提 include: SpiderCocoon_Noise → Common → Thread → Lighting → SpiderGoo_Shading → 本ファイル
//               （標準スタックは SpiderCocoon_Core.cginc。Compose は不要）
// ---------------------------------------------------------------------------

// 以下の 6 項目は SpiderCocoon_Common.cginc で一括宣言済み。繭での意味:
//   _GooThick    : 粘液の太さ倍率（_ThreadThickness に掛かる）
//   _GooBeads    : 糊の玉（帯の太さのふくらみ）0..1
//   _GooBeadFreq : 糊の玉の細かさ（糸に沿った座標 1 あたりの個数）
//   _GooWebFill  : 隣り合う帯の間を埋める膜の量（t 空間）
//   _GooWebScale : 膜のまだら模様の細かさ（UV 1 あたり。円周方向は整数に丸める）
//   _GooFiberMix : 帯の中の筋（繊維）の濃さ
float _GooFlat;          // 帯の平たさ 0..1（0=丸い管 / 1に近いほど縁だけ丸い平らな帯）
float _GooFiberLines;    // 帯 1 本あたりの筋の本数
float _GooOverlapShadow; // 上の帯が下の帯に落とす影の濃さ
// 巻きアニメ（_WindEnable=0 で完成状態）。Udon 等の駆動スクリプトが MaterialPropertyBlock で _WindProgress [0, 1] を渡す
float _WindEnable;
float _WindProgress;

// 蜘蛛の巣ドレープ風表面（CocoonDecal 専用: SC_COCOON_SHEET_STYLE を define し本ファイル後に SpiderCocoon_Sheet.cginc を読み込む）。
// 表面様式はシェーダーキーワード SC_SURFACE_NET（Editor/SpiderCocoonShaderGUI.cs が _SurfaceStyle と同期）で切替。
#ifdef SC_COCOON_SHEET_STYLE
// 実体は SpiderCocoon_Sheet.cginc（_WindEnable 等を参照するため本ファイル後に読み込む前方宣言）
fixed4 SC_ShadeSheetAtExUnclippedStop(float3 localPos, float3 worldPos, float3 N,
                                      float3 colX, float3 colY, float edge01,
                                      bool earlyStop, float stopAlpha, bool alphaOnly);
#endif

// 層 li の角度シアー（1 周で何本ぶん帯が進むか）。層の並びは線対称: 0, +1, -1, +2, -2 ...
float SCG_LayerCx(int li, float cy, bool snapCx)
{
    uint  uli   = (uint)li;
    float lf    = (((uli & 1u) == 1u) ? 1.0 : -1.0) * (float)((uli + 1u) >> 1);
    float cxRaw = tan(radians(clamp(_FiberAngle + lf * _LayerAngleStep, -89.0, 89.0)));
    return snapCx ? round(cxRaw * cy) : cxRaw;
}

// 巻きアニメでの帯 idx の正規化進行位置 [0, 1]。
// 螺旋帯の中心軸方向位置 y を先端進行位置として扱い、輪（cx=0）は円周 1 周で巻く（奇数層は逆方向）。
float SCG_WindPos(float idx, float px, float cx, float cy, float offY, bool back)
{
    float y = (idx - px * cx) / cy - offY;
    if (abs(cx) < 0.5) y += frac(px) / cy;
    y = saturate(y);
    return back ? 1.0 - y : y;
}

// 糸 1 本の半幅（t 空間）: 共通の太さ乱雑性 × 粘液の太り × 糊の玉
float SCG_HalfWidth(float idxMod, float seed, float fuzzCoord,
                    float thickMul, float thick, float bAmt)
{
    float hw   = _ThreadThickness * 0.5 * thickMul * SC_ThreadWidthMul(idxMod, seed, fuzzCoord);
    float bead = smoothstep(0.35, 0.9, SC_ValueNoise1(fuzzCoord * _GooBeadFreq
                                                      + idxMod * 7.13 + seed * 1.37));
    hw *= thick * lerp(1.0 - 0.2 * bAmt, 1.0 + 1.0 * bAmt, bead);
    return max(hw, 1e-4);
}

// 粘液の繭を 1 ピクセル評価（戻り値は straight alpha。全層隙間時は Unclipped 版は α=0 を返し、SC_CompositeGoo が discard）。
//   uv            : 糸空間座標（メッシュ版 x=軸/y=円周(ラップ), 円筒版 x=円周(ラップ)/y=軸）
//   N, T, B       : 陰影基底（T*cx + B*cy が糸横断方向になる向き）
//   aaUV          : ループ外で事前算出した fwidth(uv)
//   snapCx        : uv.x ラップ時に true（cx を整数閉螺旋へスナップ）
//   foldFuzz      : 円筒シームでの Fuzz 折り返し連続化
//   flatColor     : ライティング省略（明部色のみ）
//   edge01        : 巻き端からの深さ [0, 1]（0 に近づくほどほつれて途切れる。端なしは 1）
//   earlyStop     : true 時、蓄積 α が stopAlpha 以上で残り層を打ち切り（α は層ごとに単調非減少のため深度パスで有効。色パスは false 必須）
//   reverseLayers : true で層を逆順合成（内壁を内側から見る場合用）
fixed4 SC_CompositeGooUnclippedStopEx(float2 uv, float3 N, float3 T, float3 B, float3 worldPos,
                       float2 aaUV, bool snapCx, bool foldFuzz, bool flatColor, float edge01,
                       bool earlyStop, float stopAlpha, bool reverseLayers, bool alphaOnly)
{
    float3 L = STG_GooLightDir();
    float3 V = normalize(_WorldSpaceCameraPos - worldPos);

    // 粘液感（_GooAmount）: 太り・玉・膜をまとめて弱める（1 で各設定値そのまま）
    float amt   = saturate(_GooAmount);
    float thick = lerp(1.0, _GooThick, amt);
    float bAmt  = saturate(_GooBeads) * amt;

    float cy = max(round(_WindingCount * _ThreadDensity), 1.0);
    int   Lc = (int)round(_LayerCount);

    // 膜のまだら。円周（ラップする軸）は周期を整数にして継ぎ目なしにする
    float Fn    = max(round(_GooWebScale), 1.0);
    float fillN = STG_ValueNoise2Wrap(uv * Fn, snapCx ? float2(Fn, 0.0) : float2(0.0, Fn));
    float kFill = _GooWebFill * amt * lerp(0.05, 1.1, fillN * fillN);

    // ---- 巻きアニメ（各層の持ち時間を周回数に比例させ先端速度を均一化。膜は進行に応じ成長） ----
    float windP   = saturate(_WindProgress);
    bool  winding = snapCx && _WindEnable > 0.5 && windP < 0.9999;
    float windTurns = 0.0, turnsBefore = 0.0, turnsAfter = 0.0;
    if (winding)
    {
        [loop]
        for (int lj = 0; lj < SC_MAX_LAYERS; ++lj)
        {
            if (lj >= Lc) break;
            windTurns += cy / max(abs(SCG_LayerCx(lj, cy, snapCx)), 1.0);
        }
        kFill *= lerp(0.15, 1.0, windP);
    }

    float3 accRGB = 0.0;      // 事前乗算の蓄積色（奥→手前の over 合成）
    float  accA   = 0.0;

    // ループ回数はマテリアル定数で全画素均一（画素単位 continue なし）
    [loop]
    for (int li = 0; li < SC_MAX_LAYERS; ++li)
    {
        if (li >= Lc) break;
        int lr = reverseLayers ? (Lc - 1 - li) : li;            // 合成の順と層の番号を分ける

        // ---- 層の並び（SC_CompositeLayers と同じ線対称オフセット） ----
        uint   uli      = (uint)lr;
        float  grp      = (float)((uli + 1u) >> 1);            // 0,1,1,2,2,...
        float  side     = ((uli & 1u) == 1u) ? 1.0 : -1.0;     // 奇数=+ 偶数=-
        float  lf       = side * grp;
        float  cx       = SCG_LayerCx(lr, cy, snapCx);
        float2 off      = float2(_LayerPosStepX, _LayerPosStepY) * lf;
        float  seed     = (float)lr * 19.0 + 3.0;
        float  denom    = max((float)(Lc - 1), 1.0);
        float  thickMul = 1.0 - _LayerThicknessFalloff * ((float)lr / denom);

        float fuzzX = uv.x + off.x;
        if (foldFuzz) fuzzX = abs(frac(fuzzX) - 0.5) * 2.0;
        float wrapPeriod = snapCx ? ((abs(cx) > 0.5) ? abs(cx) : 1048576.0) : cy;
        float period     = max(abs(wrapPeriod), 1.0);

        // ---- 最寄りの帯と、ピクセルを挟んだ反対側の隣の帯 ----
        float2 p    = uv + off;
        float  t    = p.x * cx + p.y * cy;
        float  idx  = round(t);
        float  s    = t - idx;                                   // -0.5..+0.5
        float  sg   = (s >= 0.0) ? 1.0 : -1.0;
        // フロア剰余で巡回（円周の継ぎ目の両側で同じ糸番号＝太さが連続）
        float  idM  = idx - period * floor(idx / period);
        float  idN  = idx + sg;
        float  idNM = idN - period * floor(idN / period);
        float  hw   = SCG_HalfWidth(idM,  seed, fuzzX, thickMul, thick, bAmt);
        float  hwN  = SCG_HalfWidth(idNM, seed, fuzzX, thickMul, thick, bAmt);
        // 巻き端のほつれ: edge01 に応じ帯ごとの乱数閾値で細らせ途切れさせる
        float cutA = SC_Hash11(idM  * 1.73 + seed * 0.61 + 5.0) * 0.7;
        float cutB = SC_Hash11(idNM * 1.73 + seed * 0.61 + 5.0) * 0.7;
        hw  = max(hw  * smoothstep(cutA, cutA + 0.3, edge01), 1e-5);
        hwN = max(hwN * smoothstep(cutB, cutB + 0.3, edge01), 1e-5);

        // 巻きアニメ: 未到達の帯を消し先端 0.35 周を細らせる（膜は両側到達済みの箇所のみ）
        float kLayer = kFill;
        if (winding)
        {
            float turnsL = cy / max(abs(cx), 1.0);
            float w0;
            if (reverseLayers)
            {
                // 逆順では、後ろの層から数えた残りで、この層より前の周回数を求める
                turnsAfter += turnsL;
                w0 = (windTurns - turnsAfter) / max(windTurns, 1e-4);
            }
            else
            {
                w0 = turnsBefore / max(windTurns, 1e-4);
                turnsBefore += turnsL;
            }
            float pl  = saturate((windP - w0) * windTurns / turnsL);    // この層の進み具合
            float tip = 0.35 / turnsL;                                  // 先端の細りの長さ（層内 0..1 単位）
            bool  back = (uli & 1u) == 1u;
            float rA = saturate((pl * (1.0 + tip) - SCG_WindPos(idx, p.x, cx, cy, off.y, back)) / tip);
            float rB = saturate((pl * (1.0 + tip) - SCG_WindPos(idN, p.x, cx, cy, off.y, back)) / tip);
            hw  = max(hw  * smoothstep(0.0, 1.0, rA), 1e-5);
            hwN = max(hwN * smoothstep(0.0, 1.0, rB), 1e-5);
            kLayer *= min(rA, rB);
        }

        // 2 本を smooth-min で融合: 融合半径 kFill が隙間より大きい所は膜で塞がり、
        // 小さい所は穴として残る（まだら模様で場所ごとに変わる）
        float d1 = abs(s) - hw;
        float d2 = (1.0 - abs(s)) - hwN;
        float hl;
        float d  = STG_SMin(d1, d2, kLayer, hl);                 // hl = 最寄りの帯側の重み
        float rl = lerp(hwN, hw, hl);

        // 輪郭の外向き = 帯を横断する向き（t の勾配）の ±
        float3 acr = T * cx + B * cy;
        float  al  = length(acr);
        acr = (al > 1e-5) ? acr / al : B;
        float3 oL  = acr * lerp(-sg, sg, hl);
        float  aaL = abs(cx) * aaUV.x + abs(cy) * aaUV.y + 1e-5;  // t の 1px 変化量

        // ---- 下の層への影: この帯の縁のすぐ外側（下の帯の上）を暗くする ----
        if (!alphaOnly)
        {
            float shW    = max(rl * 0.6, aaL * 1.5);
            float shadow = (1.0 - smoothstep(0.0, shW, d)) * smoothstep(-aaL, aaL, d);
            accRGB = lerp(accRGB, accRGB * _GooShadowColor.rgb, shadow * _GooOverlapShadow);
        }

        // ---- この帯を塗る（蜘蛛糸・蜘蛛の巣と共通の塗り） ----
        STG_GooSurface gs = STG_GooProfileW(d, rl, oL, N);
        float aaQ    = min(aaL / max(rl, 1e-4), 1.0);
        float detail = saturate(1.6 - aaQ * 2.5);               // 数 px の細い帯では輪郭線・ツヤを弱める
        float3 col   = 0.0;
        if (!alphaOnly)
        {
            // 平たい帯: 断面の法線は縁の近くだけ曲げる（中央は面の向きのまま）
            float qn = saturate((gs.q - _GooFlat) / max(1.0 - _GooFlat, 1e-3));
            gs.Nt = normalize(N * sqrt(saturate(1.0 - qn * qn)) + oL * qn);

            col = flatColor ? _GooColor.rgb : STG_GooBaseColor(gs, N, L);

            // 帯の中の筋（繊維）: 帯を横切る位置 0..1 を本数で刻み、帯に沿って少し揺らす
            float fa    = clamp(s / max(hw, 1e-4), -1.0, 1.0) * 0.5 + 0.5;
            fa += 0.12 * (SC_ValueNoise1(fuzzX * 9.0 + idM * 3.1 + seed) - 0.5);
            float nL    = max(round(_GooFiberLines), 1.0);
            float fg    = frac(fa * nL + SC_Hash11(idM + seed * 0.37) * 0.5);
            // 筋の中心（fg=0/1）からの距離 0..1。筋の太さは刻み幅の 14%
            float lineD = 1.0 - abs(fg - 0.5) * 2.0;
            float aaF   = aaL / max(hw, 1e-4) * nL + 1e-4;          // lineD の 1px 変化量
            float fiber = 1.0 - smoothstep(0.14 - aaF, 0.14 + aaF, lineD);
            fiber *= _GooFiberMix * hl * gs.core * detail;
            col = lerp(col, col * _GooShadowColor.rgb, fiber);
        }

        float  gn = SC_ValueNoise1(fuzzX * _GooBeadFreq * 0.6 + idM * 1.7 + 3.3);
        // AA 幅は帯の半幅で上限を切る（UV の継ぎ目などで微分が暴走しても外へにじまない）
        fixed4 c  = STG_GooFinishAAWetEx(col, 0.0, gs, d, N, V, L, gn, detail,
                                         min(aaL * 0.6, rl), aaQ, _GooAmount, alphaOnly);

        // ---- 奥→手前へ over 合成（事前乗算） ----
        if (!alphaOnly) accRGB = c.rgb * c.a + accRGB * (1.0 - c.a);
        accA   = c.a         + accA   * (1.0 - c.a);

        // 深度パス: もう芯（stopAlpha 以上）と決まったので、残りの層は見ない
        if (earlyStop && accA >= stopAlpha) break;
    }

    // Blend SrcAlpha で α が再度掛かるため割り戻す（縁が暗く沈むのを防ぐ）
    return alphaOnly ? fixed4(0.0, 0.0, 0.0, accA) : fixed4(accRGB / max(accA, 1e-4), accA);
}

fixed4 SC_CompositeGooUnclippedStop(float2 uv, float3 N, float3 T, float3 B, float3 worldPos,
                       float2 aaUV, bool snapCx, bool foldFuzz, bool flatColor, float edge01,
                       bool earlyStop, float stopAlpha, bool alphaOnly)
{
    return SC_CompositeGooUnclippedStopEx(uv, N, T, B, worldPos, aaUV, snapCx, foldFuzz, flatColor, edge01,
                                          earlyStop, stopAlpha, false, alphaOnly);
}

// 全層合成版（色パス用）
fixed4 SC_CompositeGooUnclipped(float2 uv, float3 N, float3 T, float3 B, float3 worldPos,
                       float2 aaUV, bool snapCx, bool foldFuzz, bool flatColor, float edge01)
{
    return SC_CompositeGooUnclippedStop(uv, N, T, B, worldPos, aaUV, snapCx, foldFuzz, flatColor, edge01,
                                        false, 2.0, false);
}

// 単独面呼び出し向け discard 版（まとめ繭の蓋等で複数投影を合成後に棄却する場合は Unclipped 版を使用）。
fixed4 SC_CompositeGoo(float2 uv, float3 N, float3 T, float3 B, float3 worldPos,
                       float2 aaUV, bool snapCx, bool foldFuzz, bool flatColor, float edge01)
{
    fixed4 c = SC_CompositeGooUnclipped(uv, N, T, B, worldPos, aaUV,
                                     snapCx, foldFuzz, flatColor, edge01);
    if (c.a <= 0.001) discard;
    return c;
}

// ---------------------------------------------------------------------------
// 円筒マッピング共通シェーディング（メッシュ UV 非依存のローカル座標から粘液帯を評価）。
// CocoonDecal の体表 glue・視界ジャック内壁・CocoonMesh・CocoonBodyWrap で共用。
// ---------------------------------------------------------------------------

// ローカル点の「円筒の径方向」ワールド法線（陰影用）。colX/Y/Z は円筒の
// ローカル軸（object→world 行列の列）。巻き座標を別の繭と共有するときに使う版
float3 SC_CylRadialNormalEx(float3 lp, float3 colX, float3 colY, float3 colZ)
{
    float3 radialW = colX * lp.x + colZ * lp.z;
    return (length(lp.xz) > 1e-5) ? normalize(radialW) : normalize(colY);
}

float3 SC_CylRadialNormal(float3 lp)
{
    float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
    float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
    float3 colZ = float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22);
    return SC_CylRadialNormalEx(lp, colX, colY, colZ);
}

// ローカル座標 localPos（円筒空間）の粘液帯評価（_SurfaceStyle = 0）。
// colX / colY は巻き座標軸、edge01 は端深さ、tangentN は帯方向 T の算出用基準法線。
// 注意: 外向き N からの cross(axisDir, tangentN) は uv.x 増加方向と逆向き（既存仕様）。
//       内壁は N を内向きにしつつ tangentN に外向き法線を渡して外側と見た目を揃える。
fixed4 SC_ShadeCocoonBandsCore(float3 localPos, float3 worldPos, float3 N, float3 tangentN,
                          float3 colX, float3 colY, float edge01, bool earlyStop, float stopAlpha,
                          bool reverseLayers, bool alphaOnly)
{
    float ang = atan2(localPos.z, localPos.x);
    // 横リング: uv.x=円周(糸が走る方向), uv.y=軸(巻き数 cy が並ぶ方向)
    float2 uv = float2(ang / (UNITY_PI * 2.0) + 0.5, localPos.y + 0.5);

    float3 axisDir = normalize(colY);   // 体軸
    // N は視線反転せずワールド固定の径方向を使用（反転すると正対時に白飛びしライト依存陰影が崩れる。
    // 裏向き法線でのリム暴走は SC_RimLight 側の abs で抑止）。
    float3 nt = cross(axisDir, tangentN);
    float3 T = (length(nt) > 1e-5) ? normalize(nt) : normalize(colX); // uv.x=円周方向
    float3 B = axisDir;                                               // uv.y=軸方向

    float2 aaUV = float2(fwidth(uv.x), fwidth(uv.y));
    // ±180° シームの fwidth 暴走対策として半周ずらした frac 座標との最小値を使用
    aaUV.x = min(aaUV.x, fwidth(frac(uv.x + 0.5)));

    // 円筒マッピング版: uv.x=円周（ラップ）のため角度は整数スナップ（snapCx=true）、
    // 糸に沿った座標は折返しあり、通常ライティング。
    return SC_CompositeGooUnclippedStopEx(uv, N, T, B, worldPos, aaUV, true, true, false, edge01,
                                          earlyStop, stopAlpha, reverseLayers, alphaOnly);
}

fixed4 SC_ShadeCocoonBandsAtExUnclippedStop(float3 localPos, float3 worldPos, float3 N,
                          float3 colX, float3 colY, float edge01, bool earlyStop, float stopAlpha,
                          bool alphaOnly)
{
    return SC_ShadeCocoonBandsCore(localPos, worldPos, N, N, colX, colY, edge01, earlyStop, stopAlpha, false, alphaOnly);
}

// 筒内壁の内側視点評価（_SurfaceStyle = 0 専用。隙間は discard）。
// outerN は外向き径方向法線（陰影は -outerN、帯向きは outerN で外側に揃え、層順は逆順）。
fixed4 SC_ShadeCocoonInnerAtEx(float3 localPos, float3 worldPos, float3 outerN,
                          float3 colX, float3 colY, float edge01)
{
    fixed4 c = SC_ShadeCocoonBandsCore(localPos, worldPos, -outerN, outerN, colX, colY, edge01,
                                       false, 2.0, true, false);
    if (c.a <= 0.001) discard;
    return c;
}

// 表面様式切替（SC_COCOON_SHEET_STYLE 定義かつ SC_SURFACE_NET 有効時は SpiderCocoon_Sheet へ分岐）。
fixed4 SC_ShadeCocoonAtExUnclippedStop(float3 localPos, float3 worldPos, float3 N,
                          float3 colX, float3 colY, float edge01, bool earlyStop, float stopAlpha,
                          bool alphaOnly)
{
#if defined(SC_COCOON_SHEET_STYLE) && defined(SC_SURFACE_NET)
    return SC_ShadeSheetAtExUnclippedStop(localPos, worldPos, N, colX, colY, edge01, earlyStop, stopAlpha, alphaOnly);
#else
    return SC_ShadeCocoonBandsAtExUnclippedStop(localPos, worldPos, N, colX, colY, edge01, earlyStop, stopAlpha, alphaOnly);
#endif
}

fixed4 SC_ShadeCocoonAtExUnclipped(float3 localPos, float3 worldPos, float3 N,
                          float3 colX, float3 colY, float edge01)
{
    return SC_ShadeCocoonAtExUnclippedStop(localPos, worldPos, N, colX, colY, edge01, false, 2.0, false);
}

fixed4 SC_ShadeCocoonAtEx(float3 localPos, float3 worldPos, float3 N,
                          float3 colX, float3 colY, float edge01)
{
    fixed4 c = SC_ShadeCocoonAtExUnclipped(localPos, worldPos, N, colX, colY, edge01);
    if (c.a <= 0.001) discard;
    return c;
}

// 自身（unity_ObjectToWorld）の巻き座標・ほつれ無し（edge01 = 1.0）で評価
fixed4 SC_ShadeCocoonAt(float3 localPos, float3 worldPos, float3 N)
{
    float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
    float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
    return SC_ShadeCocoonAtEx(localPos, worldPos, N, colX, colY, 1.0);
}

// 深度パス用 alpha 評価（色・ライティング省略、solidAlpha + 1e-5 超過で途中層を早期打ち切り）。
float SC_CocoonAlphaAt(float3 localPos, float3 worldPos, float3 N, float solidAlpha)
{
    float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
    float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
    return SC_ShadeCocoonAtExUnclippedStop(localPos, worldPos, N, colX, colY, 1.0, true, solidAlpha + 1e-5, true).a;
}

#endif // SPIDERCOCOON_GOO_INCLUDED
