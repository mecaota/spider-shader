#ifndef SPIDERCOCOON_VISIONJACK_INCLUDED
#define SPIDERCOCOON_VISIONJACK_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_VisionJack.cginc
// 視界ジャック（包まれ演出）の共通実装（Cocoon.shader / CocoonDecal.shader）。
//
// 仕様・深度契約:
//   - カメラ（VR は両目の中点）がオブジェクト空間円筒内に入ると、紡錘形楕円体の内壁を
//     実深度 SV_Depth + ZTest LEqual で描画し、壁より手前の自分の体等をハードウェア Z テストで保護。
//   - 深度パス: ColorMask 0 / ZWrite On / Cull Front。SC_JACK_DEPTH_SOLID_ALPHA 以上のみ深度書込（ステンシル不書込）。
//   - 色パス  : ZWrite Off / ZTest LEqual / Cull Front / Stencil [_StencilRef]（既定 128）Replace。
//   - 頂点    : 発火時はメッシュ ×100 拡大（近クリップ穴空き防止）、非発火時は縮退。
//
// 前提 include: SpiderCocoon_Noise → Common（SC_IsInMirror / SC_MonoCameraPos）→ Thread → Lighting
//               → SpiderGoo_Shading → SpiderCocoon_Goo（SC_ShadeCocoonAt / SC_CocoonAlphaAt）→ 本ファイル
//               （Cocoon.shader は SpiderCocoon_Core.cginc 経由）
// ---------------------------------------------------------------------------

// 内壁の深度を書く不透明度の境目。0.9 未満の膜や帯は（ほぼ不透明に見える膜もこの範囲）、奥の蜘蛛の巣や糸を遮らない。
#define SC_JACK_DEPTH_SOLID_ALPHA 0.9

// 発火判定（radius / height はオブジェクト空間の円筒しきい値）。
// ステレオ両目での判定不一致を防ぐため SC_MonoCameraPos を使用。
// 制限: ミラーは目別反射カメラでモノ描画されるため _VisionJackInMirror=1 かつ境界跨ぎ時は左右差が生じ得る。
bool SC_VisionJackActiveEx(float radius, float height)
{
    if (_VisionJackEnable < 0.5) return false;
    if (SC_IsInMirror() && _VisionJackInMirror < 0.5) return false;
    float3 camOS = mul(unity_WorldToObject, float4(SC_MonoCameraPos(), 1.0)).xyz;
    return (length(camOS.xz) < radius) && (abs(camOS.y) < height);
}

// 本体 Cocoon 用の発火判定（専用プロパティを束ねただけの別名）
bool SC_VisionJackActive()
{
    return SC_VisionJackActiveEx(_VisionJackRadius, _VisionJackHeight);
}

// ワールド点 wp の実深度（Zバッファ値）を求める。カメラの真横〜後ろ（clipPos.w <= 1e-4）は最前面。
float SC_ClipDepth(float3 wp)
{
    float4 clipPos = UnityWorldToClipPos(wp);
    if (clipPos.w <= 1e-4) return UNITY_NEAR_CLIP_VALUE;
    float zBuf = clipPos.z / clipPos.w;
#if !defined(UNITY_REVERSED_Z)
    zBuf = zBuf * 0.5 + 0.5;   // OpenGL系: クリップz(-1..1)→深度(0..1)
#endif
    return saturate(zBuf);     // 近クリップより手前は最前面へクランプ
}

