#ifndef SPIDERCOCOON_GROUP_INCLUDED
#define SPIDERCOCOON_GROUP_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Group.cginc
// 近くにある巻き付き繭（CocoonDecal）どうしを「1 つの繭」として描く仕組み。
//
// ■ 何をしているか（シェーダー初心者向け）
//   シェーダーは「自分の箱」のことしか知らないので、近くの繭との関係は
//   Udon（CocoonGroupLinker）が毎フレーム MaterialPropertyBlock で渡す。
//     ・くっついた繭（両手首を合わせた・手を胸に当てた・両足をそろえた等）を
//       1 グループにまとめる
//     ・初回は最大の繭を代表にし、結合中はその代表を保持する。
//       代表だけが仲間全員の円筒の中の体表を描く（まとめ繭無効時）。
//       描く範囲は「仲間それぞれの円筒の和」だけなので、繭の無い部位
//       （骨盤・頭など）は元になる体表として選ばない。
//       まとめ繭有効時は GroupShell のワールド座標の円筒と、繭同士の接続部位を使う。
//     ・帯の向き（巻き座標）だけをグループで共通にする。軸は代表の軸、位置は
//       大きい繭ほど強く引き寄せた重み付き平均（_GroupCylA）。帯が繭をまたいで
//       同じ向きに走る。GroupShell の AxisWrap で高さを各部位の軸に沿わせる。
//     ・代表以外の繭は描かない（代表に任せる）。描く箱が 1 つなので、
//       繭どうしの継ぎ目や二重描きが起きない
//   グループに入っていない繭（_GroupRole=0）は従来どおり自分の円筒だけを巻く。
//
// 前提: _ProjectRange / _GlueThickness が宣言済み（CocoonDecal.shader の CGINCLUDE）
// ---------------------------------------------------------------------------

// ---- CocoonGroupLinker が MaterialPropertyBlock で渡す（Properties には書かない） ----
float  _GroupRole;      // 0 = 単独 / 1 = 代表（まとめて描く）/ -1 = 代表に任せて描かない
float4 _GroupCylA;      // 巻き座標の軸: xyz = 軸が通る点（world）, w = 仲間全員を包む半径（m）
float4 _GroupCylB;      // xyz = 軸方向 × 半分の高さ（world）
float4 _GroupBoxHalf;   // 代表の箱を広げた半サイズ（オブジェクト空間。仲間全員を包む大きさ）

// 仲間それぞれの円筒（代表のときだけ使う。描く範囲はこれらの和）
#define SCG_MAX_MEMBERS 16
float4 _GroupMemA[SCG_MAX_MEMBERS];   // xyz = 中心（world）, w = 半径（m）
float4 _GroupMemB[SCG_MAX_MEMBERS];   // xyz = 軸方向 × 半分の高さ（world）
                                      // w = 端の丸め 0..1（0 = 端が平らな円筒＝従来。
                                      //     1 = カプセル＝端が半球。全身繭の頭・手足用。
                                      //     木の繭の CocoonGroupLinker は 0 を渡す）
float  _GroupMemCount;

// 「繭同士の接続部位」を作る部位の組の一覧。接続部位は、1 つのまとめ繭の中で 2 つの部位（腿と腿など）の
// あいだを繭の外皮で埋めて継ぎ目なくつなぐ部分で、別々のまとめ繭どうしをつなぐものではない。
// 全身繭では Udon が「どの部位同士を接続部位でつなぐか」を渡す（腿↔腿、胴↔上腕など）。
//   x = 部位 a の番号, y = 部位 b の番号（_GroupMemA/B の添字）
//   z = この組だけの「つなぐ距離」の倍率（0 なら _GroupBridgeSpan そのまま）
//   w = 接続部位の形の絞り（0 = 従来どおり。> 0 = 接続部位の半径をこの倍率にし、半分の高さを
//       「短いほうの部位の半分の高さ × _GroupBridgeHeightScale」にする。
//       前腕↔胴を 0.5 にすると、手首までのマントではなく細い膜になる）
// _GroupBridgeCount が 0 のとき（CocoonGroupLinker の木の繭など）は従来どおり
// 代表（_GroupLeadIndex）から他の全部位へ放射状に接続部位を作る。
#define SCG_MAX_BRIDGES 16
float4 _GroupBridgePairs[SCG_MAX_BRIDGES];
float  _GroupBridgeCount;
// 名前の Bridge（_GroupBridgePairs / _GroupBridgeCount / _GroupBridgeSpan / _GroupBridgeHeightScale）は
// 繭同士の接続部位のこと。マテリアルのプロパティ名で、作成済みのマテリアルと、MaterialPropertyBlock で
// 値を渡す Udon（CocoonGroupLinker やワールドのスクリプト）が名前で参照しているので変えない。

