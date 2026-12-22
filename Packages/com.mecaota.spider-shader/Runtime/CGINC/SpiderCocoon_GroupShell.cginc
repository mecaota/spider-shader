#ifndef SPIDERCOCOON_GROUP_SHELL_INCLUDED
#define SPIDERCOCOON_GROUP_SHELL_INCLUDED

// まとめ繭の深度パス（GROUP_SHELL_DEPTH）で深度を書く不透明度下限（視界ジャック 0.9 より低く、糸本体は奥を遮蔽し薄膜は透かす）
#define SCG_SHELL_DEPTH_ALPHA 0.5

// まとめ繭形状はワールド空間の部位（_GroupMemA/B）と接続部位のみで決定（スクリーン深度非依存のため両目一致・視点不変）。
// _CameraDepthTexture は SCG_QuadHidden（2x2 quad 単位の完全遮蔽カリング）のみで参照。
//
// SCG_QuadHidden 適用前提（破綻時は _GroupDepthCut = 0 で無効化）:
//   1. 深度テクスチャが同一カメラ・同解像度（鏡・平行投影・Viewport ずれ時は自動無効）
//   2. 深度テクスチャ描画物が実深度バッファでも遮蔽すること（Queue<=2500 の ZWrite Off / ShadowCaster 頂点変位不一致物は対象外）
//   3. MSAA 時は遮蔽物間の 1px 未満の隙間は無視される
float _GroupRadiusScale;
static const float _GroupAxisFollow = 0.8;
float _GroupAxisBlend;
float _GroupLeadIndex;
float4 _GroupWrapOrigin;
float _GroupMarchSteps; // まとめ繭のレイマーチ最大歩数（全身の 2 m 級の箱でも穴が開かないよう上げられる）
// 形状絞り接続部位（_GroupBridgePairs[k].w > 0）の半高倍率（短い方の半高 × この値。w=0 や放射接続では無効）
float _GroupBridgeHeightScale;
// 遠距離時のレイマーチ最大歩数減衰（_GroupMarchFarStart..End m で _GroupMarchSteps -> _GroupMarchStepsFar へ補間）
static const float _GroupMarchStepsFar = 60.0;
static const float _GroupMarchFarStart = 2.5;
static const float _GroupMarchFarEnd   = 5.0;
// 遮蔽 quad カリング有効化（0 で無効）
float _GroupDepthCut;
// 深度テクスチャ解像度照合用（Unity 組込）
float4 _CameraDepthTexture_TexelSize;

// 部位 1 本の断面までの符号付き距離（m, 負=内側）。rounding=0 で平端円筒、1 でカプセル。
// cap = 端面距離（ほつれ・蓋織り用）。rounding > 0.5 は端面なしのため -1 m を返しほつれを抑止。
float SCG_RoundedSection(float3 delta, float axialSquared, float radius,
                         float halfHeight, float thickness, float rounding, out float cap)
{
    float axial = sqrt(max(axialSquared, 0.0));
    float radial = sqrt(max(dot(delta, delta) - axialSquared, 0.0));
    float2 q = float2(radial - radius, axial - halfHeight);
    float flatD = min(max(q.x, q.y), 0.0) + length(max(q, 0.0));
    float w = saturate(rounding);
    // カプセル: 軸の線分（半分の高さ halfHeight）までの距離 − 半径
    float capsuleD = length(float2(radial, max(q.y, 0.0))) - radius;
    cap = (w > 0.5) ? -1.0 : q.y - thickness;
    return lerp(flatD, capsuleD, w) - thickness;
}

void SCG_UnionSection(float d, float cap, float blend, inout float best, inout float capBest)
{
    if (best > 1e5) { best = d; capBest = cap; return; }
    float h;
    best = STG_SMin(best, d, blend, h);
    capBest = lerp(cap, capBest, h);
}

