# 体に沿う繭（CocoonBodyWrap）

シェーダー名: `mecaota/CocoonBodyWrap`

[← README に戻る](../README.md) ｜ 関連: [繭（Cocoon）](Cocoon.md) ／ [繭メッシュ（CocoonMesh）](CocoonMesh.md) ／ [繭デカール（CocoonDecal）](CocoonDecal.md) ／ [共通機能](CommonFeatures.md) ／ [Udon ギミック](UdonGimmicks.md)

## ひとことで

Udon スクリプトが毎フレーム渡すプレイヤーのボーン座標から**筒メッシュの頂点を動かし、体や束ねた手足の輪郭に沿ってぴったり巻きつく繭**を描くシェーダーです。

- [繭デカール（CocoonDecal）](CocoonDecal.md)と異なり、**深度テクスチャやリアルタイムライトの影、Projector を必要としません**。体の表面に密着するシルエットを頂点変形で直接作るため、他のオブジェクトや隣のプレイヤーに糸がにじみません。
- 立ち姿では体表の起伏に沿って密着し、座り・伏せ・倒れなど立ち姿から外れた姿勢では、体の 17 か所を包む丸みのある袋へなめらかに移行します。
- 1 つのシェーダーで **Body Wrap（近景）**・**Body Wrap Far（遠景 LOD）**・**Bone Bundle（手足などの束ね巻き）** の 3 モードを切り替えられます。
- 質感（色・ツヤ・陰影・トゥーン・リム）は [蜘蛛糸（SpiderSilk）](SpiderSilk.md) から[継承](CommonFeatures.md#質感の継承)できます。Body Wrap と Body Wrap Far ではインスペクタで調整した Look / Shape の見た目がそのまま反映され、Bone Bundle モードのみ視線・光源による艶陰影が追加されます。駆動スクリプトが渡すのはボーン座標・巻きの進み具合・裾補正だけです。
- 対応環境: Unity Built-in Render Pipeline。VRChat の Udon（UdonSharp）と組み合わせて使います。見た目専用の演出であり、プレイヤーの移動拘束は行いません。

## 3 つのモード

| モード | 用途 | 特徴 | 駆動スクリプト |
|---|---|---|---|
| **Body Wrap** | 全身を包む繭（近景） | 17 か所のボーン座標と `_WrapHeight`・`_Hem` から体の形に沿った袋を作る。法線は 5 点の中央差分で滑らかに計算 | `SpiderCocoonBodyWrapDriver` |
| **Body Wrap Far** | 全身を包む繭（遠景 LOD） | `TS_FAR` / `TS_NORMAL_FORWARD` により法線を 3 点の片側差分に簡略化し、低分割メッシュと組み合わせて遠距離の負荷を下げる | `SpiderCocoonBodyWrapDriver`（自動切替対応） |
| **Bone Bundle** | 両手首・両足首などの束ね巻き | `TS_BUNDLE` により、選んだ 2〜4 本のボーン区間を 1 つの筒で束ねて巻く | `SpiderCocoonBoneBundleDriver` |

## 同梱アセットとクイックスタート

パッケージの `Packages/com.mecaota.spider-shader/Runtime/CocoonBodyWrap/` 以下に、すぐ使えるプレハブ・マテリアル・メッシュ・UdonSharp 駆動スクリプトが同梱されています。

### 全身を包む繭（Body Wrap）を試す（コード不要）

1. 同梱の Body Wrap 用プレハブ `Runtime/CocoonBodyWrap/Prefabs/CocoonBodyWrap.prefab`（近景/遠景 LOD 設定済み）をシーンに置きます。
   - 手動で組む場合は、空の GameObject に `MeshFilter`・`MeshRenderer`・`SpiderCocoonBodyWrapDriver` を付け、同梱の `Meshes/CocoonBodyWrapNear` と `Materials/CocoonBodyWrap` を設定します。
2. `SpiderCocoonBodyWrapDriver` の **Wrap Owner On Enable** を ON にします。
3. プレハブではなく手動で構成し、遠近の LOD 切り替えも使う場合は、**Target Filter**・**Near Mesh**・**Far Mesh**・**Near Material**・**Far Material** を設定します。
4. Renderer の **Batching Static** とマテリアルの **Enable GPU Instancing** が **OFF** になっていることを確認します。
5. Play または Build & Test で確認すると、GameObject の持ち主に自動で繭が巻き付きます。

### 両手首などを束ねて巻く（Bone Bundle）を試す（コード不要）

1. 同梱の Bone Bundle 用プレハブ `Runtime/CocoonBodyWrap/Prefabs/CocoonBoneBundle.prefab` をシーンに置きます。
   - 手動で組む場合は、空の GameObject に `MeshFilter`・`MeshRenderer`・`SpiderCocoonBoneBundleDriver` を付け、`Meshes/CocoonBoneBundle` と `Materials/CocoonBoneBundle` を設定します。
2. `SpiderCocoonBoneBundleDriver` の **Bind Owner On Enable** を ON にします。
3. 既定では両前腕〜両手（`LeftLowerArm → LeftHand` と `RightLowerArm → RightHand`）を束ねます。別の部位を束ねたいときは `Count`（2〜4）と `From 0〜3` / `To 0〜3`、`Intervals` を変更します。

### 別の UdonSharp スクリプトから使う

捕獲ギミックなどから任意のプレイヤーへ付け外しする場合は、**Wrap Owner On Enable**（または **Bind Owner On Enable**）を OFF にし、全員のクライアントで公開メソッドを呼びます（駆動スクリプト自体はネットワーク同期しません）。

- 全身繭: `bodyWrapDriver.SetTarget(player, windProgress)` / `bodyWrapDriver.ClearTarget()`
- 束ね巻き: `boneBundleDriver.SetBundle(player, progress)` / `boneBundleDriver.ClearBundle()`

## しくみ（シェーダー初心者向け）

1. **身長スケーリング**: 駆動スクリプトは `player.GetAvatarEyeHeightAsMeters()` から標準身長（1.6 m）に対する倍率 `s` を求めます（0.1 m 以下なら 1）。すべてのボーン位置は、プレイヤーの足元（`GetPosition()` / `GetRotation()`）を基準としたローカル座標を `s` で割った「標準体格メートル単位」で渡します。
2. **Body Wrap の 2 種類の包み方（`TS_WrapMapped`）**:
   - **立ち姿（`TS_Standing`）**: 脚・腕・胴・頭の位置関係が立ち姿に近いときは、各部位の輪郭とすき間を滑らかにつないだ袋を作り、体の前面の凹凸も表現します。
   - **崩れた姿勢（`TS_FreePose`）**: 座り・しゃがみ・横たわりなどで立ち姿から外れると、17 か所のボーン球を水平 8 方向＋斜めの支持平面で包む滑らかな袋へ連続的に切り替わります。
   - **裾の広がり補正（`_Hem`）**: スカートなどの広がりに合わせて裾を広げる場合、`_Hem`（`x` = 裾の半径、`y` = 骨盤からの高さ）を渡します。`_Hem.x` が `0.215` 以下では無効、`0.265` で完全に効きます。
3. **Bone Bundle（`TS_BundleHullVertex` / `TS_BundleShade`）**:
   - 2〜4 本のボーン区間を `intervals` で切り出し、すべてのボーン区間を包む中心位置と向きに `targetRenderer.transform` を合わせ、各端点を**筒ローカル座標**（`_TS_A0〜3` / `_TS_B0〜3`）として渡します。
   - 両手が対象のとき（`count == 2`、`to0 == LeftHand`、`to1 == RightHand`）は手のひら・指先のボーンも取得して残り 2 枠（`_TS_A2/B2`・`_TS_A3/B3`）へ入れ、手首から先までまとめて包みます。
   - シェーダー側では 4 組（計 8 点）を水平 8 方向の支持平面で包む単一ハル（下極丸め付き）を作り、`TS_BundleShade` で螺旋の粘液帯＋下地＋ほつれ＋パール艶を描きます。
4. **巻きアニメ（`_WindEnable` / `_WindProgress`）**:
   - `_WindEnable` が ON のときは `_WindProgress`（0〜1）に応じて下から上へ糸と粘液の帯が巻き上がります。シェーダー単体の既定は OFF で、同梱マテリアル 3 種では ON にしています。

---

## 駆動スクリプト

### SpiderCocoonBodyWrapDriver

`Runtime/CocoonBodyWrap/SpiderCocoonBodyWrapDriver.cs`。`mecaota/CocoonBodyWrap`（Body Wrap / Body Wrap Far モード）を駆動します。

- 毎フレーム `PostLateUpdate`（`DefaultExecutionOrder(100)`）で 17 か所のボーン位置と `_WrapHeight`・`_Hem`・`_WindProgress` を `MaterialPropertyBlock` で渡します。
- 色の明部・影部・`_ThreadThickness`・`_GooThick`・`_GooFlat`・`_GooWebFill` などの Look / Shape プロパティは一切上書きしないため、マテリアルのインスペクタで調整した見た目がそのまま保たれます。
- ローカルプレイヤー以外の対象では、ローカルプレイヤーの頭からの距離に応じて近景・遠景のメッシュとマテリアルを 0.5 秒おきに切り替えられます（ヒステリシス付き）。ローカルプレイヤー自身は常に近景になります。

#### 設定項目

| 項目 | 既定値 | 説明 |
|---|---|---|
| Target Renderer | （空なら同じ GameObject から取得） | Body Wrap 系のマテリアルを付けた `MeshRenderer` |
| Target Filter | （空なら同じ GameObject から取得） | 近景 / 遠景でメッシュを切り替える `MeshFilter` |
| Wrap Owner On Enable | OFF | ON にすると、GameObject が有効な間、持ち主（`Networking.GetOwner`）へ自動で巻き付ける。アバター変更時や持ち主交代時にも追従する |
| Auto Update | ON | ON にすると、`PostLateUpdate` で毎フレーム現在の対象プレイヤーのボーンへ追従する。外部スクリプトから毎フレーム `ApplyPose` を呼ぶ場合は OFF にできる |
| Update Transform | ON | ON にすると、`targetRenderer` の位置・回転・スケールを毎フレーム対象プレイヤーの足元＋高さの中央・向き・`(1.75 * s, h, 1.75 * s)` へ合わせる |
| Hide When Cleared | ON | ON にすると、対象が未設定・解除・無効の間は `targetRenderer.enabled = false` にする（高さやボーン座標が未設定のまま描画されるのを防ぐため原則 ON で使う） |
| Default Wind Progress | 1 | `Wrap Owner On Enable` や `WrapLocalPlayer` で使う既定の巻きの進み具合（0〜1） |
| Default Hem | (0,0,0,0) | 既定の裾補正 `_Hem` |
| Near Mesh / Far Mesh | なし | 近景用メッシュ / 遠景用メッシュ |
| Near Material / Far Material | なし | 近景用マテリアル / 遠景用マテリアル |
| Far Distance / Near Distance | 15 / 10 | 遠景へ切り替える距離（m）と、近景へ戻す距離（m） |

#### 公開メソッド

| メソッド | 内容 |
|---|---|
| `SetTarget(VRCPlayerApi player, float windProgress)` | 対象プレイヤーと巻きの進み具合（0〜1）を設定して表示する。無効なプレイヤーなら `ClearTarget()` と同じ |
| `SetTargetById(int playerId, float windProgress)` | `playerId` 指定で対象プレイヤーと巻きの進み具合を設定する |
| `SetWindProgress(float windProgress)` | 現在の対象に対する巻きの進み具合（0〜1）を更新する |
| `SetHem(Vector4 hem)` | 裾の広がり補正（`_Hem`）を更新する |
| `ApplyPose(VRCPlayerApi player, float windProgress, Vector4 hem)` | 指定したプレイヤー・進み具合・裾補正で即座に Transform と `MaterialPropertyBlock` を更新する（外部スクリプトの `PostLateUpdate` から毎フレーム駆動する用途向け） |
| `ClearTarget()` | 対象を解除し、`Hide When Cleared` が ON なら `targetRenderer` を非表示に戻し、遠景状態もリセットする |
| `WrapLocalPlayer()` | 引数なし。ローカルプレイヤーを対象にする（UI ボタンや動作確認の `SendCustomEvent` 用） |
| `GetTarget()` | 現在の対象 `VRCPlayerApi` を返す（未設定時は `null`） |

#### スクリプトが渡す値（MaterialPropertyBlock）

| 名前 | 内容 |
|---|---|
| `_LF`・`_RF`・`_LK`・`_RK`・`_LT`・`_RT` | 左右の足首（Foot）・膝（LowerLeg）・腿（UpperLeg）。`xyz` = 足元基準のローカル位置 ÷ `s`、`w` = 半径 |
| `_LH`・`_RH`・`_LW`・`_RW`・`_LE`・`_RE`・`_LS`・`_RS` | 左右の指先（MiddleDistal）・手首（Hand）・肘（LowerArm）・肩（UpperArm）。`xyz` = ローカル位置 ÷ `s`、`w` = 半径 |
| `_Pelvis`・`_Ribs`・`_Skull` | 腰（Hips）・胸（Chest）・頭（Head）。`xyz` = ローカル位置 ÷ `s`、`w` = 半径 |
| `_WrapHeight` | 袋の高さ ÷ `s`（`head.y + 0.20 * s` を `[1.62 * s, 1.95 * s]` にクランプした値 ÷ `s`） |
| `_Hem` | `x` = 裾の半径、`y` = 骨盤からの高さ（`x <= 0.215` で無効、`0.265` で完全有効） |
| `_WindProgress` | 巻きの進み具合（0〜1） |

---

### SpiderCocoonBoneBundleDriver

`Runtime/CocoonBodyWrap/SpiderCocoonBoneBundleDriver.cs`。`mecaota/CocoonBodyWrap`（Bone Bundle モード）を駆動します。

- 指定した 2〜4 本のボーン区間から束の中心・向き・スケールを求め、`targetRenderer` の Transform を合わせてから端点・半径・進み具合を `MaterialPropertyBlock` で渡します。
- 対象が無効・進み具合が 0 以下・ボーンが読めない間は自動で `targetRenderer.enabled = false` にします。

#### 設定項目

| 項目 | 既定値 | 説明 |
|---|---|---|
| Target Renderer | （空なら同じ GameObject から取得） | Bone Bundle モードのマテリアルを付けた `Renderer` |
| Bind Owner On Enable | OFF | ON にすると、GameObject が有効な間、持ち主（`Networking.GetOwner`）へ自動で束ね巻きを適用する |
| Default Progress | 1 | `Bind Owner On Enable` や `BindLocalPlayer` で使う既定の進み具合（0〜1） |
| Count | 2 | 束ねるボーン区間の本数（2〜4） |
| From 0〜3 / To 0〜3 | 0・1 は左右の `LowerArm → Hand` | 束ねる各区間の始点・終点の `HumanBodyBones`（Udon は `HumanBodyBones[]` をシリアライズできないため個別フィールドで持つ） |
| Intervals | `(0.7, 1)` × 2 | 各区間の始点〜終点の切り出し割合（0 = `from`、1 = `to`）。`Count` 本以上の要素が必要 |
| Radius | 0.05 | 基準となる束ね太さの半径（目の高さ 1.6 m 基準） |

#### 公開メソッド

| メソッド | 内容 |
|---|---|
| `SetBundle(VRCPlayerApi player, float progress)` | 対象プレイヤーと巻きの進み具合（0〜1）を設定する。`player` が無効または `progress <= 0` で非表示にする |
| `SetBundleById(int playerId, float progress)` | `playerId` 指定で対象プレイヤーと進み具合を設定する |
| `ClearBundle()` | 対象を解除して `targetRenderer` を非表示にする |
| `BindLocalPlayer()` | 引数なし。ローカルプレイヤーを対象にする（UI ボタンや動作確認の `SendCustomEvent` 用） |
| `GetTarget()` | 現在の対象 `VRCPlayerApi` を返す（未設定時は `null`） |

#### スクリプトが渡す値（MaterialPropertyBlock）

| 名前 | 内容 |
|---|---|
| `_TS_A0`〜`_TS_A3` / `_TS_B0`〜`_TS_B3` | 筒ローカルの始点・終点（`xyz`）と半径（`w`）。`count < 4` の未使用枠は先の組から複写する |
| `_WindProgress` | 巻きの進み具合（0〜1） |

---

## インスペクタの項目（シェーダー）

質感（紫）の 21 項目は [共通機能のページ](CommonFeatures.md#継承する-21-項目) を参照してください。糸のデザイン・巻きのレイアウト・レイヤー・粘液の形・粘液の膜・粘液の細部の基本構造は [繭（Cocoon）](Cocoon.md#インスペクタの項目) および [繭メッシュ（CocoonMesh）](CocoonMesh.md#固有主な項目) と共通です。

| カテゴリ | 主な項目（内部名） | 説明 |
|---|---|---|
| 袋繭・束ねモード（固有） | `_WrapMode`（`Body Wrap` / `Body Wrap Far` / `Bone Bundle`） | 0 = 体沿い近景、1 = 体沿い遠景（`TS_FAR`）、2 = ボーン束ね（`TS_BUNDLE`） |
| 糸のデザイン・巻きのレイアウト・レイヤー | `_ThreadThickness`・`_WindingCount`・`_FiberAngle`・`_LayerCount` など | 糸の本数・太さ・角度・重なりを調整する（`_LayerPosStepX` は円周方向、`_LayerPosStepY` は軸方向） |
| 粘液の形・膜・細部 | `_GooThick`・`_GooFlat`・`_GooWebFill`・`_GooFiberMix` など | 粘液の帯の丸みや平たさ、糸の間の膜、繊維の筋を調整する |
| 巻きアニメ | `_WindEnable`・`_WindProgress` | `_WindEnable` を ON（シェーダー既定は OFF、同梱マテリアルは ON）にすると `_WindProgress`（0〜1）に応じて巻き上がる（通常は駆動スクリプトが `_WindProgress` を渡す） |
| レンダーステート | `_GlueStencilRef`（既定 0）・`_GlueStencilReadMask`（既定 208） | 視界ジャック（128）・蜘蛛糸の芯（64）・蜘蛛の体（16）を避けて描画するためのステンシル設定。繭プロジェクターと組むときは 32 / 240 にする |
| 詳細設定 | Render Queue（既定 `Transparent+5` = 3005）・Enable GPU Instancing | `#pragma multi_compile_instancing` は含まれるが、ボーン座標を `MaterialPropertyBlock` で渡す処理やオブジェクト空間座標がバッチ化と競合するため OFF のままにする |

## 注意・制約

- **Batching Static と Enable GPU Instancing は必ず OFF** にしてください。シェーダーには `#pragma multi_compile_instancing` と `DisableBatching = True` が指定されています。ただし、駆動スクリプトがボーン座標を `MaterialPropertyBlock` で渡す仕組みや `DisableBatching` 前提のオブジェクト空間座標は GPU Instancing のバッチ処理と競合するため、有効にすると変形が崩れます。
- **有効な高さとボーン座標が渡る前に描画しない**: `_WrapHeight` 自体はシェーダー内で `1e-4` 以上にクランプされるため高さ 0 でのゼロ除算による NaN は起きませんが、高さやボーン座標が未設定のまま Renderer を有効にすると正しい形状になりません。必ず駆動スクリプトの制御下で表示してください（`Hide When Cleared` は ON のまま推奨）。
- **専用メッシュの Bounds**: 崩れた姿勢や束ね巻きでは元の単位円柱より大きく広がるため、バウンズを十分に広げた同梱メッシュを使ってください（画面端で消えるのを防ぎます）。
- **対象退室時の自動解除**: 駆動中のプレイヤーが退室すると、両スクリプトとも `OnPlayerLeft` で自動的に表示を解除します。
- **同期はしません**: 両スクリプトとも `[UdonBehaviourSyncMode(BehaviourSyncMode.None)]` です。全員に同じ状態を見せたいときは、捕獲を同期しているギミック側から全員のクライアントで `SetTarget` / `SetBundle` / `ClearTarget` / `ClearBundle` を呼んでください。

## 関連ファイル

| ファイル | 内容 |
|---|---|
| `Runtime/CocoonBodyWrap.shader` | `mecaota/CocoonBodyWrap` シェーダー本体 |
| `Runtime/CocoonBodyWrap/` | 同梱マテリアル・同梱メッシュ・同梱プレハブ・駆動スクリプト |
| `Runtime/CocoonBodyWrap/SpiderCocoonBodyWrapDriver.cs` | Body Wrap / Body Wrap Far 用の UdonSharp 駆動スクリプト |
| `Runtime/CocoonBodyWrap/SpiderCocoonBoneBundleDriver.cs` | Bone Bundle 用の UdonSharp 駆動スクリプト |
| `Runtime/CGINC/SpiderCocoon_BodyWrap.cginc` | 体の形に沿う袋の頂点変形・裾補正・束ね筒の計算 |
| `Runtime/CGINC/SpiderCocoon_Core.cginc` / `_Goo.cginc` / `SpiderGoo_Shading.cginc` / `SpiderSilk_Look.cginc` | 共通コア・粘液の帯・塗り・質感 uniform |
