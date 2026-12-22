# 開発者向けノート

このリポジトリを改造・保守する人向けの情報です。シェーダーを使うだけなら、[README](README.md) と [docs/](docs/) を参照してください。

## リポジトリ構成

[vrchat-community/template-package](https://github.com/vrchat-community/template-package) に準拠した VPM パッケージのリポジトリです。

```text
README.md                             利用者向けの入口（配布ページにも埋め込まれる）
CONTRIBUTING.md                       このファイル（開発者向けノート）
Packages/com.mecaota.spider-shader/   パッケージ本体（VCC で配布される範囲）
  package.json                        VPM パッケージの定義（バージョンは Bump Version の PR で上げる）
  README.md                           パッケージ内の入口（docs/ へのリンクのみ）
  Runtime/                            シェーダー（*.shader）と共通コード（CGINC/*.cginc）
    CocoonBodyWrap/                   体に沿う繭・束ね巻きの Udon（SpiderCocoonBodyWrapDriver・SpiderCocoonBoneBundleDriver）とマテリアル・メッシュ・プレハブ
    CocoonGroupLinker/                繭のまとめ描きの Udon
    CocoonProjectorMask/              繭プロジェクターを駆動する Udon（SpiderCocoonProjectorMaskDriver）
    SurfaceContactDeformer/           接触追従の変形の Udon
    WebDrape/                         体に覆いかぶさる変形を駆動する Udon（SpiderWebDrapeDriver）
    WebBake/                          巣の lilToon 焼き込みの控え（エディター専用のコンポーネント）
    SilkNet/                          糸の網の標準マテリアル（Materials/）・メッシュ（Meshes/）・焼いた絵柄（Patterns/）
  Editor/                             カスタムインスペクタ・各種エディターツール（Editor 専用）
    SpiderCocoonShaderGUI.cs          全シェーダー共通のカスタムインスペクタ（繭プロジェクターを除く）
    SpiderSilkLook*.cs                質感の継承（同期・パネル・一覧・一致チェック）
    SpiderShaderPreset*.cs            マテリアルプリセット（保存・適用・パネル・ユーティリティ）
    SpiderGooSheet*.cs                蜘蛛の巣ドレープの模様の焼き込み・管理パネル
    WebPlaneMeshGenerator.cs          蜘蛛の巣用の平面メッシュ生成ツール
    CocoonGroupLinkerEditor.cs        CocoonGroupLinker のインスペクタ補助
    SilkNet/                          糸の網の絵柄生成器（SilkNetPatternCore.cs）・焼き直し・メッシュ生成・マテリアル補助
    SpiderWeb*Bake*.cs                巣の lilToon 焼き込み（確認画面・控え・ビルド除去、スナップショット用を含む）
    Shaders/, CGINC/                  焼き込み用シェーダー（蜘蛛の巣ドレープ用と、巣の lilToon 焼き込み用の SpiderWebBaker.shader）
  Presets/                            標準プリセット（SpiderShaderPreset アセット）
docs/                                 利用者向けドキュメント（シェーダーごと＋共通機能＋Udon ギミック）
Website/                              配布ページのテンプレート
.github/workflows/                    リリース・バージョンを上げる PR・VPM リスティングの自動生成
.github/scripts/                      リスティング（index.json）と配布ページの生成スクリプト
```

- `Editor/` のスクリプトは `includePlatforms: Editor` の asmdef で分けてあり、ワールドのビルドには含まれません。VRChat SDK（`com.vrchat.base`）があるときだけ `SPIDER_SHADER_VRCSDK` が定義され、Build & Upload 直前の質感同期が有効になります。
- パッケージはアバター・ワールド両用のため、`package.json` の `vpmDependencies` は `com.vrchat.base` にしています（`com.vrchat.worlds` にすると VCC / ALCOM がアバター用プロジェクトに表示しません）。
- `Runtime/` の asmdef（`com.mecaota.spider-shader`）は `VRC.Udon`・`UdonSharp.Runtime` を参照する Udon スクリプト用で、`com.vrchat.worlds` があるときだけ定義される `SPIDER_SHADER_WORLDS` を `defineConstraints` にしています（アバター用プロジェクトではコンパイルされません）。Udon を使わないランタイムのコードをここに置かないでください。
- 巣の焼き込みの控え（`Runtime/WebBake/SpiderWebBakeBackup.cs`）はアバター用プロジェクトでも使うため、別の asmdef（`com.mecaota.spider-shader.WebBake`）に分けています。
- `Editor/` の asmdef は両方の asmdef を参照しています。Udon の型を使う Editor スクリプト（`CocoonGroupLinkerEditor.cs`）は `#if SPIDER_SHADER_WORLDS` で囲んでください。
- `com.vrchat.avatars` があるときは `SPIDER_SHADER_AVATARS` が定義されます。Udon が必須のマテリアルの判定は `SpiderShaderUdonRequirement.GetReason`（`Editor/SpiderShaderEditorUtility.cs`）にまとめてあり、アバターに付けたときのエラー（`SpiderShaderAvatarGuard`）、アップロードの停止（`SpiderShaderAvatarBuildGuard`）、マテリアルのインスペクターのエラー表示が使います。Udon が必須のシェーダーや設定を増やしたら、ここに足してください。lilToon は直接参照せず、`Shader.Find` とリフレクションで探すため、lilToon の無いプロジェクトでもコンパイルが通ります。

## シェーダーと共通コード（CGINC）の関係

各シェーダーは同じ `Runtime/` 内の `CGINC/` を相対パスで include しています。フォルダ構造は変えないでください。

| CGINC | 役割 | 使うシェーダー |
|---|---|---|
| `SpiderSilk_Look.cginc` | 質感 21 項目の uniform 宣言（**宣言はここだけ**） | 繭プロジェクターを除く全 8 シェーダー（`SpiderCocoon_Common` / `SpiderGoo_Shading` 経由） |
| `SpiderCocoon_Core.cginc` | 繭系シェーダー共通の標準 include スタック | 繭・繭メッシュ・体に沿う繭（CocoonBodyWrap） |
| `SpiderGoo_Shading.cginc` | 粘液の塗り（丸い断面・トゥーン・ハイライト・輪郭線・透け） | 糸・蜘蛛の巣・繭・繭メッシュ・繭デカール・体に沿う繭・蜘蛛の巣ドレープ・糸の網 |
| `SpiderCocoon_Common.cginc` / `SpiderCocoon_Noise.cginc` / `SpiderCocoon_Thread.cginc` / `SpiderCocoon_Lighting.cginc` | 共通の uniform・ノイズ・糸の位相・リムライト・陰影・揺れ | 糸・蜘蛛の巣・繭・繭メッシュ・繭デカール・体に沿う繭・蜘蛛の巣ドレープ・糸の網 |
| `SpiderCocoon_Compose.cginc` | 乾いた糸のレイヤー合成（`SC_CompositeLayers`） | 蜘蛛糸（乾いた糸モード）。繭系シェーダーは使用しない |
| `SpiderThread_Goo.cginc` | 粘液の束・膜の距離場（`STG_GooField`） | 蜘蛛糸、蜘蛛の巣ドレープの焼き込み、繭デカール（`SpiderCocoon_Sheet.cginc` 経由） |
| `SpiderCocoon_Goo.cginc` | 繭の粘液の帯・巻きアニメ（`SC_CompositeGoo`） | 繭・繭メッシュ・繭デカール・体に沿う繭 |
| `SpiderCocoon_VisionJack.cginc` | 視界ジャック（包まれ演出） | 繭・繭デカール |
| `SpiderCocoon_Group.cginc` / `_GroupShell.cginc` | くっついた繭のまとめ描き・まとめ繭（レイマーチ） | 繭デカール |
| `SpiderCocoon_Sheet.cginc` | 表面の模様「蜘蛛の巣ドレープ風」（`_SurfaceStyle`） | 繭デカール |
| `SpiderWeb_Core.cginc` | 巣の頂点・フラグメントの処理（`SpiderWeb.shader` の本体） | 巣、巣の lilToon 焼き込み |
| `SpiderCocoon_Pull.cginc` | 接触追従の変形（`SC_PULL_MAX = 16`） | 巣・繭・蜘蛛の巣ドレープ |
| `SpiderCocoon_BodyWrap.cginc` | 体の形に沿う袋や束ね筒の頂点変形と裾の広がり補正 | 体に沿う繭（CocoonBodyWrap） |
| `SpiderWeb_Drape.cginc` | 体に覆いかぶさる変形（`SW_DRAPE_MAX = 20`） | 巣・蜘蛛の巣ドレープ・糸の網 |
| `SpiderSilk_Motion.cginc` | 揺れ・重力たゆみの波形 | 糸・巣 |
| `SpiderGooSheet_BakedPattern.cginc` | 焼き込んだ模様の読み取り | 蜘蛛の巣ドレープ・糸の網 |
| `SpiderSilkNet_Core.cginc` | 糸の網の頂点・画素の処理（`SpiderSilkNet.shader` 本体の 3 パス共通） | 糸の網 |

- `SpiderWeb_Core.cginc` は、`SW_BAKE` を定義して include すると視線と光の向きが焼き込み用に置き換わります。これにより、巣の lilToon 焼き込み用の `Editor/Shaders/SpiderWebBaker.shader` と同じ計算式を共有します。
- `SpiderCocoon_BodyWrap.cginc` は、通常時（`TS_WrapVertex`・`TS_WrapMapped`・`TS_ApplyHem`）と `TS_BUNDLE` 定義時（同梱の `CocoonBodyWrap.shader` は単一ハル生成の `TS_BundleHullVertex` と `TS_BundleShade` を使用）で処理を切り替えます。
- インスペクタは、繭プロジェクターを除く全シェーダー共通の `Editor/SpiderCocoonShaderGUI.cs` が描画します。

## 変更するときの約束

- **質感 21 項目**は、名前・型・範囲・既定値・属性を全 8 シェーダー（継承元の蜘蛛糸と継承先の 7 つ）で完全に一致させます。追加や削除の際は `Runtime/CGINC/SpiderSilk_Look.cginc`、`Editor/SpiderSilkLook.cs`（`Props`）、8 つの `.shader` の Properties を一緒に更新してください。メニュー **Tools > SpiderShader > 質感プロパティの一致チェック** で検証でき、一致しない間は自動同期が止まります。
- **新しいプロパティ**は `SpiderCocoonShaderGUI.cs` の `Categories` 表に登録してください。未登録だと「その他（未分類）」に表示されます。プリセットでの扱い（`Part` = Look / Shape / Gimmick、`Hidden`）もここで決め、Udon が実行時に渡す値は `RuntimeOnlyProps` に入れてプリセットから除外します。
- ShaderLab の属性の引数（`[Header(...)]` など）は ASCII のみにします。日本語を書くとパースエラーになります（表示名の日本語は問題ありません）。
- **ステンシルのビット**: 繭の視界ジャック 128（`_StencilRef`）、蜘蛛糸の芯 64（`_SilkStencilBit`）、繭プロジェクター 32（`_StencilReceiverBit`）、蜘蛛の体 16（ワールド側のシェーダーが立てる）を使います。デカールの体表 glue は `_GlueStencilRef` / `_GlueStencilReadMask`（既定 0 / 208 = 128 + 64 + 16、繭プロジェクターと組むときは 32 / 240）を使うため、ビットを変えたら合計もそろえてください。
- **描画順**: 蜘蛛糸は `Transparent-10`、繭プロジェクターは `Transparent-100`、体に沿う繭（CocoonBodyWrap）は `Transparent+5`、その他は `Transparent` です。理由は[蜘蛛糸の「描画順とステンシル」](docs/SpiderSilk.md#描画順とステンシル)を参照してください。
- **上限値の対応**:
  - 接触追従: `SC_PULL_MAX` = `SurfaceContactDeformer.MaxSlots` = 16。状態を読む API が int のビットマスクを使うため、32 以下に限ります（超えるとコンパイルエラーになります）。
  - まとめ描き: `SCG_MAX_MEMBERS` = `CocoonGroupLinker.MaxMembers` = 16。
  - 覆いかぶさる変形: `SW_DRAPE_MAX` = `SpiderWebDrapeDriver.MaxCapsules` = 20。
- 新しい UdonSharp スクリプトのプログラムアセット（`.asset`）は、`sourceCsScript` だけを指した空のものを置いています。Unity で開いたときに UdonSharp がコンパイルして中身を作るので、作り直された `.asset` はそのままコミットして構いません。
- 次の 6 シェーダーはオブジェクト空間の座標を使うため、`DisableBatching` タグを付けています。
  - `Cocoon`・`CocoonMesh`・`CocoonDecal`・`CocoonBodyWrap`・`SpiderSilkNet`・`CocoonProjector`
- 巣の lilToon 焼き込み（`Editor/SpiderWebLilToonBaker.cs`）の焼き方を変えたら `ToolVersion` を上げます。`SpiderWeb_Core.cginc` を変えると焼き込みの色も変わりますが、焼いた巣には自動で反映されないため焼き直しが必要です。

## ドキュメントの方針

- 利用者向けの説明は `docs/` が正本です。パッケージ内の `README.md` と `Runtime/SurfaceContactDeformer/readme.md` は、VCC で入れた人向けに `docs/` へのリンクだけを置いています。
- プロパティを追加・変更したら、対応する docs の表（表示名・内部名・既定値）も更新します。表はインスペクタの並び順にそろえています。
- ルートの `README.md` は配布ページ（GitHub Pages）にも埋め込まれます（`.github/scripts/build.mjs`）。先頭の `# 見出し` は削られ、相対リンクは `main` ブランチの GitHub の URL に書き換わります。そのため `README.md` には利用者向けの内容だけを書き、開発者向けの内容はこのファイルに分けています。

## リリース手順（メンテナ向け）

1. 初回のみ、GitHub リポジトリの「Settings > Secrets and variables > Actions」でリポジトリ変数 `PACKAGE_NAME` に `com.mecaota.spider-shader` を設定します。
2. 初回のみ、「Settings > Pages > Source」を「GitHub Actions」に設定します。
3. Actions タブの「Bump Version」から「Run workflow」を開き、ブランチは `main` のまま、公開済みの最新より上の `version`（例: `1.2.3`）を入力して実行します。
   - `package.json` の `version` だけを書き換えた Pull Request が `bump-version/<バージョン>` から作成されるので、マージします。同じバージョンで再実行すると既存のブランチと PR が更新されるため、このブランチには手でコミットしないでください。
   - Pull Request を自動作成するには「Settings > Actions > General」の「Allow GitHub Actions to create and approve pull requests」をオンにします。オフの場合は実行結果に作成用リンクが出ます。
   - この設定はワークフローに PR の承認も許す点と、`GITHUB_TOKEN` で作った PR では他のワークフローが動かない点に注意してください。なお、機能追加の PR では `version` を上げなくて構いません。
4. Pull Request をマージすると「Build Release」が自動で走り、zip と unitypackage 付きの Release が作成されます。続けて「Build Repo Listing」が GitHub Pages のリスティングと配布ページを更新します。`package.json` がすでにその版で PR が作られなかった場合は、Actions タブから「Build Release」を手動実行してください。
5. `README.md` や `Website/` の変更を `main` に push した場合は、「Build Repo Listing」が自動実行されて配布ページが更新されます。GitHub 上で手動作成・編集した Release を反映するには、「Build Repo Listing」を手動実行してください。

## 作者のワールド（WebbedWorld）での使用例と経緯

作者のワールド（WebbedWorld、このリポジトリには含まれません）での使い方と設計判断のメモです。ここに出てくるアセット・メニュー・スクリプトは**パッケージには入っていません**。

**蜘蛛の巣**

- 縦糸の粘液感 `_SpokeGoo` の使い分け: 飛ばした巣（`Web` / `BossWebContact` / `StickyNet` / `ScatterNet` / `WebContactParticle`）は 1、固定設置の巣（`WebContact` / `WebContactStation` / `HomeWeb` / `TreeGimmickWebArea` / `WebFan`）は 0 にしています。`Web.mat` はパーティクル用のため 1 とし、固定設置のバリアントが 0 で上書きしています。フォトコーナーの `WebOrbAmbient` は 1 に戻したバリアント `WebContactParticle.mat` を使っています。
- `Assets/mecaota/materials/WebFan.mat`: 中心 `(-0.94, -0.94)`、開き 90°、向き 45°、半径 0.94 の扇形です。
- 木の根元の巣 `TreeWebStations`（131 個）: 幹の正面・地面から 1.75 m にハブがあり、両端の縦糸は幹を左右 95° まで回り込んで根元へ降り、外周は地面に接地する曲面の扇形です。
  - メッシュは木ごとに `Tools/SpiderPhoto/Unit11b Fit Tree Web Fans`（`Assets/Editor/SpiderPhotoGimmick/TreeWebFanBuilder.cs`）が幹の太さと地形の高さを測って生成し、`Assets/mecaota/models/TreeWebFanMeshes.asset` に保存します。
  - UV は曲面の展開図で、UV の半径はハブから曲面に沿った長さ（1 UV = 2.4 m）とし、共通マテリアル `WebContactStation.mat` の開き角度 117° に合わせています。
  - `SurfaceContactDeformer` の `Shape = TreeFan` はメッシュ生成と同じ式で面の高さと傾きを求め、木ごとの値をツールが `Tree*` 項目に書き込みます。
- 縦横の質感の比較用に、`Assets/mecaota/WebAppearanceTests` に 4 種類（横のみ・縦のみ・両方・両方なし）の材質と比較 Prefab を置いています（EditorOnly 設定のためアップロードされません）。

**蜘蛛糸・質感の継承**

- 継承元はすべて `SpiderThreadGoo.mat` の Material Variant です。
- 捕獲後の接続糸（Chaise・Stationary）は 33 点に分割し、MaterialPropertyBlock で長さとたわみを渡しています。蜘蛛自身の降下ロープはたわみの対象外です。
- 旧式の射出糸には `SpiderThreadGravity.mat` を用意し、吊り下げなどが共有する `SpiderThread.mat` の設定は変えていません。射出パーティクルの Min Vertex Distance は 0.08 m です。

**繭・繭デカール**

- 吊り下げギミックの `HangingWrap.mat` は `_WrapFacing` = 0.2 です。
- 繭をボーンに追従させる `PlayerBoneConstraint` / `PlayerBoneDirectionConstraint` はワールド側の実装です。`alongBone`（骨の長さに対する割合）で位置をずらし、吊り下げギミックの太ももの繭では 0.35 を指定しています。
- 巻きアニメの `_WindProgress` はワールド側の `BossSpiderController` が MaterialPropertyBlock で渡します。

**接触追従の変形**

- 固定設置の巣（木のステーション・`Web/WebPlane`・`Nest/WebPlane`・`Web/WebSphere`・フォトコーナーの足元/手の巣）は [推奨設定の例](docs/UdonGimmicks.md#推奨設定の例地面木などに固定した巣) の値でそろえ、`Tools/SpiderPhoto` の Unit9／10／11 も同じ設定で生成します。飛ばした網（`StickyNet`）は対象外です。
- 木のステーション（`TreeWebStation.prefab`）の効果音は子の `StickySE`（`audios/sticky.wav`、3D）です。
- `Capture Only Below Surface` は落とし穴の巣（`FootTrapWeb`）用です。
- 以前あった「ボーンへの粘着追従」（`_PullAdhesion`・`_PullContactSize`・`_PullContactThicken`・`_PullEdgePin`）は描画に使っていなかったため撤去しました。

**蜘蛛の巣ドレープ**

- 2026-10-08 に採用しました。それまで試した蜘蛛の巣ドレープ系（`SpiderGooQuadNet` / `Decal`、`SpiderGooWrapDecal`、`SpiderGooDotWeb`、`SpiderGooLayeredWeb`、`SpiderGooLayeredWebBaked`、`SpiderGooSilkGridBaked`）は、このシェーダーに置き換えて同日に撤去しています（いずれもこのリポジトリには入っていません）。経緯と比較画像は WebbedWorld の `WorkLogs/2026-10-08-silk-grid/` と `WorkLogs/2026-10-08-goo-sheet/` に残しています。
- 見本は `Tools/Spider Dungeon/WebbedWorld/Build Goo Sheet Samples` で `Assets/mecaota/GooNet/` に生成します（2 層・3 模様・圧縮、質感は `SilkLook_CaptureNet` を継承）。
  - `GooSilkSheetCapture.mat`: 投げ網用（`CaptureDrape.mat` から Drape・Pull・外形の半径を写す）
  - `GooSilkSheetSample.mat`: 板・球・円柱に貼る見本（外形の半径 0.71）
  - `GooSilkSheetFloor.mat`: 覆いかぶせるゾーンの床の円
  - `GooNetWrapZone.prefab`: 床の円に立った人へ粘液シートを頭の上から落として全身にかぶせる見本（最大 4 人）。落とす向きは円に入った本人が決め、ネットワークイベントで全員へ伝えます。中身は `GooNetWrapZone`（Udon、NoVariableSync）と 1 人 1 枚の `CaptureNetDrape`（投げ網と同じ `Drop` → `Land`）です。
- 投げ網 `CaptureNetDrape` では WebPlane（1 m 四方）を約 1.95 倍に広げるため、帯の幅 0.12 は約 23 cm になります。
- 軽量化（2026-10-08）: 深度を一番内側の層だけ書くようにして 16 パスから 9 パスへ減らし、投げ網は 33×33 頂点の専用メッシュ `GooSheetPlane33.asset`（WebbedWorld のビルダーが生成）へ切り替えました。
- 体に被せた投げ網 1 枚の追加時間（Unity Editor・1080p・RX 9070 XT、網を出した時と消した時の差）。比べられるのは同じ計測回の中だけです:

| | 寄り | 全身 2.6 m | 遠く 8 m |
|---|---:|---:|---:|
| 2 層・軽量化前（16 パス・65×65） | +0.49 ms | +0.20 ms | +0.11 ms |
| 2 層・軽量化後（9 パス・33×33） | +0.28 ms | +0.13 ms | +0.10 ms |
| 3 層・軽量化前 | +0.61 ms | +0.26 ms | +0.21 ms |
| 3 層・軽量化後 | +0.33 ms | +0.15 ms | +0.09 ms |

焼き込みの解像度を 1024 から 512 へ下げたり、使わない層のパスを削ったりしても速さは変わりませんでした（512 ではメモリ使用量が 12 MiB から 3 MiB に減ります）。

**巣の lilToon 焼き込み**

- 2026-10-14 に追加しました。ワールド固有のスクリプトの個別説明（`AerialWebWall`・`HammockWebTrap`・`BossStickyNetManager`・`PitfallWebTrap`）と、焼けない網（`CaptureNetDrape`・`SpiderSilkShooter`）の登録は、パッケージ 0.9.0 でパッケージ本体から外しました。
- ワールドの Editor コードから `SpiderWebLilToonBaker.RegisterKnownScript` で登録して使います（`AerialWebWall` は `cullOnDistance` / `cullOffDistance` を読んで説明に入れます）。未登録のスクリプトは一般の説明（レンダラー参照は【注意】、GameObject 参照は【参考】）になり、捕獲網も `_DrapeEnable` が OFF なら焼ける判定になります（SkinnedMeshRenderer とパーティクルの網は登録しなくても除外されます）。
- `SpiderWeb_Core.cginc` を `SpiderWeb.shader` から切り出す前後で、巣の描画は 19 構図で画素が一致し、D3D11 のバイトコードも 16 バリアントすべてで一致しました。
- 巣だけの描画時間（2026-10-14、Unity Editor、1080p 全画面、RX 9070 XT、MSAA なし、巣を消した画面との差）:

| 巣 | 元 | 焼いたあと |
|---|---:|---:|
| WebPlane の巣 | 0.72 ms | 0.22 ms |
| 木の扇の巣 | 0.96 ms | 0.34 ms |
| 空中の巣の板 | 0.67 ms | 0.06 ms |

MSAA 4x でも 62〜77% 減りました。画面に巣が小さく写るときは差も小さくなります。実機の VRChat（VR・鏡・多人数）では未計測です。

- 被覆率を保つミップの実測: 空中の巣の板は 2048 段 24.55% → 32 段 24.81% でした（通常の平均では 32 段で 1.27% まで減ります）。木の扇の巣は 34.66% → 36.72%（+2.06 ポイント）でした。1×1〜16×16 の段は画素が少ないため割合が粗くなります。
