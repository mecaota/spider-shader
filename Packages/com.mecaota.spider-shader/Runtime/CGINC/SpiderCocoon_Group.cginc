#ifndef SPIDERCOCOON_GROUP_INCLUDED
#define SPIDERCOCOON_GROUP_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Group.cginc
// 近接 CocoonDecal 群の統合描画（Udon: CocoonGroupLinker が MPB で設定）。
//
//   - _GroupRole =  0 : 単独描画（自身の円筒のみ）
//   - _GroupRole =  1 : 代表描画（仲間円筒 _GroupMemA/B の和、まとめ繭有効時は GroupShell 形状）。
//                       巻き座標原点を _GroupCylA へ揃え継ぎ目・二重描画を防止。
//   - _GroupRole = -1 : 非表示（代表へ委譲）
// 前提: _ProjectRange / _GlueThickness 宣言済み（CocoonDecal.shader の CGINCLUDE）
// ---------------------------------------------------------------------------

// ---- CocoonGroupLinker が MaterialPropertyBlock で設定（Properties 非記述） ----
float  _GroupRole;      // 0 = 単独 / 1 = 代表（まとめて描く）/ -1 = 代表に任せて描かない
float4 _GroupCylA;      // 巻き座標の軸: xyz = 軸が通る点（world）, w = 仲間全員を包む半径（m）
float4 _GroupBoxHalf;   // 代表の箱を広げた半サイズ（オブジェクト空間。仲間全員を包む大きさ）

// 仲間それぞれの円筒（代表のときだけ使う。描く範囲はこれらの和）
#define SCG_MAX_MEMBERS 16
float4 _GroupMemA[SCG_MAX_MEMBERS];   // xyz = 中心（world）, w = 半径（m）
float4 _GroupMemB[SCG_MAX_MEMBERS];   // xyz = 軸方向 × 半分の高さ（world）
                                      // w = 端の丸め 0..1（0=平端円筒, 1=カプセル半球）
float  _GroupMemCount;

// 同一まとめ繭内の部位間を接続部位でつなぐペア一覧（未指定 _GroupBridgeCount=0 時は代表から全部位へ放射接続）。
//   x, y : 部位インデックス（_GroupMemA/B）
//   z    : つなぐ隙間許容の倍率（0 で _GroupBridgeSpan そのまま）
//   w    : 形状絞り（0=通常補間, >0=半径にこの倍率・半高を短い方の半高×_GroupBridgeHeightScale へ制限）
#define SCG_MAX_BRIDGES 16
float4 _GroupBridgePairs[SCG_MAX_BRIDGES];
float  _GroupBridgeCount;
// ※ Bridge 命名は既存マテリアル／MPB（CocoonGroupLinker 等）との互換性維持のため変更しない。

// ---- マテリアル ----
float _GroupBulge;     // 元 glue に上乗せするまとめ繭の厚み (m)
float _GroupBridgeSpan; // 部位間を張る接続部位の最大隙間許容 (m)
float _GroupShellBlend; // 近接膨張面の smooth-union 結合幅
float _GooEdgeFray;     // 巻きの端のほつれ幅（m。0 でほつれ無し）
float _WrapFacing;      // 体表の向きで他の部位を除くしきい値（-1 で無効）
float _WrapFrontOnly;   // 軸よりカメラ側の面だけ巻くしきい値（-1 で無効）

bool SCG_Hidden() { return _GroupRole < -0.5; }
bool SCG_Lead()   { return _GroupRole >  0.5; }

// 点 p から円筒（中心 c, 軸×半高 h, 半径 r）までの符号付き距離（m, 負=内側）。
// rounding（_GroupMemB.w）: 0=平端円筒, 1=カプセル。
float SCG_CylinderSD(float3 p, float3 c, float3 h, float r, float rounding)
{
    float  hh  = length(h);
    float3 ax  = h / max(hh, 1e-6);
    float3 d   = p - c;
    float  y   = dot(d, ax);
    float  radial = length(d - ax * y);
    float2 q   = float2(radial - r, abs(y) - hh);
    float  flatD    = min(max(q.x, q.y), 0.0) + length(max(q, 0.0));
    float  capsuleD = length(float2(radial, max(q.y, 0.0))) - r;
    return lerp(flatD, capsuleD, saturate(rounding));
}