// 繭の内壁の位置を求める（色パス SC_VisionJackWallShade と深度パス SC_VisionJackWallSolid の共通部分）。
//   worldDir        : カメラ→ピクセルのワールドレイ（頂点から補間した非正規化ベクトル）
//   wallRadius      : 内壁楕円体の半径（オブジェクト空間）
//   wallHalfHeight  : 内壁が上下に閉じるまでの半高（オブジェクト空間）
//   outDepth        : 壁の実深度（Zバッファ値）を書き出す
//   lpOut / wpOut / nInW : 壁の点（ローカル / ワールド）と、内向きの法線（ワールド。塗りにはこの符号反転を渡す）
void SC_VisionJackWallHit(float3 worldDir, float wallRadius, float wallHalfHeight,
                          out float outDepth, out float3 lpOut, out float3 wpOut, out float3 nInW)
{
    // 交差先は無限円筒ではなく「上下が閉じた紡錘形（楕円体）」。
    // 上下に遠ざかるほど糸のリングの半径が縮み、極で 0 に収束して閉じる。
    // レイはピクセルごとの実視線（VRでは目ごとの位置から）を使う。壁はワールドに
    // 固定された実寸の面なので、左右の目は同じ壁を正しい視差で見る＝立体視が成立する。
    float3 rdW = normalize(worldDir);
    float3 o = mul(unity_WorldToObject, float4(_WorldSpaceCameraPos, 1.0)).xyz;
    float3 d = mul((float3x3)unity_WorldToObject, rdW);

    float A = max(wallRadius, 1e-4);       // 内壁の半径
    float B = max(wallHalfHeight, 1e-4);   // 半高（閉じるまでの距離）

    // 楕円体を単位球へスケールしてレイ-球交差（奥側解）
    float3 os = float3(o.x / A, o.y / B, o.z / A);
    float3 ds = float3(d.x / A, d.y / B, d.z / A);

    // 原点引き込み: カメラが楕円体境界外・境界付近に居る場合も内側から奥壁を見る状態を保証。
    // 両眼視野闘争を防ぐためモノラル中央カメラ基準で共通平行移動量を求め左右目へ同一適用し IPD を保存。
    // 目標半径は正規化球空間の半 IPD 分だけ 0.98 から引き、小型壁でも両目が球内へ収まるよう調整。
    float target = 0.85;
#if defined(USING_STEREO_MATRICES)
    float3 ipdW = unity_StereoWorldSpaceCameraPos[1].xyz - unity_StereoWorldSpaceCameraPos[0].xyz;
    float3 ipdO = mul((float3x3)unity_WorldToObject, ipdW);
    float  ipdS = 0.5 * length(float3(ipdO.x / A, ipdO.y / B, ipdO.z / A)); // 半IPD（球空間）
    target = min(target, 0.98 - min(ipdS, 0.9));
#endif
    float3 oM  = mul(unity_WorldToObject, float4(SC_MonoCameraPos(), 1.0)).xyz;
    float3 osC = float3(oM.x / A, oM.y / B, oM.z / A);
    float  cLen = length(osC);
    if (cLen > target) os += osC * (target / cLen) - osC;

    // 最終保険: 球空間半 IPD > 0.9 の極小壁のみ、球外へ残った目を個別クランプ
    float osLen = length(os);
    if (osLen > 0.98) os *= 0.98 / osLen;

    float a2 = max(dot(ds, ds), 1e-9);
    float b2 = 2.0 * dot(os, ds);
    float c2 = dot(os, os) - 1.0;          // 引き込み後は常に負
    float t  = (-b2 + sqrt(max(b2 * b2 - 4.0 * a2 * c2, 0.0))) / (2.0 * a2);

    float3 oc = float3(os.x * A, os.y * B, os.z * A);    // 引き込み後のローカル原点
    float3 lp = oc + d * t;
    float3 wp = mul(unity_ObjectToWorld, float4(lp, 1.0)).xyz;

    // 原点引き込みで交点がカメラ後方（clip.w <= 0）に来た場合は最前面へクランプ
    outDepth = SC_ClipDepth(wp);

    // 楕円体の内向き法線（勾配ベース。ローカル→ワールドへ方向変換）
    float3 nL = normalize(float3(lp.x / (A * A), lp.y / (B * B), lp.z / (A * A)));
    float3 colX = float3(unity_ObjectToWorld._m00, unity_ObjectToWorld._m10, unity_ObjectToWorld._m20);
    float3 colY = float3(unity_ObjectToWorld._m01, unity_ObjectToWorld._m11, unity_ObjectToWorld._m21);
    float3 colZ = float3(unity_ObjectToWorld._m02, unity_ObjectToWorld._m12, unity_ObjectToWorld._m22);
    float3 nW = normalize(colX * nL.x + colY * nL.y + colZ * nL.z);

    lpOut = lp; wpOut = wp; nInW = nW;
}

// 繭の内壁を描く（色パス）。引数は SC_VisionJackWallHit と同じ。
// 糸の隙間のピクセルは内部で discard（色・深度・ステンシルとも書かれない）。
fixed4 SC_VisionJackWallShade(float3 worldDir, float wallRadius, float wallHalfHeight,
                              out float outDepth)
{
    float3 lp, wp, nW;
    SC_VisionJackWallHit(worldDir, wallRadius, wallHalfHeight, outDepth, lp, wp, nW);
    // 糸のパラメータもライティングも通常の繭と完全に同一（SC_ShadeCocoonAt）。
    return SC_ShadeCocoonAt(lp, wp, -nW);
}

// 深度パス用: 内壁画素が SC_JACK_DEPTH_SOLID_ALPHA 以上かを判定（色・光省略、早期打ち切り付き）。
bool SC_VisionJackWallSolid(float3 worldDir, float wallRadius, float wallHalfHeight,
                            out float outDepth)
{
    float3 lp, wp, nW;
    SC_VisionJackWallHit(worldDir, wallRadius, wallHalfHeight, outDepth, lp, wp, nW);
    return SC_CocoonAlphaAt(lp, wp, -nW, SC_JACK_DEPTH_SOLID_ALPHA) >= SC_JACK_DEPTH_SOLID_ALPHA;
}

#endif // SPIDERCOCOON_VISIONJACK_INCLUDED