// 部位 ia - ib 間を接続する線織面外皮の距離（span=許容隙間上限 m, shape=_GroupBridgePairs[k].w）。
// 下限早期スキップ: |delta| - rr - hh - thickness + extra >= skipAbove なら smooth-min 寄与 0 のため断面計算を省略（非スキップ時は 1e30）。
float SCG_PairBridge(float3 p, int ia, int ib, float span, float radiusScale,
                     float thickness, float shape, float skipAbove, out float ec)
{
    float3 ca = _GroupMemA[ia].xyz;
    float ha = max(length(_GroupMemB[ia].xyz), 1e-5);
    float3 aa = _GroupMemB[ia].xyz / ha;
    float3 cb = _GroupMemA[ib].xyz;
    float hb = max(length(_GroupMemB[ib].xyz), 1e-5);
    float3 ab = _GroupMemB[ib].xyz / hb;
    float3 segment = cb - ca;
    float length2 = dot(segment, segment);
    float t = saturate(0.5 + dot(p - (ca + cb) * 0.5, segment) / max(length2, 0.0009));
    float3 delta = p - lerp(ca, cb, t);
    float rr = lerp(_GroupMemA[ia].w, _GroupMemA[ib].w, t) * radiusScale;
    float hh = lerp(ha, hb, t);
    if (shape > 0.0)
    {
        rr *= shape;
        hh = min(ha, hb) * max(_GroupBridgeHeightScale, 0.0);
    }
    float gap = max(length(segment) - _GroupMemA[ia].w - _GroupMemA[ib].w - ha - hb, 0.0);
    float gate = 1.0 - smoothstep(span, span + thickness, gap);
    float extra = (1.0 - gate) * (length(segment) + rr + hh + thickness);
    // 下限 |delta| - rr - hh - thickness + extra が skipAbove 以上なら、断面の計算を省く
    float reach = skipAbove - extra + rr + hh + thickness;   // |delta| がこれ以上なら飛ばせる
    if (skipAbove < 1e29 && (reach <= 0.0 || dot(delta, delta) >= reach * reach))
    {
        ec = 0.0;          // 飛ばした接続部位は合成に使われないので、端の値は何でもよい
        return skipAbove;
    }
    float ya = dot(delta, aa), yb = dot(delta, ab);
    float yy = lerp(ya*ya, yb*yb, t);
    float rounding = lerp(_GroupMemB[ia].w, _GroupMemB[ib].w, t);
    float d = SCG_RoundedSection(delta, yy, rr, hh, thickness, rounding, ec);
    return d + extra;
}

// 1 画素のレイマーチ中不変の距離場定数（画素先頭で 1 回構築し SCG_VolumeFieldC へ渡す）
struct SCG_FieldConst
{
    int    n;             // 部位の数
    int    lead;          // 代表の部位
    float  thickness;     // 膨らみ（glue の厚み + まとめ繭の膨らみ）
    float  blend;         // 部位どうしをなめらかにつなぐ幅（smooth-min の k）
    bool   pairMode;      // 接続部位の組が渡されている（全身繭）
    float  radiusScale;
    float3 c0;            // 代表の中心・半分の高さ・軸（代表から放射状に作る接続部位用）
    float  h0;
    float3 a0;
    bool   radial;        // 代表から放射状に接続部位を作る（組なし。木の繭など）
    bool   pairs;         // 組ごとに接続部位を作る
    int    pairCount;
};