// 描く範囲までの距離と、一番内側に含む仲間の軸を 1 回のループで求める（代表用）
float SCG_GroupSDAndAxis(float3 p, out float3 c, out float3 ax)
{
    c  = float3(unity_ObjectToWorld._m03, unity_ObjectToWorld._m13, unity_ObjectToWorld._m23);
    ax = normalize(float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21));
    int   n    = (int)_GroupMemCount;
    float best = 1e3;
    [loop]
    for (int k = 0; k < SCG_MAX_MEMBERS; ++k)
    {
        if (k >= n) break;
        if (_GroupMemA[k].w <= 0.0) continue;   // 半径 0 以下の部位（骨なし）は存在しない扱い
        float d = SCG_CylinderSD(p, _GroupMemA[k].xyz, _GroupMemB[k].xyz, _GroupMemA[k].w, _GroupMemB[k].w);
        if (d < best)
        {
            best = d;
            c    = _GroupMemA[k].xyz;
            float hl = length(_GroupMemB[k].xyz);
            ax = (hl > 1e-6) ? _GroupMemB[k].xyz / hl : ax;
        }
    }
    return best;
}

// 描く範囲までの距離（代表時のみ有効。仲間円筒の和）
float SCG_GroupSD(float3 p)
{
    float3 c, ax;
    return SCG_GroupSDAndAxis(p, c, ax);
}

// 体表法線 n（カメラ側）が巻いている骨軸から外向きかを判定し、輪内に入り込んだ他部位の誤巻き込みを除外
bool SCG_FacingOKAt(float3 p, float3 n, float3 c, float3 ax)
{
    float3 d   = p - c;
    float3 rad = d - ax * dot(d, ax);
    float  l   = length(rad);
    if (l < 1e-4) return true;
    return dot(n, rad / l) >= _WrapFacing;
}

// 軸 (c, ax) に対するカメラの垂直方向と、軸沿い視線で緩めたしきい値（判定不要なら false）
bool SCG_FrontSideSetup(float3 c, float3 ax, out float3 vcDir, out float th)
{
    vcDir = float3(0.0, 0.0, 0.0);
    th    = -1.0;
    if (_WrapFrontOnly <= -0.999) return false;
    float3 cam = SC_MonoCameraPos() - c;
    float3 vc  = cam - ax * dot(cam, ax);
    float  lc  = length(vc);
    if (lc < 1e-4) return false;
    float s = lc / max(length(cam), 1e-4);
    th = lerp(-1.0, _WrapFrontOnly, saturate((s - 0.05) / 0.15));
    if (th <= -0.999) return false;
    vcDir = vc / lc;
    return true;
}

bool SCG_FrontSideTest(float3 p, float3 c, float3 ax, float3 vcDir, float th)
{
    float3 d   = p - c;
    float3 rad = d - ax * dot(d, ax);
    float  lr  = length(rad);
    if (lr < 1e-4) return true;
    return dot(rad / lr, vcDir) >= th;
}

bool SCG_FrontSideOKAt(float3 p, float3 c, float3 ax)
{
    float3 vcDir;
    float  th;
    if (!SCG_FrontSideSetup(c, ax, vcDir, th)) return true;
    return SCG_FrontSideTest(p, c, ax, vcDir, th);
}

// 代表時に仲間全員を包むオブジェクト空間半サイズ（頂点・フラグメントの箱判定で共用）
float3 SCG_BoxHalf()
{
    if (!SCG_Lead()) return float3(0.5, 0.5, 0.5);
    float3 scale = float3(length(unity_ObjectToWorld._m00_m10_m20),
                          length(unity_ObjectToWorld._m01_m11_m21),
                          length(unity_ObjectToWorld._m02_m12_m22));
    float padding = (_GroupBulge > 0.0005) ? (max(_GlueThickness, 0.0) + _GroupBulge) * 1.3 : 0.0;
    return max(_GroupBoxHalf.xyz, 0.5) + padding / max(scale, 1e-4);
}

// 巻き座標原点（代表時は _GroupCylA へ平行移動し、代表から離れた部位での角度停滞・縞化を防止）
float3 SCG_WrapLocal(float3 localPos)
{
    if (!SCG_Lead()) return localPos;
    float3 center = mul(unity_WorldToObject, float4(_GroupCylA.xyz, 1.0)).xyz;
    return localPos - center;
}

// 巻きの端からの深さ 0..1（ほつれ用）。sd は境界までの距離（m, 負=内側）
float SCG_Edge01(float sd)
{
    return saturate(-sd / max(_GooEdgeFray, 1e-4));
}

#endif // SPIDERCOCOON_GROUP_INCLUDED
