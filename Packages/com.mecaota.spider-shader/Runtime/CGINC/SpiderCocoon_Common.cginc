#ifndef SPIDERCOCOON_COMMON_INCLUDED
#define SPIDERCOCOON_COMMON_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Common.cginc
// 全共通 uniform 宣言・appdata/v2f 構造体・共通定数・VR/揺れユーティリティ。
// 前提 include: UnityCG.cginc / Lighting.cginc
// ---------------------------------------------------------------------------

// レイヤーループのコンパイル時上限（_LayerCount 上限と一致。ドライバのループ上限保証向け）
#define SC_MAX_LAYERS 8
#define SC_HALF_PI    1.5707963267948966

// ---- 見た目（糸） ---------------------------------------------------------
float4 _ThreadColor;          // 糸の色（既定 #fff）。a は全体不透明度
float  _ThreadThickness;      // 1周期（隣の糸まで）に占める不透明帯の割合 0..1
float  _ThreadJitter;         // 糸ごとの太さ乱雑性 0..1
float  _ThreadFuzz;           // 糸長方向の太さうねり量 0..1
float  _ThreadFuzzScale;      // うねりの細かさ（周波数）

// ---- レイアウト（巻き） ---------------------------------------------------
float  _WindingCount;         // 円周方向に巻く本数 W。シーム維持のため内部で整数丸め
float  _ThreadDensity;        // 巻き数の倍率（_WindingCount に乗算してから丸め）
float  _FiberAngle;           // 基準の糸の角度（度）。0=軸に平行、±で傾く（連続値）

// ---- 質感（トゥーン・リム・粘液の色と光沢。CocoonProjector を除く全 8 シェーダー共通） ----
// 宣言は SpiderSilk_Look.cginc のみ。SpiderSilk を継承元とし、他 7 シェーダーは
// Editor/SpiderSilkLook.cs 経由で同期。
#include "SpiderSilk_Look.cginc"

// ---- 乾いた糸モード（SpiderSilk の _GOO_ON オフ）専用の影色 --------
float4 _ShadowColor;          // 影部の着色（質感継承の対象外）

// ---- 粘液の「形」（同名 uniform をシェーダー間で共用。単位・意味は各シェーダーで異なる） ----
// 単位が異なるため質感継承の対象外。重複宣言回避のためここで一括宣言（未使用シェーダーでは最適化除去）。
// 各シェーダーでの意味は SpiderThread_Goo.cginc / SpiderCocoon_Goo.cginc / SpiderWeb_Core.cginc を参照。
float  _GooThick;
float  _GooBeads;
float  _GooBeadFreq;
float  _GooWebFill;
float  _GooWebScale;
float  _GooFiberMix;

// ---- 各糸ごとの陰影 -------------------------------------------------------
float  _FiberNormalStrength;  // 糸断面に沿った法線の曲げ量 0..1
float4 _RimShadowColor;       // 各ファイバーの縁の影色
float  _RimShadowStrength;    // 各ファイバーの縁影の濃さ

// ---- レイヤー（重ね描画） -------------------------------------------------
float  _LayerCount;           // レイヤー枚数 1..8（最背面=index0=オフセット0）
float  _LayerAngleStep;       // レイヤーごとの角度オフセット（度・連続値）
float  _LayerPosStepX;        // レイヤーごとの位置オフセット X（軸方向）
float  _LayerPosStepY;        // レイヤーごとの位置オフセット Y（円周方向）
float  _LayerThicknessFalloff;// 奥（index大）ほど糸を細くする量

// ---- ビルボード（継ぎ目を裏へ回す） --------------------------------------
float  _Billboard;            // 0/1。Y軸まわりに回して UV シームを常に裏へ
float  _BillboardSeamOffset;  // シーム位置の微調整（度）

// ---- 裏面の扱い / 視界ジャック（包まれ演出） ------------------------------
float  _HideBackFibers;       // 1=裏面の糸を描かない（奥の暗い糸の透けを防ぐ）
float  _VisionJackEnable;     // 0/1。カメラが繭の内側に入ったら包まれ演出を発火
float  _VisionJackRadius;     // 内側判定の半径（オブジェクト空間。軸からの距離がこれ未満で発火）
float  _VisionJackHeight;     // 内側判定の高さ（オブジェクト空間。|y| がこれ未満で発火）
float  _VisionJackInMirror;   // ミラー内でも発火するか 0/1
float  _JackRadius;           // 内壁（楕円体）の半径倍率（発火判定半径に乗算）
float  _JackStretch;          // 内壁が上下に閉じるまでの縦距離の倍率

