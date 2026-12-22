#ifndef SPIDERCOCOON_SHEET_INCLUDED
#define SPIDERCOCOON_SHEET_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Sheet.cginc
// CocoonDecal（体表 glue / まとめ殻）の「蜘蛛の巣ドレープ風」表面実装（_SurfaceStyle = 1 / SC_SURFACE_NET ON 時）。
// 焼込テクスチャの繰り返し継ぎ目を避けるため、STG_GooField 等をピクセル単位で解析評価する。
//
// 座標仕様（メートル換算）:
//   箱ローカル円筒座標 (r<=0.5, y∈[-0.5, 0.5]) → a = 角度 × (軸距離 × 箱幅 m), h = 高さ × 箱高 m。
//   - 通常パス: ±180° シームでは半周ずらし角度 angB との最小微分で fwidth 暴走を抑制。
//   - 外殻パス（SCS_SeamlessPass && _SheetSeamBlend > 0）: 基準半径 SCS_HELIX_REF_RADIUS で整数本数 N へ丸めた
//     らせん座標 v = h/dh - N*(ang/2π) により 360° 連続化（_SheetSeamBlend は >0 の有効フラグとして判定）。
//
// 前提 include: SpiderCocoon_Noise → Common → Thread → Lighting → SpiderGoo_Shading → SpiderCocoon_Goo → 本ファイル
//               （CocoonDecal.shader が SC_COCOON_SHEET_STYLE 定義・_GooBeadFreq 解除後に読み込み）
// ---------------------------------------------------------------------------

// ---- 蜘蛛の巣ドレープの帯の並べ方 ----
float _SheetBandWidth;     // 帯の幅 m（ネットの _SheetBandWidth。UV 1 = 1 m）
float _SheetRotation;      // 帯の向き 度（0 = 体の周りを水平に回る / 90 = 縦に走る）
float _SheetAlongScale;    // 帯に沿った方向の模様の細かさ（ネットの _SheetAlongScale）
float _SheetSeed;          // 模様の乱数シード
float _SheetLayers;        // 重ねる膜の枚数 1..3
float _SheetLayerTwist;    // 層ごとの回転 度
float _SheetLayerShift;    // 2 枚目以降の模様のずれ m
float _SheetLayerOpacity;  // 外側の層ごとの不透明度倍率
float _SheetSeamBlend;     // 0 より大きい = 継ぎ目の無いらせんの巻き方（上の「継ぎ目」。値の大きさは見ない）
// 外殻パス（GROUP_SHELL / GROUP_SHELL_DEPTH）のみ true に設定し他パスではコンパイラにらせん分岐を除去させる
static bool SCS_SeamlessPass = false;
// らせん本数 N を元の傾きへ合わせる基準半径 (m)
#define SCS_HELIX_REF_RADIUS 0.15
// らせん用膜パラメータ: ほぼ水平な帯で格子穴が横並びの「目」になるのを避けるため、
// 束輪郭の太らせ厚み（cover が SCS_HELIX_WEB_COVER0 超から最大 SCS_HELIX_WEB_FILL）で膜を表現。
#define SCS_HELIX_WEB_FILL   0.06
#define SCS_HELIX_WEB_COVER0 0.3
// 繭用の _GooBeads / _GooBeadFreq と衝突しないよう蜘蛛の巣ドレープ用は別名で宣言
float _SheetBeads;
float _SheetBeadFreq;

// SpiderThread_Goo.cginc の玉パラメータ 2 つを一時的に _SheetBead* へ付け替えて include
#define _GooBeads    _SheetBeads
#define _GooBeadFreq _SheetBeadFreq
#include "SpiderThread_Goo.cginc"
#undef _GooBeads
#undef _GooBeadFreq

#define SCS_MAX_LAYERS 3

// 2D 回転（度）
float2 SCS_Rotate(float2 p, float deg)
{
    float s, c;
    sincos(radians(deg), s, c);
    return float2(p.x * c - p.y * s, p.x * s + p.y * c);
}