SCG_FieldConst SCG_MakeFieldConst()
{
    SCG_FieldConst c;
    c.n = clamp((int)_GroupMemCount, 0, SCG_MAX_MEMBERS);
    c.lead = clamp((int)_GroupLeadIndex, 0, max(c.n - 1, 0));
    c.thickness = max(_GlueThickness, 0.0) + max(_GroupBulge, 0.0);
    // 一体感は 1 を超えて上げられる（全身繭で脇・股の合流を大きく丸める）
    c.blend = max(c.thickness * 0.3 * max(_GroupShellBlend, 0.0), 1e-5);
    // 接続部位の組が渡されていれば（全身繭）組ごとに接続部位を作り、代表からの放射はしない
    c.pairMode = _GroupBridgeCount > 0.5;
    c.radiusScale = clamp(_GroupRadiusScale, 0.25, 1.0);
    c.c0 = _GroupMemA[c.lead].xyz;
    c.h0 = max(length(_GroupMemB[c.lead].xyz), 1e-5);
    c.a0 = _GroupMemB[c.lead].xyz / c.h0;
    // 代表が骨なしなら放射状の接続部位も作らない
    c.radial = !c.pairMode && _GroupBridgeSpan > 0.0005 && _GroupMemA[c.lead].w > 0.0;
    c.pairs = c.pairMode && _GroupBridgeSpan > 0.0005 && c.n > 1;
    c.pairCount = min((int)_GroupBridgeCount, SCG_MAX_BRIDGES);
    return c;
}

// smooth-min 寄与 0 判定のマージン（m, 浮動小数誤差より大きく形状影響は無視可能）
#define SCG_SKIP_MARGIN 0.0001

// 部位＋線織面接続の統合距離場。軸射影の二乗補間（ya*ya, yb*yb）により ±Y 反転・90°交差時の符号反転と軸消滅を回避。
// allowSkip=true 時は距離下限 (d - best >= blend) を利用して遠方部位・接続部位の評価を省略（cap 要使用時は false で呼ぶ）。
float SCG_VolumeFieldC(float3 p, SCG_FieldConst fc, bool allowSkip, out float cap)
{
    float best = 1e6; cap = 0;
    [loop] for (int k = 0; k < SCG_MAX_MEMBERS; k++)
    {
        if (k >= fc.n) break;
        if (_GroupMemA[k].w <= 0.0) continue;   // 半径 0 以下の部位（骨なし）は存在しない扱い
        float3 ck = _GroupMemA[k].xyz;
        float hk = max(length(_GroupMemB[k].xyz), 1e-5);
        float3 ak = _GroupMemB[k].xyz / hk;
        float  rk = _GroupMemA[k].w * fc.radiusScale;
        float3 delta = p - ck;
        // 飛ばしてよい距離の境目（best < 1e5 = 最初の部位はもう計算済み）
        float skipAbove = (allowSkip && best < 1e5) ? best + fc.blend + SCG_SKIP_MARGIN : 1e30;
        float memberReach = skipAbove + hk + rk + fc.thickness;   // 中心からの距離がこれ以上なら飛ばせる
        if (skipAbove > 1e29 || dot(delta, delta) < memberReach * memberReach)
        {
            float y = dot(delta, ak);
            float ec;
            float d = SCG_RoundedSection(delta, y*y, rk, hk, fc.thickness,
                                         _GroupMemB[k].w, ec);
            SCG_UnionSection(d, ec, fc.blend, best, cap);
        }
        if (!fc.radial || k == fc.lead) continue;
        float3 segment = ck - fc.c0;
        float length2 = dot(segment, segment);
        // 両部位中心が一致しても連続補間
        float t = saturate(0.5 + dot(p - (fc.c0 + ck) * 0.5, segment) / max(length2, 0.0009));
        float3 bridgeCenter = lerp(fc.c0, ck, t);
        delta = p - bridgeCenter;
        float rr = lerp(_GroupMemA[fc.lead].w, _GroupMemA[k].w, t) * fc.radiusScale;
        float hh = lerp(fc.h0, hk, t);
        // 連続フェードで過長な接続部位を抑制
        float gap = max(length(segment) - _GroupMemA[fc.lead].w - _GroupMemA[k].w - fc.h0 - hk, 0.0);
        float gate = 1.0 - smoothstep(_GroupBridgeSpan, _GroupBridgeSpan + fc.thickness, gap);
        float extra = (1.0 - gate) * (length(segment) + rr + hh + fc.thickness);
        // 接続部位も下限で早期スキップ（SCG_PairBridge と同式）
        skipAbove = (allowSkip && best < 1e5) ? best + fc.blend + SCG_SKIP_MARGIN : 1e30;
        float bridgeReach = skipAbove - extra + rr + hh + fc.thickness;
        if (skipAbove < 1e29 && (bridgeReach <= 0.0 || dot(delta, delta) >= bridgeReach * bridgeReach)) continue;
        float ya = dot(delta, fc.a0), yb = dot(delta, ak);
        float yy = lerp(ya*ya, yb*yb, t);
        float ec;
        float bridgeD = SCG_RoundedSection(delta, yy, rr, hh, fc.thickness,
                                           lerp(_GroupMemB[fc.lead].w, _GroupMemB[k].w, t), ec);
        bridgeD += extra;
        SCG_UnionSection(bridgeD, ec, fc.blend, best, cap);
    }
    if (fc.pairs)
    {
        [loop] for (int j = 0; j < SCG_MAX_BRIDGES; j++)
        {
            if (j >= fc.pairCount) break;
            float4 pr = _GroupBridgePairs[j];
            int ia = clamp((int)pr.x, 0, fc.n - 1);
            int ib = clamp((int)pr.y, 0, fc.n - 1);
            if (ia == ib) continue;
            if (_GroupMemA[ia].w <= 0.0 || _GroupMemA[ib].w <= 0.0) continue;   // 骨なしの部位を含む接続部位は作らない
            float span = _GroupBridgeSpan * (pr.z > 0.0 ? pr.z : 1.0);
            float skipAbove = (allowSkip && best < 1e5) ? best + fc.blend + SCG_SKIP_MARGIN : 1e30;
            float pec;
            float pairD = SCG_PairBridge(p, ia, ib, span, fc.radiusScale, fc.thickness, pr.w, skipAbove, pec);
            if (pairD >= skipAbove) continue;   // 飛ばした（または寄与が 0 と分かった）接続部位
            SCG_UnionSection(pairD, pec, fc.blend, best, cap);
        }
    }
    return best;
}

