#ifndef SPIDERSILK_LOOK_INCLUDED
#define SPIDERSILK_LOOK_INCLUDED

// ---------------------------------------------------------------------------
// SpiderSilk_Look.cginc
// 質感（Look）21 項目の uniform 宣言（重複宣言防止のため本ファイルに集約）。
//
// 対象: 全 8 シェーダー（`CocoonProjector` を除く: `SpiderSilk`・`SpiderWeb`・`Cocoon`・
//       `CocoonMesh`・`CocoonDecal`・`CocoonBodyWrap`・`SpiderWebDrape`・`SpiderSilkNet`）。
// 継承元 `SpiderSilk` マテリアルの値を、継承先 7 シェーダーのマテリアルへ
// Editor/SpiderSilkLook.cs が同期・転記する（実行時処理なし）。
//
// 正本: Editor/SpiderSilkLook.cs（SpiderSilkLook.Props）。
// 項目の追加・削除時は (1) 本ファイル (2) SpiderSilkLook.cs (3) 対応全 8 .shader の
// Properties（名前・型・範囲・既定値）を完全一致させること。
// 不一致時はシェーダー読込時警告および Tools/SpiderShader/質感プロパティの一致チェック で検出。
//
// 読み込み: SpiderCocoon_Common.cginc / SpiderGoo_Shading.cginc（include ガードで 1 回のみ有効）。
// ---------------------------------------------------------------------------

// ---- 粘液感（全体のつまみ） ----
float  _GooAmount;        // 粘液感 0..1。0 に近いほど乾いた細い糸（ツヤ・透け・太り・膜が消える）

// ---- 粘液の色と陰影 ----
float4 _GooColor;         // 明部の色
float4 _GooShadowColor;   // 影部の色
float  _GooShade;         // 影の広さ（-0.5..0.5。+で影が広がる）
float4 _GooOutlineColor;  // 輪郭線の色（a=輪郭線の不透明度）
float  _GooOutline;       // 輪郭線の太さ（束の半径に対する割合）
float  _GooOpacity;       // 全体の不透明度
float  _GooClarity;       // 中心の透け具合（0=不透明なミルク状 / 1=中心が透ける）

// ---- 粘液のハイライト ----
float4 _GooGlossColor;    // ハイライト色（a=不透明度）
float  _GooGloss;         // ハイライトの強さ
float  _GooGlossWidth;    // ハイライトの筋の太さ（束の半径に対する割合）
float  _GooGlossOffset;   // ハイライトを光源側へ寄せる量
float  _GooGlossBreak;    // ハイライトの途切れ（0=連続した筋 / 1=点々）

// ---- トゥーン陰影 ----
float  _ToonSteps;        // 陰影の段階数 1..8
float  _ToonSmooth;       // 段差の柔らかさ
float  _AmbientBoost;     // 環境光の底上げ
float  _LightInfluence;   // シーン光の反映度（0=完全発光, 1=光に大きく依存）

// ---- シルエットのリムライト ----
float4 _RimColor;         // リムライト色
float  _RimPower;         // リムの幅／鋭さ（大きいほど細い）
float  _RimStrength;      // リムの強さ
float  _RimFloor;         // リムの下限（>0で正面中央にも発光を乗せる）

#endif // SPIDERSILK_LOOK_INCLUDED