// 帯 1 層分の塗りと over 合成（SCS_SheetLayers / SCS_SheetLayersHelix の共通末尾）。
// earlyStop && accA * windFade >= stopAlpha になったら true を返す（呼び出し側のループを抜ける）。
bool SCS_ShadeAndBlendSheetLayer(float dM, float rM, float2 g, float x, float fray,
                                 int li, float lf, float aaM, float3 N, float3 Ta, float3 Tb,
                                 float3 L, float3 V, float wet,
                                 bool earlyStop, float stopAlpha, float windFade, bool alphaOnly,
                                 inout float3 accRGB, inout float accA)
{
    STG_GooSurface gs = STG_GooProfile(dM, rM, g, N, Ta, Tb);
    float3 col    = alphaOnly ? float3(0.0, 0.0, 0.0) : STG_GooBaseColor(gs, N, L);
    float  aaQ    = min(aaM / rM, 1.0);
    float  detail = saturate(1.6 - aaQ * 2.5);          // 数 px しかない束では輪郭線・ツヤを弱める
    float  gn     = SC_ValueNoise1(x * _SheetBeadFreq * 0.6 + 3.3);
    fixed4 cl     = STG_GooFinishAAWetEx(col, 0.0, gs, dM, N, V, L, gn, detail,
                                         min(aaM * 0.6, rM), aaQ, wet, alphaOnly);
    cl.a *= fray;
    if (li > 0) cl.a *= pow(saturate(_SheetLayerOpacity), lf);

    if (!alphaOnly) accRGB = cl.rgb * cl.a + accRGB * (1.0 - cl.a);
    accA = cl.a + accA * (1.0 - cl.a);

    // 深度パス: もう芯（stopAlpha 以上）と決まったので、残りの層は見ない
    return earlyStop && (accA * windFade >= stopAlpha);
}

// 帯の層重ね評価（メートル座標 m = (周長 a, 軸高 h)）。戻り値は事前乗算色と α（windFade 未乗算）。
// 画面微分・テクスチャ未使用のため分岐内呼び出し可（AA 幅 aaM は分岐外で算出して渡す）。
void SCS_SheetLayers(float2 m, float aaM, float3 N, float3 Tc, float3 axisDir, float3 L, float3 V, float wet,
                     float band, float alongMul, int layers, float edge01,
                     bool earlyStop, float stopAlpha, float windFade, bool alphaOnly,
                     out float3 accRGB, out float accA)
{
    accRGB = 0.0;      // 事前乗算の蓄積色（内側→外側の over 合成）
    accA   = 0.0;

    // 層の数はマテリアル定数なので全ピクセル同じ回数（微分は呼び出し側で確定済み）
    [loop]
    for (int li = 0; li < SCS_MAX_LAYERS; ++li)
    {
        if (li >= layers) break;
        float lf = (float)li;

        // 層ごとに少し回し、2 枚目以降は乱数の向きへ少しずらす（ネットと同じ）
        float  rot = _SheetRotation + lf * _SheetLayerTwist;
        float2 q   = m;
        if (li > 0)
        {
            float dirR = SC_Hash11(_SheetSeed * 37.219 + lf * 53.17 + 11.3) * UNITY_TWO_PI;
            q += float2(cos(dirR), sin(dirR)) * _SheetLayerShift;
        }
        // 帯の座標: a = 帯に沿う向き, b = 帯を横切る向き（どちらも m）
        float2 ab = SCS_Rotate(q, -rot);

        // 帯を横切る向きに、幅 band ですき間なく積む（ネットの SGS_Evaluate と同じ）
        float bi = floor(ab.y / band);
        float y  = ab.y / band - bi;
        float x  = ab.x * alongMul + bi * 61.7 + _SheetSeed * 7.1 + lf * 23.9;
        float  d, r;
        float2 g;
        STG_GooField(float2(x, y), 1.0 / (alongMul * band), 0.0, d, g, r);
        float dM = d * band;                     // メートルへ戻す
        float rM = max(r * band, 1e-5);

        // ほつれ（巻きの端）: 繭の帯と同じく、帯ごとに違う位置で細って途切れる
        float cut  = SC_Hash11(bi * 1.73 + lf * 19.0 + 5.0) * 0.7;
        float fray = smoothstep(cut, cut + 0.3, edge01);
        dM += rM * (1.0 - fray);

        // 帯に沿う向き / 横切る向き（ワールド）
        float  s, c;
        sincos(radians(rot), s, c);
        float3 Ta = Tc * c + axisDir * s;
        float3 Tb = -Tc * s + axisDir * c;

        if (SCS_ShadeAndBlendSheetLayer(dM, rM, g, x, fray, li, lf, aaM, N, Ta, Tb, L, V, wet,
                                          earlyStop, stopAlpha, windFade, alphaOnly, accRGB, accA))
            break;
    }
}