// レイマーチ・法線・二分法用（距離だけを使う。遠い部位を飛ばす）
float SCG_VolumeDistanceC(float3 p, SCG_FieldConst fc)
{
    float cap;
    return SCG_VolumeFieldC(p, fc, true, cap);
}

// 全部位がカプセル（rounding >= 0.51 で補間後も > 0.5 を保証）なら cap = -1 固定となるため再評価を省略
bool SCG_AllCapsules(SCG_FieldConst fc)
{
    bool all = true;
    [loop] for (int k = 0; k < SCG_MAX_MEMBERS; k++)
    {
        if (k >= fc.n) break;
        if (_GroupMemA[k].w <= 0.0) continue;   // 骨なしの部位は距離場に入らない
        if (_GroupMemB[k].w < 0.51) { all = false; break; }
    }
    return all;
}

// グループ周囲の連続角度・軸重み付き歪曲高さ座標を構築（最近接切替ではなく連続場で補間）
void SCG_AxisWrap(float3 p, out float3 local, out float3 colX, out float3 colY)
{
    float3 baseX = unity_ObjectToWorld._m00_m10_m20;
    float3 baseY = unity_ObjectToWorld._m01_m11_m21;
    float3 baseZ = unity_ObjectToWorld._m02_m12_m22;
    float3 x = normalize(baseX), y = normalize(baseY), z = normalize(baseZ);
    float3 origin = _GroupWrapOrigin.w > 0.5 ? _GroupWrapOrigin.xyz : _GroupCylA.xyz;
    float3 delta = p - origin;
    float weightSum = 0, heightSum = 0;
    float3 directionSum = 0;
    float width = max(_GroupAxisBlend, 0.025);
    [loop] for (int k = 0; k < SCG_MAX_MEMBERS; k++)
    {
        if (k >= (int)_GroupMemCount) break;
        if (_GroupMemA[k].w <= 0.0) continue;   // 半径 0 以下の部位（骨なし）は巻きの向きに加えない
        float hh = max(length(_GroupMemB[k].xyz), 1e-5);
        float3 axis = _GroupMemB[k].xyz / hh;
        float3 dk = p - _GroupMemA[k].xyz;
        float off = dot(dk, axis);
        float3 radial = dk - axis * off;
        float outside = max(abs(off) - hh, 0.0);
        float distance2 = dot(radial, radial) + outside * outside;
        float weight = 1.0 / max(distance2 + width * width, 1e-4);
        weight *= weight;
        // 軸の二乗射影により axis / -axis が等価。直交軸での折れ防止に共有方向 y を混合
        float3 guide = normalize(y * 0.35 + axis * dot(axis, y) * 0.65);
        // 接続部位ペア指定あり時は部位境界の高さ段差（継ぎ目）を防ぐため共通原点から高さを計測
        heightSum += dot(_GroupBridgeCount > 0.5 ? delta : dk, guide) * weight;
        directionSum += guide * weight;
        weightSum += weight;
    }
    float follow = saturate(_GroupAxisFollow);
    float height = lerp(dot(delta, y), heightSum / max(weightSum, 1e-6), follow);
    float3 direction = normalize(lerp(y, directionSum / max(weightSum, 1e-6), follow));
    // 膨張殻でも帯の画面周波数が倍増しないよう heightScale で高さを正規化
    float heightScale = length(baseY) + 2.0 * (max(_GlueThickness, 0.0) + max(_GroupBulge, 0.0));
    local = float3(dot(delta, x) / max(length(baseX), 1e-4),
                   height / max(heightScale, 1e-4),
                   dot(delta, z) / max(length(baseZ), 1e-4));
    colX = baseX;
    colY = direction * length(baseY);
#if defined(SC_COCOON_SHEET_STYLE) && defined(SC_SURFACE_NET)
    // 蜘蛛の巣ドレープ風は h = local.y × |colY| で実際の高さ m に戻すので、local.y を割った
    // heightScale を長さにする（繭の帯は colY の向きしか使わないので影響なし）
    colY = direction * heightScale;
#endif
}

