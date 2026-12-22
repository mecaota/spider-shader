# Spider Shaders（com.mecaota.spider-shader）

蜘蛛の巣・繭で捕らわれる「疑似拘束」を表現するための、VRChat アバター・ワールド両用のシェーダー集です。**Unity Built-in Render Pipeline 専用**（URP / HDRP 非対応）。

使い方とすべての設定項目の説明は、GitHub のドキュメントにまとめています。

- [README（概要・インストール・はじめての使い方・困ったとき）](https://github.com/mecaota/spider-shader#readme)

## シェーダー

| シェーダー | 何を描くか | ドキュメント |
|---|---|---|
| `mecaota/SpiderSilk` | 蜘蛛糸（Trail / Particle Trails / LineRenderer） | [蜘蛛糸](https://github.com/mecaota/spider-shader/blob/main/docs/SpiderSilk.md) |
| `mecaota/SpiderWeb` | 蜘蛛の巣（平面・球・扇形・曲面） | [蜘蛛の巣](https://github.com/mecaota/spider-shader/blob/main/docs/SpiderWeb.md) |
| `mecaota/Cocoon` | 円柱の繭（中に入ると内壁に包まれる） | [繭](https://github.com/mecaota/spider-shader/blob/main/docs/Cocoon.md) |
| `mecaota/CocoonMesh` | ふつうのメッシュの表面に、繭デカールと同じ巻きの帯を描く（`_WindProgress` で巻きが進む） | [繭メッシュ](https://github.com/mecaota/spider-shader/blob/main/docs/CocoonMesh.md) |
| `mecaota/CocoonDecal` | 体の表面に張り付く繭（PC 専用・影付きライト必須） | [繭デカール](https://github.com/mecaota/spider-shader/blob/main/docs/CocoonDecal.md) |
| `mecaota/SpiderWebDrape` | 体にかぶさる粘液のシート（PC 専用・焼き込みが必要） | [蜘蛛の巣ドレープ](https://github.com/mecaota/spider-shader/blob/main/docs/SpiderWebDrape.md) |
| `mecaota/SpiderSilkNet` | 不規則な網（籠目の籠・張り巣の板。絵柄の画像とメッシュは `Runtime/SilkNet`） | [糸の網](https://github.com/mecaota/spider-shader/blob/main/docs/SpiderSilkNet.md) |
| `mecaota/CocoonProjector` | 体に張り付く繭をアバターにだけ描くための目印（試験実装・PC 専用。駆動は `Runtime/CocoonProjectorMask`） | [繭プロジェクター](https://github.com/mecaota/spider-shader/blob/main/docs/CocoonProjector.md) |
| `mecaota/CocoonBodyWrap` | ボーン座標に沿って体を包む袋・手足を束ねる繭（駆動とプレハブ等は `Runtime/CocoonBodyWrap`） | [体に沿う繭](https://github.com/mecaota/spider-shader/blob/main/docs/CocoonBodyWrap.md) |

## 共通機能・Udon ギミック

- [共通機能](https://github.com/mecaota/spider-shader/blob/main/docs/CommonFeatures.md) — インスペクタの見方・質感の継承・プリセット・Editor のメニュー
- [Udon ギミック](https://github.com/mecaota/spider-shader/blob/main/docs/UdonGimmicks.md) — 接触追従の変形（`Runtime/SurfaceContactDeformer`）・繭のまとめ描き（`Runtime/CocoonGroupLinker`）・体に覆いかぶさる変形（`Runtime/WebDrape`）・体に沿う繭と束ね巻き（`Runtime/CocoonBodyWrap`）
  - 接触追従の変形は、どのスロットに誰のどの部位が付いているかを別のスクリプトから読めます（[スロットの状態を外から読む](https://github.com/mecaota/spider-shader/blob/main/docs/UdonGimmicks.md#スロットの状態を外から読む)）

## 動作環境

- Unity 6000.0.67f1 / Built-in Render Pipeline
- VRChat SDK 3.8.1 以上（Avatars / Worlds のどちらでも可。同梱の Udon スクリプトは Worlds SDK があるときだけ有効）

## ライセンス

MIT License（同梱の `LICENSE`）
