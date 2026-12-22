# 繭メッシュ（CocoonMesh）

シェーダー名: `mecaota/CocoonMesh`

[← README に戻る](../README.md) ｜ 関連: [繭（Cocoon）](Cocoon.md) ／ [繭デカール（CocoonDecal）](CocoonDecal.md) ／ [共通機能](CommonFeatures.md)

## ひとことで

**通常の MeshRenderer の表面そのものに、オブジェクト空間座標で繭デカールと同じ粘液の帯と巻きアニメ（`_WindProgress`）を描く**シェーダーです。深度テクスチャは使いません。筒の内壁と外側を、2 パスに分けて描きます。

- `mecaota/Cocoon` はメッシュ UV で巻くため `_WindProgress` が効きませんが、`mecaota/CocoonMesh` は `CocoonDecal` と同じ円筒マッピング（オブジェクト空間座標）を使うため、同じ巻きアニメが動きます。
- プロパティ名は `CocoonDecal` / `Cocoon` とそろえてあります。`CocoonDecal` のマテリアルの複製でシェーダーだけを切り替えると、継承元のリンク（`_SilkLookLink`）や各設定が引き継がれ、同じ AnimationClip（`_WindProgress` / `_ThreadThickness` / `_GooClarity` / `_GooOpacity` など）で駆動できます。
- `Cocoon` のマテリアルから切り替えたときは、糸の向きの値の意味が変わります。`Cocoon` は UV の X を軸、Y を円周として巻くのに対し、本シェーダーは X を円周、Y を軸として巻くためです。たとえば `_FiberAngle` が 0 のとき、`Cocoon` では軸に平行な縦の糸になりますが、本シェーダーでは横の輪になります。`_WindingCount` も、`Cocoon` では円周方向の本数、本シェーダーでは軸方向の本数です。
- 対応環境: Unity Built-in Render Pipeline（深度テクスチャ不要）。

## クイックスタート

1. Hierarchy で **3D Object > Cylinder** を置きます。上下のふた（上か下を向いた平らな面）は描かないため、開いた端から筒の内壁が見えます。Capsule でも使えますが、両端の丸い部分では帯が極に向かって集まり、模様が乱れます。
2. `CocoonDecal` のマテリアルの複製、または新規マテリアルを作り、Shader を `mecaota/CocoonMesh` にします。
3. メッシュに合わせて **軸スケール（`_AxisScale`）** を設定します。
   - **0.5**（既定値）: Unity 標準の Cylinder / Capsule（半高 1、半径 0.5）
   - **1.0**: 単位箱（`y ∈ [-0.5, 0.5]`、半径 0.5）に収まるメッシュ
4. 巻きアニメを使う場合は `_WindEnable` を ON にし、`_WindProgress`（0〜1）を動かします。

## 固有・主な項目

糸のデザイン・巻きのレイアウト・レイヤー・粘液の質感（色・陰影・光沢・トゥーン・リム）は [繭（Cocoon）](Cocoon.md) および [繭デカール（CocoonDecal）](CocoonDecal.md) と同じ名前・意味です。円筒マッピングのため、`_LayerPosStepX/Y` は `X = 円周`、`Y = 軸` となります（`Cocoon` との違いは「ひとことで」を参照）。インスペクタでは、軸スケールは「メッシュの軸」カテゴリに表示されます。

| 表示名 | 内部名 | 既定値 | 説明 |
|---|---|---|---|
| 軸スケール | `_AxisScale` | 0.5 | 頂点のローカル Y に掛けてデカールの箱ローカル規約（`y ∈ [-0.5, 0.5]`）へそろえる倍率。標準 Cylinder / Capsule は 0.5、単位箱内のメッシュは 1 |
| 巻きアニメ有効 | `_WindEnable` | OFF | ON で `_WindProgress` に応じて帯を 1 層ずつ巻き進める |
| 巻きの進み具合 | `_WindProgress` | 1 | 0 で未巻き、1 で完成。未巻きの領域は描画を破棄する |

> 本シェーダーは `SpiderSilkLook.InheritorShaderNames` に登録されているため、質感 21 項目は[継承元の蜘蛛糸マテリアル](CommonFeatures.md#質感の継承)（未指定時は `SpiderSilk` の既定値）から自動で引き継がれ、継承元が未指定の場合も含めインスペクタ上では常に読み取り専用（直接編集不可）になります。質感を変えたいときは、紫の「蜘蛛糸の質感（継承）」欄から継承元を編集するか、「今の質感から新しい継承元を作る…」を使ってください。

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

- 2 パス構成です。どちらも `LightMode = ForwardBase`、`Queue = Transparent`、`RenderType = Transparent`、`Blend SrcAlpha OneMinusSrcAlpha`、`ZWrite Off` です。
  - **1 パス目 `FORWARD_INNER`（`Cull Front`）**: 筒の内壁を描きます。陰影は内向きの法線で付け、層の重なり順を逆（内側から見た手前順）にして、帯の傾きやツヤの見た目を外側にそろえています。
  - **2 パス目 `FORWARD`（`Cull Back`）**: 筒の外側を描きます。
  - **2 パスに分ける理由**: `ZWrite Off` の半透明では 1 パスの `Cull Off` だと内壁が外側の手前に重なることがあるため、内壁を先に描いてから外側を重ねています。
  - **描画負荷**: 1 パスの描画と比べてドローコールが 2 回になり、外側の奥に隠れる内壁のピクセルも重ねて描かれます。
- オブジェクト空間座標を使うため、シェーダーで `DisableBatching = True` と `IgnoreProjector = True` を指定しています（GPU Instancing には対応しています）。
- ポイントライト・スポットライト・影の投影には非対応です（メインの Directional Light と環境光のみ）。
- 上か下を向いた平らな面は描きません。この判定は頂点の法線ではなくピクセルごとの面の向き（`_AxisScale` 適用前のオブジェクト空間座標）で行うため、標準 Cylinder や角を滑らかにした円筒のふたも描かれません。Capsule の丸い端は平らではないため描きます。
- カメラが筒の中に入ると内壁が周り全体に描かれるため、頭を包む繭に使うと捕まった本人の視界が帯で覆われます。
- GameObject の **Batching Static は OFF** にしてください。静的バッチングで頂点がワールド空間に焼き込まれると、帯の巻き位置とふたの判定がずれます。

## 関連ファイル

| ファイル | 内容 |
|---|---|
| `Runtime/CocoonMesh.shader` | シェーダー本体 |
| `Runtime/CGINC/SpiderCocoon_Core.cginc` | 共通の標準 include（`Noise` / `Common` / `Thread` / `Lighting` / `SpiderGoo_Shading` / `Goo`） |
| `Runtime/CGINC/SpiderCocoon_Goo.cginc` | 粘液の帯・円筒マッピング・巻きアニメ（`SC_CylRadialNormalEx` / `SC_ShadeCocoonAtEx` / `SC_ShadeCocoonInnerAtEx`） |
| `Runtime/CGINC/SpiderSilk_Look.cginc` | 質感 21 項目の uniform 宣言（`SpiderCocoon_Common.cginc` 経由） |