// らせん巻き用粘液距離場（束は STG_GooField の tailT=0 と同式、膜は束輪郭のオフセット膨張で格子穴を排した細長隙間のみを形成）。
// 出力: dist（帯幅単位の符号付き距離）, grad（外向き）, radius（束半径）
void SCS_HelixGooField(float2 uv, out float dist, out float2 grad, out float radius)
{
    float x = uv.x;
    float y = uv.y;

    int   n       = (int)clamp(round(_GooStrands), 1.0, (float)STG_MAX_STRANDS);
    float nf      = (float)n;
    float amt     = saturate(_GooAmount);
    float beadAmt = saturate(_SheetBeads * amt);
    float baseR   = _GooWidth * 0.5;
    float k       = _GooMerge * amt * 0.5;
    float webAmt  = _GooWeb * amt;

    float cLo = 1.0, cHi = 0.0;
    dist   = 1e3;
    grad   = float2(0.0, 1.0);
    radius = baseR;

    // ---- 束（STG_GooField と同じ）----
    [unroll]
    for (int i = 0; i < STG_MAX_STRANDS; ++i)
    {
        if (i < n)   // n はマテリアル定数なので全ピクセルで同じ分岐
        {
            float fi   = (float)i;
            float seed = fi * 37.17 + 5.3;

            float slot = (n > 1) ? (fi / (nf - 1.0)) * 2.0 - 1.0 : 0.0;
            float c    = 0.5 + slot * _GooSpread * 0.5;
            c += _GooWobble * STG_Noise2(x * _GooWobbleFreq, seed);

            float jit  = 1.0 + 0.3 * SC_Hash11Signed(seed + 0.5);
            float bn   = SC_ValueNoise1((x - _Time.y * _GooFlow) * _SheetBeadFreq + seed * 3.1);
            bn = smoothstep(0.2, 0.85, bn);
            float r    = baseR * jit * lerp(1.0 - 0.7 * beadAmt, 1.0 + 0.55 * beadAmt, bn);
            r = max(r, 1e-4);

            c = clamp(c, r + 0.03, 1.0 - r - 0.03);
            cLo = min(cLo, c);
            cHi = max(cHi, c);

            float  di = abs(y - c) - r;
            float2 gi = float2(0.0, (y >= c) ? 1.0 : -1.0);
            float  h;
            dist   = STG_SMin(dist, di, k, h);
            grad   = lerp(gi, grad, h);
            radius = lerp(r, radius, h);
        }
    }

    // ---- 束の間の膜（束を厚み m だけ太らせた形。外側の束より外へは張らない）----
    if (n > 1 && webAmt > 0.001)
    {
        // 膜の量は STG_GooField と同じまだら。少ない所は膜が細り、束だけになる
        float cover = saturate((SC_ValueNoise1(x * _GooWobbleFreq * 0.9 + 51.7)
                                - (1.0 - webAmt)) * 3.0 + webAmt * 0.5);
        float m     = SCS_HELIX_WEB_FILL * saturate((cover - SCS_HELIX_WEB_COVER0) / (1.0 - SCS_HELIX_WEB_COVER0));
        float sheet = dist - m;                                   // 束を太らせた距離（帯の幅単位）
        float band  = max(cLo - y, y - cHi);                      // 束の間の範囲だけに張る
        float dm    = max(sheet, band);
        // STG_SMin では m=0 でも束太り・内側反転陰影が出るため min(dist, dm) で合成（_GooWebRows 未使用）
        dist = min(dist, dm);
    }

    float gl = length(grad);
    grad = (gl > 1e-4) ? grad / gl : float2(0.0, 1.0);
}