// ---- マテリアル ----
float _GroupBulge;     // grouped shell thickness beyond the original glue (m)
float _GroupBridgeSpan; // maximum extra span of taut silk between supported body parts
float _GroupShellBlend; // smooth union of neighbouring inflated surfaces
float _GooEdgeFray;     // 巻きの端のほつれ幅（m。0 でほつれ無し）
float _WrapFacing;      // 体表の向きで他の部位を除くしきい値（-1 で無効）
float _WrapFrontOnly;   // 軸よりカメラ側の面だけ巻くしきい値（-1 で無効）

bool SCG_Hidden() { return _GroupRole < -0.5; }
bool SCG_Lead()   { return _GroupRole >  0.5; }

// 点 p から円筒（中心 c・軸方向×半分の高さ h・半径 r）表面までの
// 符号付き距離（m。負=内側）。rounding = 端の丸め（_GroupMemB.w）。
// 0 は端が平ら（従来）、1 はカプセル（端が半球）、途中は 2 つの距離を混ぜる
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

// 描く範囲までの距離（代表のときだけ意味を持つ）。範囲は仲間それぞれの円筒の和で、
// 単独のときの体表の選択範囲と同じ。まとめ繭の最終描画範囲は厚み分だけ広がる
float SCG_GroupSD(float3 p)
{
    int   n = (int)_GroupMemCount;
    float d = 1e3;
    [loop]
    for (int k = 0; k < SCG_MAX_MEMBERS; ++k)
    {
        if (k >= n) break;
        if (_GroupMemA[k].w <= 0.0) continue;   // 半径 0 以下の部位（骨なし）は存在しない扱い
        d = min(d, SCG_CylinderSD(p, _GroupMemA[k].xyz, _GroupMemB[k].xyz, _GroupMemA[k].w, _GroupMemB[k].w));
    }
    return d;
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

// 点 p を巻いている骨の軸（単独は自分、代表は p を一番内側に含む仲間の軸）
void SCG_OwnerAxis(float3 p, out float3 c, out float3 ax)
{
    if (SCG_Lead())
    {
        SCG_GroupSDAndAxis(p, c, ax);
        return;
    }
    c  = float3(unity_ObjectToWorld._m03, unity_ObjectToWorld._m13, unity_ObjectToWorld._m23);
    ax = normalize(float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21));
}

// 体表の向き n（カメラ側を向いた世界法線）が、巻いている骨の軸から見て外向きか。
// 自分の手足の表面は軸から外を向く（内積≒1）。輪の中に入り込んだ別の部位
// （腕の内側・隣の腿など）の、こちらを向いた面は内向き（内積<0）になるので除ける
bool SCG_FacingOK(float3 p, float3 n)
{
    float3 c, ax;
    SCG_OwnerAxis(p, c, ax);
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

// 点 p が巻いている骨の軸よりカメラ側にあるか（_WrapFrontOnly。-1 で無効）。
// 左右の目で判定が割れないよう両目の中点を使い、軸に沿った視線ではしきい値を緩める
bool SCG_FrontSideOK(float3 p)
{
    if (_WrapFrontOnly <= -0.999) return true;
    float3 c, ax;
    SCG_OwnerAxis(p, c, ax);
    return SCG_FrontSideOKAt(p, c, ax);
}

// 代表のときは、まとめた繭を包む大きさまで箱を広げる（頂点シェーダーと
// フラグメントの箱判定で共用。オブジェクト空間の半サイズ）
float3 SCG_BoxHalf()
{
    if (!SCG_Lead()) return float3(0.5, 0.5, 0.5);
    float3 scale = float3(length(unity_ObjectToWorld._m00_m10_m20),
                          length(unity_ObjectToWorld._m01_m11_m21),
                          length(unity_ObjectToWorld._m02_m12_m22));
    float padding = (_GroupBulge > 0.0005) ? (max(_GlueThickness, 0.0) + _GroupBulge) * 1.3 : 0.0;
    return max(_GroupBoxHalf.xyz, 0.5) + padding / max(scale, 1e-4);
}

// 巻き座標（帯の角度・高さ）の原点。代表のときは「まとめた繭の円筒の中心」へずらす
// （軸は代表と同じなので平行移動だけでよい）。ずらさないと、代表から離れた仲間
// （両足の片方など）の上では角度がほとんど変わらず、帯が横倒しの縞になってしまう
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