// ---- 揺れアニメ（SpiderWeb / Cocoon 本体で共有） --------------------
float  _SwayAnimEnable;       // 0/1。UVドメインを歪ませて糸を揺らす
float  _SwayAnimAmount;       // 揺れ幅（UV単位）
float  _SwayAnimSpeed;        // 揺れの速さ
float  _SwayAnimWaves;        // 空間的な波の細かさ
float  _SwayAnimAnchor;       // 端を固定する幅（0で固定なし）

float  _ZWrite;

// ---------------------------------------------------------------------------
struct appdata
{
    float4 vertex  : POSITION;
    float3 normal  : NORMAL;
    float4 tangent : TANGENT;   // 糸断面の法線を曲げる基準軸に使う
    float2 uv      : TEXCOORD0;
    UNITY_VERTEX_INPUT_INSTANCE_ID
};

struct v2f
{
    float4 pos          : SV_POSITION;
    float2 uv           : TEXCOORD0;
    float3 worldPos     : TEXCOORD1;
    float3 worldNormal  : TEXCOORD2;
    float4 worldTangent : TEXCOORD3; // xyz=tangent, w=ハンドネス符号
    UNITY_VERTEX_INPUT_INSTANCE_ID
    UNITY_VERTEX_OUTPUT_STEREO
};

// VRChat ミラー検出（投影行列の斜行成分で判定）
bool SC_IsInMirror()
{
    return unity_CameraProjection[2][0] != 0.0f || unity_CameraProjection[2][1] != 0.0f;
}

// VR 両目の中点（モノラル基準カメラ位置）。
// ステレオ描画時は _WorldSpaceCameraPos が片目位置となるため、境界付近の二値判定が
// 左右で食い違うのを防ぐ用途では本関数を使用。
float3 SC_MonoCameraPos()
{
#if defined(USING_STEREO_MATRICES)
    return 0.5 * (unity_StereoWorldSpaceCameraPos[0].xyz + unity_StereoWorldSpaceCameraPos[1].xyz);
#else
    return _WorldSpaceCameraPos;
#endif
}

// 揺れの実効振幅。振幅×波数（変位勾配）過大による UV ドメイン折り返し（鏡像複製・太さ破綻）を防ぐため
// 勾配約 0.5 以内へ波数に応じてクランプ。wrapY 時は round(_SwayAnimWaves) との大きい方で実効波数を評価。
float SC_SwayAmp()
{
    float wEff = max(max(_SwayAnimWaves, round(_SwayAnimWaves)), 1.0);
    return min(_SwayAnimAmount, 0.058 / wEff);
}

// 揺れアニメの UV 変位（距離場評価ドメインを時間歪曲するため糸の接続は切れない）。
//   coord : 基準 UV
//   wrapY : uv.y が円周シーム（0=1）なら true（y 波数を整数丸めしてシーム連続化）
// 戻り値: UV 減算用変位（呼び出し側で端固定重みを乗算）。
float2 SC_SwayOffset(float2 coord, bool wrapY)
{
    if (_SwayAnimEnable < 0.5) return float2(0.0, 0.0);
    float tt = _Time.y * _SwayAnimSpeed;
    float wx = _SwayAnimWaves * UNITY_TWO_PI;
    // 波数が 0 へ丸まる場合は y 均一変位（定数シフトはシーム連続のため下限なし）
    float wy = wrapY ? round(_SwayAnimWaves) * UNITY_TWO_PI : wx;
    // 周期比をずらした2つの波を重ね、「同じ動きの繰り返し」感を消す
    float2 d;
    d.x = sin(tt          + coord.y * wy       + coord.x * wx * 0.70)
        + 0.6 * sin(tt * 1.73 + coord.y * wy * 2.0 + 1.7);
    d.y = sin(tt * 0.87   + coord.x * wx       + 2.3)
        + 0.6 * sin(tt * 1.31 + coord.y * wy       + coord.x * wx * 0.50 + 4.1);
    return d * (SC_SwayAmp() * 0.625);      // 合成振幅1.6を±実効振幅へ正規化
}

#endif // SPIDERCOCOON_COMMON_INCLUDED