// ---- 隠蔽 quad カリング（SCG_QuadHidden）----
// 2x2 quad の 4 画素＋周囲 1 画素（計 4x4 画素中心）がすべて箱入口より手前の不透明深度に隠れていれば quad 全体を discard。
// 全 4 画素が同一の 16 点を同一式で評価するため fwidth 破壊を起こさず、周囲 1px 拡張により
// MSAA（4x 最大 0.40px / 8x 最大 0.62px ずれ）の直線輪郭でもサンプル点欠落を防ぐ。
// 画素中心 pix（片目画素番号 + 0.5）の遮蔽判定（1=隠蔽, 0=可視）
float SCG_DepthHiddenAt(float2 pix, float2 texel, bool flipY, float3 ro, float3 halfBox)
{
    float2 uv = pix * texel;
    if (flipY) uv.y = 1.0 - uv.y;
    float raw = SC_SAMPLE_DEPTH_LOD(SC_DEPTH_UV(saturate(uv)));
    bool hasSurface = SC_HasDepth(raw);                  // 空（面が無い）は隠れていない
    float eyeZ = LinearEyeDepth(raw);
    // 画素中心の視線復元（視線深度 1m あたりの進み。SC_ViewPosAt と同一の逆射影）
    float2 ndc = float2(uv.x * 2.0 - 1.0, (uv.y * 2.0 - 1.0) * _ProjectionParams.x);
    float3 vdir = float3((ndc.x + UNITY_MATRIX_P._m02) / UNITY_MATRIX_P._m00,
                         (ndc.y + UNITY_MATRIX_P._m12) / UNITY_MATRIX_P._m11, -1.0);
    float3 wdir = mul((float3x3)UNITY_MATRIX_I_V, vdir);
    float3 od = mul((float3x3)unity_WorldToObject, wdir);
    float3 sd = float3(od.x >= 0 ? 1 : -1, od.y >= 0 ? 1 : -1, od.z >= 0 ? 1 : -1) * max(abs(od), 1e-7);
    float3 ta = (-halfBox - ro) / sd, tb = (halfBox - ro) / sd;
    float3 lo = min(ta, tb);
    float zStart = max(lo.x, max(lo.y, lo.z));         // 箱に入る視線深度
    float len = length(wdir);                          // 視線深度 → レイに沿った距離
    // 余裕は 1% + 1 cm。画面の外の画素は「隠れていない」扱い
    bool hidden = hasSurface && all(uv >= 0.0) && all(uv <= 1.0)
               && eyeZ * len * 1.01 + 0.01 <= max(zStart * len, 0.0001);
    return hidden ? 1.0 : 0.0;
}

