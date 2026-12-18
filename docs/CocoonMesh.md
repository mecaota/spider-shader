# 繭メッシュ（CocoonMesh）

シェーダー名: `mecaota/CocoonMesh`

[← README に戻る](../README.md) ｜ 関連: [繭（Cocoon）](Cocoon.md) ／ [繭デカール（CocoonDecal）](CocoonDecal.md) ／ [共通機能](CommonFeatures.md)

## ひとことで

**通常の MeshRenderer の表面そのものに、オブジェクト空間座標で繭デカールと同じ粘液の帯と巻きアニメ（`_WindProgress`）を描く**シェーダーです。深度テクスチャは使いません。筒の内壁と外側を、2 パスに分けて描きます。

- `mecaota/Cocoon` はメッシュ UV で巻くため `_WindProgress` が効きませんが、`mecaota/CocoonMesh` は `CocoonDecal` と同じ円筒マッピング（オブジェクト空間座標）を使うため、同じ巻きアニメが動きます。
- プロパティ名は `CocoonDecal` / `Cocoon` とそろえてあります。`CocoonDecal` のマテリアルの複製でシェーダーだけを切り替えると、質感・設定が引き継がれ、同じ AnimationClip（`_WindProgress` / `_ThreadThickness` / `_GooClarity` / `_GooOpacity` など）で駆動できます。
- `Cocoon` のマテリアルから切り替えたときは、糸の向きの値の意味が変わります。`Cocoon` は UV の X を軸、Y を円周として巻くのに対し、本シェーダーは X を円周、Y を軸として巻くためです。たとえば `_FiberAngle` が 0 のとき、`Cocoon` では軸に平行な縦の糸、本シェーダーでは横の輪になります。`_WindingCount` も、`Cocoon` では円周方向の本数、本シェーダーでは軸方向の本数です。
- 対応環境: Unity Built-in Render Pipeline（深度テクスチャ不要）。

## クイックスタート

1. Hierarchy で **3D Object > Cylinder** を置きます。上下のふた（上か下を向いた平らな面）は描かず、開いた端から筒の内壁が見えます。Capsule でも使えますが、両端の丸い部分では帯が極に向かって集まり、模様が乱れます。
2. `CocoonDecal` のマテリアルの複製、または新規マテリアルを作り、Shader を `mecaota/CocoonMesh` にします。
3. メッシュに合わせて **軸スケール（`_AxisScale`）** を設定します。
   - **0.5**（既定値）: Unity 標準の Cylinder / Capsule（半高 1、半径 0.5）
   - **1.0**: 単位箱（`y ∈ [-0.5, 0.5]`、半径 0.5）に収まるメッシュ
4. 巻きアニメを使う場合は `_WindEnable` を ON にし、`_WindProgress`（0〜1）を動かします。

## 固有・主な項目

糸のデザイン・巻きのレイアウト・レイヤー・粘液の質感（色・陰影・光沢・トゥーン・リム）は [繭（Cocoon）](Cocoon.md) および [繭デカール（CocoonDecal）](CocoonDecal.md) と同じ名前・意味です（円筒マッピングのため、`_LayerPosStepX/Y` は `X = 円周`、`Y = 軸`。`Cocoon` との違いは「ひとことで」を参照）。インスペクタでは、軸スケールは「メッシュの軸」にあります。

| 表示名 | 内部名 | 既定値 | 説明 |
|---|---|---|---|
| 軸スケール | `_AxisScale` | 0.5 | 頂点のローカル Y に掛けてデカールの箱ローカル規約（`y ∈ [-0.5, 0.5]`）へそろえる倍率。標準 Cylinder / Capsule は 0.5、単位箱内のメッシュは 1 |
| 巻きアニメ有効 | `_WindEnable` | OFF | ON で `_WindProgress` に応じて帯を 1 層ずつ巻き進める |
| 巻きの進み具合 | `_WindProgress` | 1 | 0 で未巻き、1 で完成。未巻きの領域は描画を破棄する |

> 本シェーダーは `SpiderSilkLook` の自動継承対象（`InheritorShaderNames`）には登録していないため、インスペクタ上で質感 21 項目をそのまま編集できます（デカールマテリアルから切り替えた値も上書きされません）。