// シームレスらせん巻き版（u = ang/2π ∈ [-0.5, 0.5], h = 軸高 m, rhoM = 軸距離 m）。
// 周回境界 u ± 1 で v が整数 N シフトし、x ∝ (u + bi/N) が不変となるためほつれ・ツヤも完全連続。
void SCS_SheetLayersHelix(float u, float h, float rhoM, float aaM, float3 N, float3 Tc, float3 axisDir,
                          float3 L, float3 V, float wet, float band, float alongMul, int layers, float edge01,
                          bool earlyStop, float stopAlpha, float windFade, bool alphaOnly,
                          out float3 accRGB, out float accA)
{
    accRGB = 0.0;
    accA   = 0.0;

    float refC  = UNITY_TWO_PI * SCS_HELIX_REF_RADIUS;      // 基準の 1 周の長さ m
    float hereC = UNITY_TWO_PI * max(rhoM, 0.005);          // この点の 1 周の長さ m（軸の上で 0 にしない）
    // 面の上の勾配: 高さ h の勾配 = 体軸を面へ投影したもの（長さ 1 以下。頭のてっぺんの蓋の上では 0 に近い）、
    // 角度 u の勾配 = Tc / この点の 1 周の長さ（Tc は面に接し、体軸と直交する）
    float3 Th = axisDir - N * dot(N, axisDir);

    [loop]
    for (int li = 0; li < SCS_MAX_LAYERS; ++li)
    {
        if (li >= layers) break;
        float lf = (float)li;

        // 帯向きを 180° 周期 [-90, 90] へ折り畳み ±80° に制限して縦帯化を防止
        float rot = _SheetRotation + lf * _SheetLayerTwist;
        rot -= 180.0 * round(rot / 180.0);
        rot = clamp(rot, -80.0, 80.0);
        float sr, cr;
        sincos(radians(rot), sr, cr);
        float dh = band / max(cr, 0.17);
        // 1 周で上がる本数 N（基準の太さで元の傾きに一番近い整数。0 だと輪になって継ぎ目が残るので、向きの側へ 1 以上）
        float nExact = refC * sr / band;
        float nTurn  = round(nExact);
        nTurn = (abs(nTurn) < 1.0) ? ((nExact < 0.0) ? -1.0 : 1.0) : nTurn;

        // 2 枚目以降のずれ（元は m 単位の 2D のずれ）: 円周の向きは基準の 1 周で角度へ直し、高さはそのまま
        float uq = u, hq = h;
        if (li > 0)
        {
            float dirR = SC_Hash11(_SheetSeed * 37.219 + lf * 53.17 + 11.3) * UNITY_TWO_PI;
            uq += cos(dirR) * _SheetLayerShift / refC;
            hq += sin(dirR) * _SheetLayerShift;
        }

        // 帯の番号の座標と、帯に沿う座標（x の 1 周ぶんは基準の太さで決めた定数。上の説明）
        float v  = hq / dh - nTurn * uq;
        float bi = floor(v);
        float y  = v - bi;
        float turnLen = sqrt(refC * refC + nTurn * nTurn * dh * dh);    // 基準の太さでの、帯に沿った 1 周の長さ m
        float x  = (uq + bi / nTurn) * turnLen * alongMul + _SheetSeed * 7.1 + lf * 23.9;

        // 帯を横切る向き = v の面の上の勾配（Th / dh − N·Tc / この点の 1 周）。Th と Tc は直交し、N ≠ 0 なので長さは 0 にならない。
        // 帯を直角に横切った幅 m = 勾配の長さの逆数（円筒では dh·cos(傾き)、頭のてっぺんの蓋の上では扇形の広い幅になる）
        float3 gradV    = Th / dh - Tc * (nTurn / hereC);
        float  gradLen  = max(length(gradV), 1e-4);
        float3 Tb       = gradV / gradLen;
        float3 Ta       = cross(N, Tb);                    // 帯に沿う向き（面に接し、Tb と直交）
        float  bandHere = 1.0 / gradLen;

        float  d, r;
        float2 g;
        // 格子穴なし距離場（アスペクト補正不要）
        SCS_HelixGooField(float2(x, y), d, g, r);
        float dM = d * bandHere;                 // メートルへ戻す
        float rM = max(r * bandHere, 1e-5);

        // ほつれ: シーム跨ぎで番号 bi が N 飛んでも連続するよう帯沿い座標 x のノイズを使用
        float cut  = SC_ValueNoise1(x * 0.37 + lf * 19.0 + 5.0) * 0.7;
        float fray = smoothstep(cut, cut + 0.3, edge01);
        dM += rM * (1.0 - fray);

        if (SCS_ShadeAndBlendSheetLayer(dM, rM, g, x, fray, li, lf, aaM, N, Ta, Tb, L, V, wet,
                                          earlyStop, stopAlpha, windFade, alphaOnly, accRGB, accA))
            break;
    }
}

