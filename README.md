# Spider Shaders

蜘蛛の巣や繭に捕らわれる「疑似拘束」を演出するための、VRChat アバター・ワールド両用のシェーダー集です。蜘蛛糸、張られた巣、体に巻きつく繭、体にかぶさる粘液のネットを、ユーザーが画像素材を自作しなくても描けます（基本はシェーダー計算で描画し、`SpiderWebDrape` は事前焼き込み画像、`SpiderSilkNet` は同梱のベイク済み画像を使います）。

> **Unity Built-in Render Pipeline 専用**です。URP / HDRP のプロジェクトでは動作せず、マテリアルがピンクになります。

## シェーダー一覧

名前をクリックすると、使い方と全設定項目の説明が開きます。

| シェーダー | 何を描くか | 何に貼るか | 補足 |
|---|---|---|---|
| [蜘蛛糸（SpiderSilk）](docs/SpiderSilk.md) | 蜘蛛糸。乾いた細い糸か、粘液の束 | Trail Renderer・Particle System の Trails・LineRenderer | 巣や繭などの質感を受け継ぐ「継承元」にもなる |
| [蜘蛛の巣（SpiderWeb）](docs/SpiderWeb.md) | 縦糸と横糸の蜘蛛の巣。扇形・曲面にも対応 | 平面・球のメッシュ（専用平面メッシュの生成機能あり） | lilToon に焼き込んで軽くできる（任意） |
| [繭（Cocoon）](docs/Cocoon.md) | 糸がぐるぐる巻いた繭。中に入ると内壁に包まれる | 円柱メッシュ | |
| [繭メッシュ（CocoonMesh）](docs/CocoonMesh.md) | 繭デカールと同じ巻きの帯を通常のメッシュ表面に描く。巻きアニメで巻きが進行する | 円柱メッシュ | |
| [繭デカール（CocoonDecal）](docs/CocoonDecal.md) | プレイヤーの体の表面に沿って巻きつく繭 | 体を包む Cube | **PC 専用**。影付きのリアルタイムライトが必要 |
| [蜘蛛の巣ドレープ（SpiderWebDrape）](docs/SpiderWebDrape.md) | 体にかぶさる粘液のシート（最大 8 層） | 平面などのメッシュ | **PC 専用**。使う前に模様の「焼き込み」が必要 |
| [糸の網（SpiderSilkNet）](docs/SpiderSilkNet.md) | 穴の大きさがばらばらな不規則な網（籠目・張り巣） | 同梱の籠・平面メッシュ | 絵柄の画像とメッシュは同梱 |
| [繭プロジェクター（CocoonProjector）](docs/CocoonProjector.md) | 体に張り付く繭を捕まった人のアバターにだけ描くための目印 | Projector コンポーネント | 試験実装。**PC 専用**。`SpiderCocoonProjectorMaskDriver` と併用 |
| [体に沿う繭（CocoonBodyWrap）](docs/CocoonBodyWrap.md) | ボーン座標に沿って体を包む袋・手足を束ねる繭 | 同梱の筒メッシュ（プレハブあり） | 深度テクスチャ不要。`SpiderCocoonBodyWrapDriver` 等と併用 |

複数のシェーダーで共通の機能は、次のページにまとめています。

- [共通機能](docs/CommonFeatures.md) — インスペクタの見方、質感の継承、プリセット、Editor のメニュー
- [Udon ギミック](docs/UdonGimmicks.md) — 手足への接触追従変形、繭のまとめ描き、投げ網の覆いかぶさり、体に沿う繭の連動

### このパッケージでよく出てくる言葉