// svPos = SV_Position.xy, screenUV = 補間済み片目画面 UV（Viewport ずれ・上下反転照合用）
bool SCG_QuadHidden(float2 svPos, float2 screenUV, float3 ro, float3 halfBox)
{
    float2 texel = SC_EyeTexelSize();
    float2 eyeSize = round(1.0 / texel);
    float2 depthSize = _CameraDepthTexture_TexelSize.zw;
#if defined(UNITY_SINGLE_PASS_STEREO)
    depthSize.x *= 0.5;                        // double-wide は両目で 1 枚
#endif
    if (any(abs(depthSize - eyeSize) > 0.5)) return false;   // このカメラの深度テクスチャではない（無い・別の大きさ）
    float2 p = svPos;                          // 画素の中心（x.5）
#if defined(UNITY_SINGLE_PASS_STEREO)
    p.x -= unity_StereoEyeIndex * eyeSize.x;   // 片目の中の番号へ
#endif
    float2 base = floor(p * 0.5) * 2.0;        // quad の左上の画素の番号（4 画素で同じ値）
    // 画素の番号 → 画面 UV（ComputeNonStereoScreenPos と同じ向き。RT への描画は上下が逆）
#if UNITY_UV_STARTS_AT_TOP
    bool flipY = _ProjectionParams.x > 0.0;
#else
    bool flipY = _ProjectionParams.x < 0.0;
#endif
    // 自画素の SV_Position 由来 UV と補間済み screenUV が半画素以上ずれる場合（Viewport ずれ等）は無効化
    float2 uvSelf = (floor(p) + 0.5) * texel;
    if (flipY) uvSelf.y = 1.0 - uvSelf.y;
    if (any(abs(uvSelf - screenUV) >= 0.5 * texel)) return false;
    // 自画素が可視なら全 16 点隠蔽はあり得ないため 1 点判定で抜ける
    bool allHidden = false;
    [branch] if (SCG_DepthHiddenAt(floor(p) + 0.5, texel, flipY, ro, halfBox) > 0.5)
    {
        // FXC がループ内早期 return を誤最適化して全破棄するのを防ぐため 16 点合算後に判定
        float n = 0.0;
        [unroll] for (int j = 0; j < 4; j++)
            [unroll] for (int i = 0; i < 4; i++)
                n += SCG_DepthHiddenAt(base + float2(i, j) - 0.5, texel, flipY, ro, halfBox);   // base-1 .. base+2 の画素中心
        allHidden = n > 15.5;
    }
    return allHidden;
}