// ローカル点 localPos を蜘蛛の巣ドレープ風に評価（straight alpha、隙間でも discard しない）。
// earlyStop / stopAlpha は深度パス用（windFade 乗算値で判定）。
fixed4 SC_ShadeSheetAtExUnclippedStop(float3 localPos, float3 worldPos, float3 N,
                                      float3 colX, float3 colY, float edge01,
                                      bool earlyStop, float stopAlpha, bool alphaOnly)
{
    float boxW = length(colX);                 // 箱の幅 m（ローカル 1 あたり）
    float boxH = length(colY);                 // 箱の高さ m

    // ---- メートル座標（a = 体の周りを回る長さ, h = 軸方向の高さ）----
    float rhoM = length(localPos.xz) * boxW;
    float ang  = atan2(localPos.z, localPos.x);
    float angB = atan2(-localPos.z, -localPos.x);   // 半周ずらした角度（継ぎ目対策の微分用）
    float2 m   = float2(ang * rhoM, localPos.y * boxH);

    // 1px あたりのメートル（AA 幅）。継ぎ目で角度が飛ぶので、角度の微分だけ半周ずらした角度との小さい方を使い、
    // 軸からの距離 ρ が変わる面（肩・腰など）の分 |角度|×fwidth(ρ) を足す（a = 角度×ρ の微分）
    float aaA  = rhoM * min(fwidth(ang), fwidth(angB)) + abs(ang) * fwidth(rhoM);
    float aaM  = max(max(aaA, fwidth(m.y)), 1e-5);

    // ---- 陰影用の基底 ----
    float3 axisDir = normalize(colY);                       // 体軸（h が増える向き）
    float3 nt  = cross(N, axisDir);                         // 角度が増える向き（a が増える向き）
    float3 Tc  = (length(nt) > 1e-5) ? normalize(nt) : normalize(colX);
    float3 L   = STG_GooLightDir();
    float3 V   = normalize(_WorldSpaceCameraPos - worldPos);
    float  wet = saturate(_GooAmount);                      // ネットの焼き込みと同じ（濡れ = 粘液感）

    float band     = max(_SheetBandWidth, 1e-3);
    float alongMul = max(_SheetAlongScale, 0.05);
    int   layers   = (int)clamp(round(_SheetLayers), 1.0, (float)SCS_MAX_LAYERS);

    // 巻きアニメ（_WindEnable）: 帯のリボンではなく、下から上へ高さで現れる簡易版
    float windFade = 1.0;
    if (_WindEnable > 0.5 && _WindProgress < 0.9999)
    {
        float hM    = (localPos.y + 0.5) * boxH;            // 足元からの高さ m
        float progM = saturate(_WindProgress) * boxH;
        windFade = 1.0 - smoothstep(progM - 0.03, progM, hM);   // 3 cm のぼかし
    }

    float3 accRGB;            // 事前乗算の蓄積色（内側→外側の over 合成）
    float  accA;
    // シームレスらせん分岐（画面微分は上で確定済みのため分岐境界の 1px 線は発生しない）
    [branch] if (SCS_SeamlessPass && _SheetSeamBlend > 0.0)
    {
        SCS_SheetLayersHelix(ang / UNITY_TWO_PI, m.y, rhoM, aaM, N, Tc, axisDir, L, V, wet, band, alongMul,
                             layers, edge01, earlyStop, stopAlpha, windFade, alphaOnly, accRGB, accA);
    }
    else
    {
        // 通常マッピング（網付き全身繭・他パス用）
        SCS_SheetLayers(m, aaM, N, Tc, axisDir, L, V, wet, band, alongMul, layers, edge01,
                        earlyStop, stopAlpha, windFade, alphaOnly, accRGB, accA);
    }

    // Blend SrcAlpha で α が再度掛かるため割り戻す（繭の帯と同じ）。巻きアニメは最後に α だけ下げる
    return alphaOnly ? fixed4(0.0, 0.0, 0.0, accA * windFade)
                     : fixed4(accRGB / max(accA, 1e-4), accA * windFade);
}

#endif // SPIDERCOCOON_SHEET_INCLUDED
