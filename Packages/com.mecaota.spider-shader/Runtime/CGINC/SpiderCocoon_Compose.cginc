#ifndef SPIDERCOCOON_COMPOSE_INCLUDED
#define SPIDERCOCOON_COMPOSE_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Compose.cginc
// 乾いた繊維のレイヤー線対称ループ・トゥーン陰影・over 合成・α割り戻し。
// 現在は SpiderSilk.shader（通常モード）専用（繭系は SpiderCocoon_Goo.cginc を使用）。
//
// 前提 include: UnityCG → Lighting → SpiderCocoon_Noise → Common → Thread → Lighting → 本ファイル
//
// 引数:
//   uv        : 糸空間座標 t = uv.x*cx + uv.y*cy（cy=整数巻き数）。
//               メッシュ版 x=軸(シーム無)/y=円周(ラップ)、円筒版 x=円周(ラップ)/y=軸(シーム無)
//   N, T, B   : 陰影用基底（T*cx + B*cy が糸横断方向になる向き）
//   worldPos  : 描画点ワールド座標
//   aaUV      : fwidth(uv)（動的ループ外で事前算出）
//   snapCx    : cx を 1 周整数本数の閉螺旋へ丸め（uv.x がラップする場合に true 必須）
//   foldFuzz  : Fuzz 座標をシーム折り返しで連続化（円筒版で true）
//   flatColor : ライティング・リム加算を省略し糸色＋縁影のみ描画（視界ジャック用）
// 戻り値: straight alpha（事前乗算を α 割り戻し）。全層隙間なら discard。
// ---------------------------------------------------------------------------

fixed4 SC_CompositeLayers(float2 uv, float3 N, float3 T, float3 B, float3 worldPos,
                          float2 aaUV, bool snapCx, bool foldFuzz, bool flatColor)
{
    float3 L = normalize(_WorldSpaceLightPos0.xyz);
    float3 V = normalize(_WorldSpaceCameraPos - worldPos);

    // 全レイヤー共通の環境光
    float3 ambient = ShadeSH9(float4(N, 1.0)) + _AmbientBoost;

    // 円周方向の巻き数はシーム維持のため整数に丸める（cy 係数）
    float cy = max(round(_WindingCount * _ThreadDensity), 1.0);
    int   Lc = (int)round(_LayerCount);

    // ---- 背面 → 前面へ over 合成 ----
    float3 accumRGB = 0.0;
    float  accumA   = 0.0;

    [loop]
    for (int li = 0; li < SC_MAX_LAYERS; ++li)
    {
        if (li >= Lc) break;                 // 実レイヤー数で打ち切り

        // 偶数/奇数で線対称オフセット（li=0 は 0、以下 +1, -1, +2, -2 ...）。
        // GPU の整数除算・剰余回避のため非負 uint のビット演算（>>1, &1）を使用。
        uint   uli      = (uint)li;
        float  grp      = (float)((uli + 1u) >> 1);           // 0,1,1,2,2,...
        float  side     = ((uli & 1u) == 1u) ? 1.0 : -1.0;    // 奇数=+ 偶数=-
        float  lf       = side * grp;
        float  angle    = _FiberAngle + lf * _LayerAngleStep;
        float  cxRaw    = tan(radians(clamp(angle, -89.0, 89.0)));
        // snapCx: ラップする座標(uv.x)に掛かる場合は「1周でちょうど cx 本ぶん
        // 進む閉じた螺旋」にする（シームレス条件）。シーム無し座標なら連続値のまま。
        float  cx       = snapCx ? round(cxRaw * cy) : cxRaw;
        float2 off      = float2(_LayerPosStepX, _LayerPosStepY) * lf;
        float  seed     = (float)li * 19.0 + 3.0;
        float  denom    = max((float)(Lc - 1), 1.0);
        float  thickMul = 1.0 - _LayerThicknessFalloff * ((float)li / denom);

        // Fuzz（糸長方向のうねり）の座標。ラップする座標系では
        // シームで折り返して連続化する（0↔1 対称・連続）。
        float fuzzX = uv.x + off.x;
        if (foldFuzz) fuzzX = abs(frac(fuzzX) - 0.5) * 2.0;

        // Jitter/Fuzz のハッシュ巡回周期（ラップ軸の係数: メッシュ版=cy、円筒版=cx）。
        // cx=0 の閉リングはシームで idx が変化しないため大周期で素通ししリング固有差を保持。
        float wrapPeriod = snapCx ? ((abs(cx) > 0.5) ? abs(cx) : 1048576.0) : cy;

        float sgn, rimEdge;
        float a = SC_EvalFiberEx(uv, cx, cy, off, seed, thickMul, aaUV, fuzzX, wrapPeriod, sgn, rimEdge);
        a *= _ThreadColor.a;
        if (a <= 0.001) continue;            // 隙間はスキップ

        float3 col;
        if (flatColor)
        {
            // 糸色＋ファイバー縁の影のみ（視界ジャック用のフラットな描画）
            col = _ThreadColor.rgb;
            col = lerp(col, col * _RimShadowColor.rgb, rimEdge * _RimShadowStrength);
        }
        else
        {
            // 乾いた糸のトゥーン陰影（SpiderCocoon_Lighting.cginc）
            col = SC_ShadeFiberToon(N, T, B, cx, cy, sgn, rimEdge, L, ambient);
        }

        // over 合成（src = このレイヤー）
        accumRGB = col * a + accumRGB * (1.0 - a);
        accumA   = a       + accumA   * (1.0 - a);
    }

    if (accumA <= 0.001) discard;            // 完全な隙間はピクセル破棄

    // シルエットのリムライトは合成後に面全体へ加算（糸がある所だけ）
    if (!flatColor) accumRGB += SC_RimLight(N, V) * accumA;

    // 事前乗算蓄積を Blend SrcAlpha 向けに α 割り戻し（半透明縁の暗化防止）
    return fixed4(accumRGB / max(accumA, 1e-4), accumA);
}

#endif // SPIDERCOCOON_COMPOSE_INCLUDED