// svPos = SV_Position.xy（隠れた quad を捨てる SCG_QuadHidden に使う）
// depthOnly = true で不透明度だけを求め、色・光の計算を省く（GROUP_SHELL_DEPTH 用）
fixed4 SCG_ShadeGroupShell(float2 screenUV, float3 worldDir, float2 svPos, bool depthOnly, out float rawOut)
{
    rawOut = 0;
    float3 origin = _WorldSpaceCameraPos;
    float3 ray = normalize(worldDir);
    float3 forward = -UNITY_MATRIX_V[2].xyz;
    if (unity_OrthoParams.w > 0.5)
    {
        origin += worldDir - forward * dot(worldDir, forward);
        ray = forward;
    }
    float3 ro = mul(unity_WorldToObject, float4(origin, 1)).xyz;
    float3 rd = mul((float3x3)unity_WorldToObject, ray);
    float3 safeD = float3(rd.x >= 0 ? 1 : -1, rd.y >= 0 ? 1 : -1, rd.z >= 0 ? 1 : -1)
                 * max(abs(rd), 1e-7);
    float3 halfBox = SCG_BoxHalf();
    float3 ta = (-halfBox - ro) / safeD;
    float3 tb = ( halfBox - ro) / safeD;
    float3 lo = min(ta, tb), hi = max(ta, tb);
    float start = max(max(lo.x, max(lo.y, lo.z)), 0.0001);
    float end = min(hi.x, min(hi.y, hi.z));
    // 不透明物の背後に完全隠蔽された quad をレイマーチ前に discard（_GroupDepthCut=0・鏡・平行投影時はスキップ）。
    // 注意: 途中の早期 return（色返却）へ書き換えると GPU ハング（デバイス消失）を起こすため、状態保持または discard を維持すること。
    [branch] if (_GroupDepthCut > 0.5 && unity_OrthoParams.w < 0.5 && !SC_IsInMirror())
    {
        if (SCG_QuadHidden(svPos, screenUV, ro, halfBox)) discard;
    }
    if (end <= start) discard;
    // 距離場の、画素の中で変わらない値は最初に 1 回だけ作る（SCG_FieldConst）
    SCG_FieldConst fc = SCG_MakeFieldConst();
    float t = start;
    float d = SCG_VolumeDistanceC(origin + ray * t, fc);
    bool inside = d < 0;
    bool hit = false;
    // 両目一致・固定ワールド許容値でマーチング（遠距離時はモノラルカメラ距離に応じて _GroupMarchStepsFar へ減衰）
    float3 boxCenter = float3(unity_ObjectToWorld._m03, unity_ObjectToWorld._m13, unity_ObjectToWorld._m23);
    float camDist = distance(SC_MonoCameraPos(), boxCenter);
    float farT = saturate((camDist - _GroupMarchFarStart) / max(_GroupMarchFarEnd - _GroupMarchFarStart, 1e-3));
    float stepsF = lerp(_GroupMarchSteps, min(_GroupMarchStepsFar, _GroupMarchSteps), farT);
    int marchSteps = clamp((int)stepsF, 32, 160);
    [loop] for (int step = 0; step < 160; step++)
    {
        if (step >= marchSteps) break;
        if (abs(d) < 0.0004) { hit = true; break; }
        float oldT = t, oldD = d;
        // 歩幅 = |d| * 0.7（符号反転時は直下の二分法で交点を精緻化）
        t += max(abs(d) * 0.7, 0.00015);
        if (t > end) break;
        d = SCG_VolumeDistanceC(origin + ray * t, fc);
        if (oldD * d < 0.0)
        {
            // 符号反転区間を二分法で精緻化（斜め線織面の接続距離場は保守的近似のため）
            float a = oldT, b = t;
            [unroll] for (int k = 0; k < 6; k++)
            {
                float mid = (a + b) * 0.5;
                float md = SCG_VolumeDistanceC(origin + ray * mid, fc);
                if (oldD * md > 0) a = mid; else b = mid;
            }
            t = (a + b) * 0.5; hit = true; break;
        }
    }
    if (!hit) discard;
    float3 wp = origin + ray * t;
    float e = 0.001;
    // 正四面体 4 点勾配による法線算出（距離場評価 4 回）
    const float2 kk = float2(1.0, -1.0);
    float3 n = kk.xyy * SCG_VolumeDistanceC(wp + kk.xyy * e, fc)
             + kk.yyx * SCG_VolumeDistanceC(wp + kk.yyx * e, fc)
             + kk.yxy * SCG_VolumeDistanceC(wp + kk.yxy * e, fc)
             + kk.xxx * SCG_VolumeDistanceC(wp + kk.xxx * e, fc);
    n = dot(n,n) > 1e-12 ? normalize(n) : -ray;
    if (inside) n = -n;
    // 巻きの端のほつれ（全カプセル時は cap = -1 定数で再評価を省略）
    float edge;
    [branch] if (SCG_AllCapsules(fc))
    {
        edge = saturate(1.0 / max(_GooEdgeFray, 0.002));
    }
    else
    {
        float cap; SCG_VolumeFieldC(wp, fc, false, cap);
        edge = saturate(-cap / max(_GooEdgeFray, 0.002));
    }
    float3 wrap, colX, colY;
    SCG_AxisWrap(wp, wrap, colX, colY);
    float capWeight = 0.0;
#if !(defined(SC_COCOON_SHEET_STYLE) && defined(SC_SURFACE_NET))
    capWeight = smoothstep(0.3, 0.8, abs(dot(n, normalize(colY))));
#endif
    // 端の蓋が効く画素（capWeight > 0）は lerp(color.a, capAlpha, capWeight) が color.a より下がり得るため、
    // depthOnly でも途中打ち切り（earlyStop）を無効にする。
    bool   earlyStop = depthOnly && (capWeight <= 0.0);
    fixed4 color     = SC_ShadeCocoonAtExUnclippedStop(wrap, wp, n, colX, colY, edge,
                                                       earlyStop, SCG_SHELL_DEPTH_ALPHA + 1e-5, depthOnly);
    // 軸端の開口部を共有平面織りで閉じる（円筒 UV 破綻回避。SC_SURFACE_NET 時は模様が端まで続くため省略）
#if !(defined(SC_COCOON_SHEET_STYLE) && defined(SC_SURFACE_NET))
    {
        float3 planeX = normalize(unity_ObjectToWorld._m00_m10_m20);
        float3 planeZ = normalize(unity_ObjectToWorld._m02_m12_m22);
        float2 capUV = wrap.xz * 0.65 + 0.5;
        // 画面微分（fwidth）は分岐の外で全画素が計算する（分岐の中では隣の画素の値が無いことがある）
        float2 capAA = fwidth(capUV);
        float alpha;
        // capWeight == 0 の面では蓋織り 2 層評価を省略（capAA を分岐条件に含め、コンパイラによる fwidth の分岐内移動を阻止）
        [branch] if (capWeight > 0.0 && capAA.x + capAA.y < 1e30)
        {
            // 同質粘液帯を 2 方向交差で重ね、平坦な蓋にせず繊維の隙間を残す
            fixed4 capA = SC_CompositeGooUnclippedStop(capUV, n, planeX, planeZ, wp,
                                        capAA, false, false, false, 1.0, false, 2.0, depthOnly);
            fixed4 capB = SC_CompositeGooUnclippedStop(float2(capUV.y, -capUV.x) + 0.173,
                                        n, planeZ, -planeX, wp,
                                        capAA.yx, false, false, false, 1.0, false, 2.0, depthOnly);
            float capAlpha = capA.a + capB.a * (1.0 - capA.a);
            alpha = lerp(color.a, capAlpha, capWeight);
            if (!depthOnly)
            {
                float3 capPremul = capA.rgb * capA.a + capB.rgb * capB.a * (1.0 - capA.a);
                color.rgb = lerp(color.rgb * color.a, capPremul, capWeight) / max(alpha, 1e-5);
            }
        }
        else
        {
            alpha = color.a;
            if (!depthOnly) color.rgb = (color.rgb * color.a) / max(alpha, 1e-5);
        }
        color.a = alpha;
    }
#endif
    // ほぼ透明な所は捨てる（深度パスは呼び出し側が 0.5 で捨てるので不要）。
    if (!depthOnly) clip(color.a - 0.06);
    float4 cp = UnityWorldToClipPos(wp);
    rawOut = cp.z / cp.w;
    #if defined(SHADER_API_GLCORE) || defined(SHADER_API_GLES) || defined(SHADER_API_GLES3)
        rawOut = rawOut * 0.5 + 0.5;
    #endif
    return color;
}
#endif