## 再現できないもの（CocoonDecal との差）

通常のメッシュ表面へ直接描く方式のため、デカール固有の次の機能は再現できません（対応するプロパティを AnimationClip 等が駆動しても無視されます）。

- **糸の厚み（`_GlueThickness`）**: 画面空間の深度段差による輪郭の外側への膨張
- **太さをそろえた筒（`_EvenGirth`）**: レイとカプセルの交差による均一な筒およびその両端・深度パス
- **巻きの端のほつれ（`_GooEdgeFray`）**: 端からの距離による帯の細り・途切れ（本シェーダーは常に `edge01 = 1.0`）
- **グループまとめ繭（`CocoonGroupLinker`）**: 近接する部位の繭を 1 つの殻へ融合するパス
- **面の向きによる他部位の除外（`_WrapFacing` / `_WrapFrontOnly`）**: 入り込んだ別部位を法線で除く処理
- **ステンシルによる塗り分け**: 繭プロジェクターの受け手目印・視界ジャック・蜘蛛糸・蜘蛛の体とのステンシル制御
- **体表へのフィット**: アバターの体表に張り付くのではなく、配置したメッシュ自体の表面（殻）として描画されます

## 描画について

- 2 パス。どちらも `LightMode = ForwardBase`、`Queue = Transparent`、`RenderType = Transparent`、`Blend SrcAlpha OneMinusSrcAlpha`、`ZWrite Off` です。
  - 1 パス目 `FORWARD_INNER`（`Cull Front`）: 筒の内壁。陰影は内向きの法線で付けます。帯の縁の盛り上がりとツヤの向きは、外側の見た目にそろえます。外側の帯の向き（T）は、もとから円周の座標が増える向きと逆を向いているので、斜めの帯では内壁も外側と同じだけ幾何としての向きからずれます。層は内側から見た順（最初に巻いた層が手前）に重ねます（`SC_ShadeCocoonInnerAtEx`）。
  - 2 パス目 `FORWARD`（`Cull Back`）: 筒の外側。
  - 内壁を先に描くので、`ZWrite Off` の半透明でも、内壁の上に外側が重なります。1 パスで `Cull Off` にすると、三角形の順で内壁が外側の上に乗ることがあるため、2 パスにしています。
  - 負荷: 描画の呼び出しが 1 回から 2 回に増えます。画素の数は、内壁が見えている所の分だけ増えます。外から見て内壁が外側に隠れていても、半透明なので内壁の画素は描かれます。
- オブジェクト空間座標を使うため `DisableBatching = True`・`IgnoreProjector = True` を指定しています（GPU Instancing 対応）。
- ポイントライト・スポットライト・影の投影には非対応です（メインの Directional Light と環境光のみ）。
- 上か下を向いた平らな面は描きません。頂点の法線ではなく、ピクセルごとに求めた面そのものの向きで決めます。使う座標はメッシュのオブジェクト空間そのもので、`_AxisScale` には左右されません。標準 Cylinder のふたも、角を滑らかにして書き出した円筒のふたも、これに当たります。Capsule の丸い端は平らではないので、描きます。
- カメラが筒の中に入ると、内壁が周り全体に描かれ、視界が帯で覆われます。頭を包む繭に使うと、捕まった本人の視界が帯でふさがれます。
- GameObject を Static（Batching Static）にしないでください。静的バッチングされると頂点がワールド空間に焼き込まれ、オブジェクト空間を前提にした巻きの帯と、ふたの判定がずれます。

## 関連ファイル

| ファイル | 内容 |
|---|---|
| `Runtime/CocoonMesh.shader` | シェーダー本体 |
| `Runtime/CGINC/SpiderCocoon_Goo.cginc` | 粘液の帯・円筒マッピング・巻きアニメ（`SC_CylRadialNormalEx` / `SC_ShadeCocoonAtEx`）。内壁用の `SC_ShadeCocoonInnerAtEx` |
| `Runtime/CGINC/SpiderCocoon_Common.cginc` / `_Noise` / `_Thread` / `_Lighting` / `_Compose` | 共通 uniform・ノイズ・糸・ライティング |
| `Runtime/CGINC/SpiderGoo_Shading.cginc` / `SpiderSilk_Look.cginc` | 粘液の塗り・質感 uniform |