- **質感の継承** — 巣や繭などの色やツヤは各マテリアルでは決めず、継承元の「蜘蛛糸」マテリアルから受け取ります。1 つの継承元を変更すると、それを使う巣や繭の色がまとめて変わります（[詳しく](docs/CommonFeatures.md#質感の継承)）。
- **焼き込み** — 計算で描く模様をあらかじめ画像として書き出す処理です。次の 2 種類があります。
  - 蜘蛛の巣ドレープ: 表示のために必須です。形を変えたら焼き直します（[詳しく](docs/SpiderWebDrape.md#焼き込み)）。
  - 蜘蛛の巣: 任意です。画像を焼いて lilToon のマテリアルに差し替え、描画を軽くします。揺れなどの動きは無くなり、あとで元に戻せます（[詳しく](docs/SpiderWeb.md#巣を-liltoon-に焼き込む軽量化)）。
- **視界ジャック** — 繭の中にカメラが入ったとき、周りを繭の内壁で囲んで「包まれた」視界にする演出です（[詳しく](docs/Cocoon.md#視界ジャック包まれ演出のしくみ)）。

## 動作環境

- Unity 6000.0.67f1（Built-in Render Pipeline）
- VRChat SDK 3.8.1 以上（Avatars / Worlds のどちらでも可）。VCC / ALCOM ではアバター用・ワールド用どちらのプロジェクトにも表示されます。
  - 同梱の Udon スクリプト（`Runtime/` の駆動スクリプトなど）は Worlds SDK（UdonSharp）があるときだけコンパイルされます。アバター用プロジェクトではシェーダーと Editor の機能だけが使えます。
  - Udon が必須の使い方（体に沿う繭 `CocoonBodyWrap`・繭プロジェクター `CocoonProjector`・「体に覆いかぶさる変形」を ON にしたマテリアル）はアバターでは使えません。アバターに付けると Console とダイアログでエラーを出し、Build & Upload も止めます。
- lilToon（任意）。巣の焼き込み機能を使う場合だけ必要で、2.3.x で確認しています。
- PC 向けワールドを想定しています。Quest（Android）での動作は未確認です。

## インストール

### VCC（VRChat Creator Companion）/ ALCOM から

1. [配布ページ](https://github.pito.run/spider-shader/)を開き、上部の「Add to VCC」ボタンを押してリポジトリを追加します。
   - ボタンが反応しない場合は、VCC の `Settings` → `Packages` → `Add Repository` に `https://github.pito.run/spider-shader/index.json` を貼り付けます。
2. プロジェクトの「Manage Project」から「Spider Shaders」を追加します。

### 手動インストール

[Releases](https://github.com/mecaota/spider-shader/releases) から `com.mecaota.spider-shader-x.y.z.zip` をダウンロードし、Unity プロジェクトの `Packages/com.mecaota.spider-shader/` に展開してください。`.unitypackage` 版もあります。

## はじめての使い方

### 1. 巣を 1 枚置いてみる

マテリアルを 1 つ作るだけで、標準の見た目の巣が表示されます。

1. メニュー **Tools > SpiderShader > Generate WebPlane Mesh...** を開き、**Generate** を押します。巣を貼るための平面メッシュ `Assets/mecaota/models/WebPlane.asset` が作成されます。
2. 空の GameObject を作り、**MeshFilter** と **MeshRenderer** を追加して、MeshFilter の Mesh に `WebPlane` を入れます。
   - 平面は床に置いた向き（表が真上 = +Y）で作られます。壁に貼るときは Transform の Rotation の X を 90 にします。
3. Project ウィンドウで **Create > Material** からマテリアルを作り、Shader を `mecaota/SpiderWeb` に変更して MeshRenderer に入れます。
4. マテリアルのインスペクタ先頭にある緑色の「プリセット」欄で **「蜘蛛の住処の巣」** を押すと、巣が表示されます。

### 2. 巣の色やツヤを変える

巣の色やツヤは、巣のマテリアル側では変更できません。[質感の継承](#このパッケージでよく出てくる言葉)の仕組みにより、継承元の蜘蛛糸マテリアルで調整します。

1. 巣のマテリアルの紫色の「蜘蛛糸の質感（継承）」欄で **「今の質感から新しい継承元を作る…」** を押し、保存先を選びます。今の見た目のまま、蜘蛛糸（`mecaota/SpiderSilk`）のマテリアルが作成されて継承元に設定されます。
2. 同じ欄の **「継承元を開く」** を押すと、継承元のマテリアルが別ウィンドウで開きます。
3. 開いたウィンドウで「明部の色」などを変えると、巣の見た目も連動して変わります。

すでに蜘蛛糸のマテリアルがあるときは、「継承元の蜘蛛糸」欄にそれを入れるだけで使えます。継承するのは色・陰影・ツヤ・トゥーン・リムなどの質感だけで、巣の形や糸の本数などは巣のマテリアル側で変えます。

## 困ったとき

| 症状 | 原因と対処 |
|---|---|
| マテリアルがピンクになる | Built-in Render Pipeline 専用です。URP / HDRP のプロジェクトでは動作しません。 |
| 巣・繭の色やツヤの項目が灰色で変えられない | 色やツヤは継承元の蜘蛛糸マテリアルで決まるため、継承先では変更できません。紫色の「継承元を開く」から編集するか、「今の質感から新しい継承元を作る…」で専用の継承元を作成します（[詳しく](docs/CommonFeatures.md#質感の継承)）。 |
| 繭デカールが何も表示されない | ワールドに影付きのリアルタイム Directional Light（Soft Shadows または Hard Shadows）が必要です。光による深度情報を使って体の表面位置を求めるためです。Cube が体を包む位置・向き・スケールになっているかも確認してください（[確認チェックリスト](docs/CocoonDecal.md#確認チェックリスト)）。 |
| 蜘蛛の巣ドレープが何も表示されない | 模様を焼き込むまで表示されません。インスペクタ下部の「焼き込みの状態」欄で **「焼き直す」** を押してください。帯の幅などの形を変えたときも押し直しが必要です（[焼き込み](docs/SpiderWebDrape.md#焼き込み)）。 |
| 網が体にかぶさらない | マテリアルの「体に覆いかぶさる変形 有効」を ON にしたうえで、網に `SpiderWebDrapeDriver` を付けて `DrapeThrown` などを呼びます。持ち主にかぶせておくだけなら、Drape Owner On Enable を ON にしてください（[詳しく](docs/UdonGimmicks.md#駆動スクリプトspiderwebdrapedriver)）。 |
| 足に貼り付いて持ち上がった巣の一部が、画面の端で消える | GameObject の **Batching Static を OFF** にしてください。頂点変形は Unity のカリング判定範囲に反映されないため、WebPlane は範囲を広げて作ってあります。Batching Static が ON だと結合されてその範囲が失われます。2 m 以上持ち上げるときは、生成画面で **Bounds Up** を上げて作り直してください（[詳しく](docs/UdonGimmicks.md#注意制約)）。 |
| 繭の中で、背を向けると内壁が丸ごと消える | 視界ジャックの判定範囲（「内側判定の半径」「内側判定の高さ」）がメッシュからはみ出しています。メッシュが画面外になると描画ごと省かれるため、判定範囲をメッシュの内側に収めてください（[詳しく](docs/Cocoon.md#視界ジャック包まれ演出のしくみ)）。 |
| 蜘蛛糸が重力でたわまない | マテリアルにプリセット「粘液の吐き糸」か「乾いた糸＋重力のたゆみ」を当て、Particle System の設定もそろえます。Trails の Texture Mode を Tile にし、Custom Vertex Streams と Color over Trail の青チャンネルのグラデーションを設定してください（[詳しく](docs/SpiderSilk.md#重力のたゆみ)）。 |

### バージョンアップ時の注意

- **0.12.0 以降で巣にくっついても減速しなくなった場合**: くっついている間の減速機能は [vrc-restraint-scripts](https://github.com/mecaota/vrc-restraint-scripts) の `PlayerMovementLock` へ移行しました。restraint 0.4.0 以上を導入し、`PlayerMovementLock` とは**別の名前**を付けた窓口用オブジェクト（`PlayerMovementLock` という名前にするとまとめ役になり巣からの通知を受け取れません）を置いて巣の「Local Stuck Receivers」へ接続してください（[詳しく](docs/UdonGimmicks.md#くっついたときの通知local-stuck-receivers)）。
- **バージョンアップ後に蜘蛛の巣ドレープの Inspector で焼き直しが案内される場合**: 焼き込みキーには `SpiderWebDrapeBaker.shader` とその include 先 `.cginc` のアセット依存ハッシュが含まれるため、コメントのみの変更を含むパッケージ更新でも再インポート後にキーが変わることがあります。既存の焼き込み済み配列による描画はそのまま継続でき、必要に応じて「焼き直す」を押すと新しいハッシュ名のアセット（`Assets/mecaota/GooNet/Baked/`）が作成されます（[詳しく](docs/SpiderWebDrape.md#焼き直すボタンの動き)）。

## 開発者向け

シェーダーと共通コードの構成、変更するときの約束、リリース手順、作者のワールドでの使用例などは [開発者向けノート（CONTRIBUTING.md）](CONTRIBUTING.md) にまとめています。

## ライセンス

[MIT License](LICENSE)
