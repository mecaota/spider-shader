# Udon ギミック（変形・まとめ描き）

[← README に戻る](../README.md)

シェーダーだけではできない「プレイヤーの手足に合わせて動く」表現を、Udon（UdonSharp）と組み合わせて作るためのページです。

| ギミック | 同梱 | 対応シェーダー | 何ができるか |
|---|---|---|---|
| [接触追従の変形](#接触追従の変形surfacecontactdeformer) | ○ `SurfaceContactDeformer` | 蜘蛛の巣・繭・蜘蛛の巣ドレープ | 手足が触れた所が貼り付き、上げると伸び、押すと凹む |
| [繭のまとめ描き](#繭のまとめ描きcocoongrouplinker) | ○ `CocoonGroupLinker` | 体に張り付く繭 | くっついた複数の繭を、同じ糸でまとめて巻いたように描く |
| [体に覆いかぶさる変形](#体に覆いかぶさる変形drape) | ○ `SpiderWebDrapeDriver` | 蜘蛛の巣・蜘蛛の巣ドレープ・糸の網 | 投げた網が体の形に沿ってかぶさる |
| [繭プロジェクターの駆動](CocoonProjector.md#駆動スクリプトspidercocoonprojectormaskdriver) | ○ `SpiderCocoonProjectorMaskDriver` | 繭プロジェクター（体に張り付く繭と組む） | 体に張り付く繭を、捕まった人のアバターにだけ描く |
| [体に沿う繭（Body Wrap）](CocoonBodyWrap.md#spidercocoonbodywrapdriver) | ○ `SpiderCocoonBodyWrapDriver` | 体に沿う繭（`mecaota/CocoonBodyWrap`） | 17 か所のボーン座標に沿って全身を包む袋を変形し、遠近 LOD も切り替える |
| [束ね巻き（Bone Bundle）](CocoonBodyWrap.md#spidercocoonbonebundledriver) | ○ `SpiderCocoonBoneBundleDriver` | 体に沿う繭（Bone Bundle モード） | 選んだ 2〜4 本のボーン区間（両手首など）を 1 つの筒で束ねて巻く |

**前提**: VRChat Worlds SDK 3.8.1 以上（UdonSharp を含む）が入ったプロジェクトが必要です。

蜘蛛が糸を撃って捕まえるなどのギミック本体は、このパッケージには入っていません。別のパッケージ（`com.mecaota.spider-gimmick`・`com.mecaota.gunner`）を参照してください。

### しくみの共通点（初心者向け）

シェーダーは GPU で動くため、プレイヤーの足などのボーン位置を直接知ることができません。そこで Udon が毎フレームボーンの位置を読み、**MaterialPropertyBlock** で Renderer ごとにシェーダーへ渡します。

- **MaterialPropertyBlock** を使うと、元の `.mat` アセットを書き換えずに個々のオブジェクトへ異なる値を渡せます。
- MaterialPropertyBlock で渡す値は `.mat` に保存されず、インスペクタにも出ません（「Udonが設定」と書かれた項目はその目印です）。

---

## 接触追従の変形（SurfaceContactDeformer）

地面に張った蜘蛛の巣に足を踏み入れると足が捕らわれ、**足を上げると巣がその部分だけ伸びる**表現です。巣の端（地面への係留）は動かず、手足が一定距離離れると千切れて元に戻ります。見た目だけの表現で移動は拘束しません（[くっついている間だけ遅くする](#くっついたときの通知local-stuck-receivers)こともできます）。

### なぜ PhysBone ではないのか

ワールド側の PhysBone はアバターのコライダーに押しのけられるだけで、足に付着・追従しません。そこで「Udon が足のボーンの位置を読み、シェーダーが頂点を動かす」方式にしています。

### しくみ

1. `SurfaceContactDeformer` は、指定したボーンが面に一定距離まで近づくと、その場所を**捕縛点**として記録し、全員に同期します（最大 16 本を全員で先着共有）。
2. 以後は全員のクライアントが毎フレーム、各スロットのボーンの現在位置（**追従先**）を読み、MaterialPropertyBlock の配列でシェーダーへ渡します。
3. シェーダーの頂点処理が、捕縛点から「引っ張り半径」以内の頂点へ「捕縛点 → 追従先」のずれを距離減衰付きで足します。面から離せば伸び、押し込めば凹み、半径の外は動きません。
4. 糸の模様は UV で決まるため、頂点が動いても糸は面に貼りついたまま伸びます。陰影も、動いた後の面の傾きから計算し直します。

### セットアップ

1. 面のメッシュを用意します。平面の巣は **Tools > SpiderShader > Generate WebPlane Mesh...** で作った WebPlane を使います（Unity 標準の Plane は分割が粗すぎます）。球や円柱でも、細かく変形させるには細分化したメッシュが必要です。
2. MeshRenderer に蜘蛛の巣・繭・蜘蛛の巣ドレープのマテリアルを入れ、「接触追従の変形 有効」を ON にします。
3. マテリアルの **Enable GPU Instancing を OFF**、GameObject の **Static（Batching Static）を OFF** にします。
4. 同じ GameObject に**トリガーコライダー**（Is Trigger ON）を付けます。範囲は面とその上の手足が入る大きさにします。
5. 同じ GameObject に `SurfaceContactDeformer` を追加し、**Target Renderer** にその Renderer、**Bones** に追従させたいボーンを設定します（同期モードは自動で Manual になります）。
6. 巣を多数置くときは、シーンに 1 つ `SurfaceContactDeformerManager` を置き、各 Deformer の **Manager** に設定します。

### シェーダー側の設定（接触追従の変形）

蜘蛛の巣・繭・蜘蛛の巣ドレープのインスペクタの「接触追従の変形（固有）」にある項目です。

| 表示名 | 内部名 | 既定値 | 説明 |
|---|---|---|---|
| 接触追従の変形 有効 | `_PullEnable` | OFF | ON で変形する（OFF なら頂点は動かない） |
| 引っ張り半径 m | `_PullRadius` | 巣 0.5 / 繭 0.3 / 蜘蛛の巣ドレープ 0.5 | 捕縛点からこの距離以内の頂点が引かれる |
| 減衰の鋭さ | `_PullFalloff` | 1.5 | 大きいほど捕縛点の近くだけが鋭く持ち上がる |
| 引っ張り強さ | `_PullStrength` | 1 | 1 で捕縛点が手足に完全に追従する |
| 千切れ開始距離 m 0で無効 | `_PullMaxStretch` | 0 | 伸びがこの距離を超えると糸が千切れて戻り始める |
| 千切れフェード幅 m | `_PullTearFade` | 0.3 | 千切れて戻り切るまでの距離の幅 |
| 有効スロット数 Udonが設定 | `_PullCount` | 0 | Udon が設定する値（手で触らない） |

Udon が MaterialPropertyBlock で渡す配列（インスペクタには出ません）:

| 名前 | 内容 |
|---|---|
| `_PullAnchors[16]` | 捕縛点（ワールド座標 xyz）。w が 1 のスロットだけ有効 |
| `_PullTargets[16]` | 追従先＝手足の今の位置（ワールド座標 xyz） |

> `_PullCount` はプリセットに保存されません。また、「千切れ開始距離＋フェード幅」と Deformer の **Auto Release Distance** をそろえると、糸が戻る見た目とスロットの解放タイミングが一致します（例: 0.7 ＋ 0.15 ＝ 0.85 m）。

### SurfaceContactDeformer の設定項目

インスペクタの見出しごとに載せています。「`Bones` と並行」と書いた配列は、`Bones` と同じ順番・同じ長さで並べます。

#### 対象

| 項目 | 既定値 | 説明 |
|---|---|---|
| Target Renderer | （自分の Renderer） | 「接触追従の変形」を ON にしたマテリアルを付けた Renderer |
| Manager | なし | `SurfaceContactDeformerManager`（多数の巣を置くときに設定） |
| Bones | 左右のすね | 追従するボーンの配列（面に触れたものから順に捕縛） |
| Bone Surfaces | なし | `Bones` と並行。ボーンごとに別の面を基準にしたいとき指定 |
| Wrap By Bone | なし | `Bones` と並行。捕縛されたボーンに追従させる GameObject |
| Wrap Scale By Bone | なし | `Bones` と並行。Wrap のスケール（0 なら変えない） |
| Decors | なし | 誰か 1 人でも捕縛中のときだけ表示する装飾 |

- **Bone Surfaces**: 1 つの Renderer に複数の面をまとめたメッシュなどで使い、空なら自分の Transform を基準にします。
- **Wrap By Bone**: [繭デカール](CocoonDecal.md)の Cube などを指定します。UdonBehaviour の無い普通の GameObject で構いません。捕縛中は対象ボーンの位置・向きへ毎フレーム追従し、解放で非表示になります。
- **Wrap Scale By Bone**: 円柱なら「直径 × 高さ × 直径」で指定します。

#### 面の形

| 項目 | 既定値 | 説明 |
|---|---|---|
| Shape | Plane | 接触判定に使う面の形（ローカル空間） |
| Capture Radius Local | 0.45 | Plane のとき、中心からこの半径（ローカル単位）内だけ捕縛 |
| Surface Radius Local | 0.5 | Sphere / Cylinder の半径 |
| Surface Half Height Local | 1 | Cylinder の半分の高さ |

- **Shape**: `Plane`（XZ 平面・上が +Y）、`Sphere`（原点中心）、`Cylinder`（Y 軸）、`TreeFan`（木の幹に張り付く扇形）から選びます。
- **Capture Radius Local**: 巣の「巣の半径」に合わせます（標準プリセットは 0.5）。

#### 木の幹に張り付く扇形（Shape = TreeFan）

幹（ローカル Y 軸）に張り付き、+Z 側の地面へ扇形に広がる曲面の形です。メッシュと同じ値にそろえます。

> 幹に沿う曲面のメッシュを作るツールは、このパッケージに含まれていません。自分で用意したメッシュの寸法に合わせて下の値を入れます（メッシュの条件は [蜘蛛の巣の「曲面の巣」](SpiderWeb.md#曲面の巣木の幹に張り付く扇形など)）。

| 項目 | 既定値 | 説明 |
|---|---|---|
| Tree Trunk Radius | 0.25 | 幹の半径＋浮き（m） |
| Tree Hub Height | 1.75 | ハブ（中心結節点）の地面からの高さ（m） |
| Tree Wrap Angle | 95 | 巣が幹を回り込む角度（片側・度） |
| Tree Reach | 1.25 | 正面で、幹の表面から外周（接地線）までの距離（m） |
| Tree Sag | 0.35 | 縦糸のたわみ（0 で直線） |
| Tree Ground | (0,0,0) | 地面の高さの近似平面 `y = X·x + Y·z + Z`（ローカル） |

#### 捕縛

| 項目 | 既定値 | 説明 |
|---|---|---|
| Contact Distance | 0.2 | 面からこの距離（m）以内に来たボーンを捕縛（面の両側とも対象） |
| Contact Distance By Bone | なし | `Bones` と並行で指定するボーンごとの接触距離 |
| Auto Release Distance | 0.8 | 手足が捕縛点からこの距離（m）以上離れたら解放（0 で無効） |
| Recapture Cooldown | 1 | 解放してから同じボーンを再捕縛しない秒数 |
| Pending Timeout | 1 | 捕縛要求を送ってから同期が届くまで再送しない秒数 |
| Require Trigger | ON | トリガーの中にいる間だけ新しく捕縛する（誤爆防止） |
| Capture Only Below Surface | OFF | Plane 専用。面を通り抜けて裏側（-Y 側）に入ってから捕縛 |
| Match Fan Shape | ON | マテリアルが扇形の巣なら、扇の範囲の外では捕縛しない |

- **Contact Distance By Bone**: 値が無いボーンや 0 以下のボーンは、共通の Contact Distance を使います。
- **Capture Only Below Surface**: 落とし穴のような巣で、面に近づいただけでは反応させないときに使います。
- **Match Fan Shape**: 1 m 四方・XZ 平面・UV 0〜1 の WebPlane 向けの設定です。

#### くっつき方

| 項目 | 既定値 | 説明 |
|---|---|---|
| Segment Contact | OFF | ON でボーンの点ではなく区間（ボーン → 子ボーン）で判定する |
| Pull Only | OFF | ON で引っ張る向きと面沿いにだけ追従し、面の奥へ凹ませない |

- **Segment Contact**: すねなら膝 → 足首の区間を 9 点で調べ、手足の表面が初めて触れた瞬間にくっついて区間上の割合も同期します。接触距離は区間の中心線から面までの距離になるため、「手足の太さ＋少しの余裕」にしてください。
- **Pull Only**: 面のほぼ上（1 cm 未満）でくっついてどちら側か決められないときは効きません。

#### くっついたときの通知（Local Stuck Receivers）

自分がこの巣にくっついた瞬間と、全部はがれた瞬間に、指定した UdonBehaviour へイベントを送ります（任意）。[vrc-restraint-scripts](https://github.com/mecaota/vrc-restraint-scripts) の `PlayerMovementLock` に送ると、**くっついている間だけ歩く・走る・横歩きの速さを落とせます**（0 で移動不可、0.5 で半分の速さ）。

`PlayerMovementLock` はオブジェクト名で役割が決まります。名前が `PlayerMovementLock` のものがまとめ役（1 ワールドに 1 つ、元の速さの保存・復元を担当）、それ以外の場所に置いたものが窓口になります。巣につなぐのは窓口側です。

| 項目 | 既定値 | 説明 |
|---|---|---|
| Local Stuck Receivers | なし | イベントを送る UdonBehaviour（`PlayerMovementLock` の窓口など） |
| Local Stuck Event | SubtractSpeed | どこか 1 か所でもくっついたときに送るイベント名 |
| Local Unstuck Event | AddSpeed | 全部はがれたときに送るイベント名 |

- `Local Unstuck Event` は、くっついている間にリスポーンしたときや、巣・Manager の GameObject が無効になったときにも送信されます。
- イベントは自分のクライアントだけで、自分がくっついた／はがれたときだけ送ります（他の人がくっついても送りません）。
- 2 つのイベントは必ず交互に送ります。千切れやリスポーン時は解放を送った時点で「はがれた」を送るため、通信の往復を待たずに速さが戻ります。
- このパッケージはイベント名で `SendCustomEvent` を呼ぶだけで、移動速度には直接触りません。そのため restraint が入っていないプロジェクトでもコンパイルできます。
- 窓口は `SetSpeed`・`AddSpeed` / `SubtractSpeed`・`ResetSpeed` で速さを変えます。巣は既定で `SubtractSpeed` と `AddSpeed` を対で送るため、何枚の巣から同じ窓口に送っても、全部はがれたときに必ず元の速さに戻ります。
  - 何枚くっついても 1/3 にしたい: 窓口の「Step Ratio」0.6667、「Min Ratio」0.3333
  - くっついた巣が増えるほど遅くしたい: 「Step Ratio」を小さくする（例: 0.3 なら 1 枚で 0.7 倍、2 枚で 0.4 倍）
  - 巣ごとに遅さを変えたい: 遅さごとに窓口を分ける
- 巣につなぐ窓口は巣専用にしてください。他のギミックから `SetSpeed` / `ResetSpeed` が届く窓口と共有すると、減らした分がリセットで消え、その後の「はがれた」で値がずれて遅くならなくなります。
- 窓口は常に有効な場所に置き、実行中に送信先やイベント名を差し替えないでください。無効の間に届いたイベントが捨てられると、「くっついた」と「はがれた」の回数がずれます。
- 元の速さの保存と復元は `PlayerMovementLock` のまとめ役が行うため、他のギミックの減速と重なっても解除順に関係なく正しく戻ります。

> 0.12.0 より前の「Slow Local When Stuck」「Stuck Speed Ratio」は、この仕組みへ移行しました。以前と同じ動き（既定の 1/3 倍率）にするには、窓口の「Min Ratio」に以前の倍率、「Step Ratio」に `1 − 以前の倍率` を入れます（1/3 なら 0.3333 と 0.6667）。

#### 粘液の糸（Thread By Slot）

くっついた場所とボーンの間に張る粘液の糸です（任意）。

| 項目 | 既定値 | 説明 |
|---|---|---|
| Thread By Slot | なし | スロットごとの LineRenderer（最大 16 本） |
| Thread Width | 0.08 | 糸の太さ（m、目の高さ 1.6 m 基準で拡縮） |
| Thread Rest Length | 0.15 | この長さ（m）までは太さそのまま（超えると細くなる） |
| Thread Min Width | 0.3 | 伸びたときの太さの下限（割合） |
| Thread Sag | 0.06 | 糸のたるみ（長さ 1 m あたりの m） |
| Thread From Deformed Web | OFF | ON で糸の始点を変形後の面にする |
| Web Max Bulge | 0 | 面が膨らむ上限（m）。0 で上限なし |
| Web Max Bulge Along Surface | ON | ON で上限を面に沿った向きにもかける |
| Thread Fade Length | 0.03 | Web Max Bulge 使用時、糸を細く保ってなじませる幅（m） |

- **Thread By Slot**: 空のときは糸を描きません。
- **Thread From Deformed Web**: `_PullEnable` の巣で凹み・伸びと糸を併用するときに ON にします。`Web Max Bulge` が 0 より大きいときは OFF でも自動で ON と同じになります。
- **Web Max Bulge**: 手足がこれより離れた分は面を引っ張らず糸が受け持ちます。Auto Release Distance より十分小さくしてください。
- **Web Max Bulge Along Surface**: OFF にすると面から離れる向き（法線方向）だけに上限をかけます（0.13.0〜0.14.0 の動作）。

##### 膨らみの上限と糸（Web Max Bulge）

巣にくっついた手足を離していくと、巣は上限の長さまで手足の方へ膨らみ、それより離れた分は粘液の糸がつなぎます。

- 上限は、くっついた所から引っ張られた長さにかかります。`Web Max Bulge Along Surface` が ON（既定）なら、面から離れる向きと面に沿った向きを合わせた長さで判定するため、木の幹の巣のように歩いて離れる向きが面に沿う巣でも糸が出ます。
- `Web Max Bulge Along Surface` が OFF のときは、法線方向の離れだけに上限がかかり、面に沿ったずれはそのまま面が追従します。
- 手足を面へ押し込む向きでは上限は効かず、面だけが凹んで糸は出ません（`pullOnly` が ON なら凹みもしません）。
- 糸は、変形した面の先が手足に届かなかった分だけ出ます。上限で止めた分のほか、引っ張りの弱い巣（`_PullStrength` < 1）、`_PullMaxStretch` で千切れて戻った巣、`_PullEnable` が OFF の巣、他の接点と平均されて届かない分も糸がつなぎます。
- 届かない長さが `Thread Fade Length` になるまでは糸を細く描き、上限前後で急に現れたり消えたりするのを防ぎます（0 で細くしない）。
- 面のほぼ上（1 cm 未満）でくっついて表裏が決められないときは、引いた向きに上限がかかります。このときは押し込んでも糸が出ることがあり、`pullOnly` も効きません。`Capture Only Below Surface` の巣は常に裏側として扱います。
- 千切れ（`Auto Release Distance`）は捕縛点から手足までの距離で決まります。まっすぐ引いたとき上限を超えてから千切れるまでの距離はおおよそ `Auto Release Distance − Web Max Bulge`（＋捕獲時の距離最大 Contact Distance）になるため、両者が近いと糸が出る前に千切れます。
- 糸を描くには `Thread By Slot` が必要です。空のときは巣が上限で止まるだけになります。

LineRenderer の設定:

- マテリアルは [蜘蛛糸](SpiderSilk.md) の粘液モードのマテリアルを使います。たるみの値はスクリプトが MaterialPropertyBlock で渡します。
- **Texture Mode は Stretch** にしてください（糸全体で `uv.x` が 0〜1 になる前提です）。Tile だと先頭 1 m にしかたるみがかかりません。
- **Use World Space は ON** にします。
- 初期状態は無効で構いません（使うときにスクリプトが有効にします）。同期済みのスロットから描くため追加の通信はありません。

#### 効果音

| 項目 | 既定値 | 説明 |
|---|---|---|
| Contact Audio | なし | 手足がくっついた瞬間に鳴らす AudioSource |
| Contact Audio Interval | 0.4 | 続けてくっついたときに鳴らす最短の間隔（秒） |

- 音は `Contact Audio` をくっついた場所へ移動して鳴らすため、周囲の人にも同じ場所から聞こえます。
- くっついたのが自分なら、音と同時に両手のコントローラーが 0.5 秒振動します（`Contact Audio` を設定したときだけ）。
- 本人は捕縛の要求がオーナーと往復するぶん少し遅れて聞こえます。途中から入室した人には、入室直後に届いた既存の捕縛音は鳴らしません。

### スクリプトから呼ぶメソッド

| メソッド | 内容 |
|---|---|
| `ClaimLocalBone(int boneIndex, Vector3 anchorLocal, float param)` | 外部スクリプトから、自分のボーンを指定位置で捕縛させる |
| `_ReleaseLocalBones()` | `ClaimLocalBone` で捕縛した自分のボーンを解放する |
| `RefreshFanShape()` | 実行中にマテリアルや扇形の形を変えた後、捕縛範囲を読み直す |

- **`ClaimLocalBone`**: 引数はボーン番号（`Bones` の順）、捕縛点（面のローカル座標）、区間上の位置（0〜1）です。自動の接触判定は通りません。
- 送信レート制限は 1 秒あたり 20 回です。何本も送るときは間隔を空けてください。
- **`_ReleaseLocalBones`**: 解放後の約 3 秒間は、遅れて届いた捕縛要求も取り除きます。

### スロットの状態を外から読む

別の UdonSharp スクリプトから、この巣の「どのスロットに、誰の、どの部位（ボーン）が付いているか」を読めます。たとえばワールド内の巣を調べて全身の繭（[まとめ繭の部位](#まとめ繭の部位を自分で渡すとき)）を組み立てる、といった用途に使えます。どのメソッドも読み取り専用で、同期や捕縛の状態は変えません。

| メソッド | 返す値 |
|---|---|
| `GetSlotCount()` | スロットの総数（`MaxSlots` = 16、空きを含む） |
| `GetOccupiedSlotMask()` | 誰かが付いているスロットのビットマスク（0 なら空き） |
| `GetOccupiedSlotCount()` | 誰かが付いているスロットの数（0〜16） |
| `GetSlotVersion()` | スロットの内容が変わるたびに増える番号 |
| `GetSlotPlayerId(int slot)` | そのスロットに付いている人の `playerId`（空き 0・範囲外 -1） |
| `GetSlotBoneIndex(int slot)` | 付いているボーンの `Bones` での番号（空き・範囲外 -1） |
| `GetSlotHumanBone(int slot)` | 付いているボーンの種類（空き・範囲外は -1） |

- `GetSlotCount()` よりも定数 `SurfaceContactDeformer.MaxSlots` を直接参照する方が軽量です。
- `GetOccupiedSlotMask()` は、スロット i に誰かが付いていれば `bit i` が 1 になります。
- `GetSlotVersion()` が前回読んだ値と同じなら、マスク・playerId・ボーンは前のままです（変わっていなくても増えることはあります）。
- `GetSlotHumanBone()` の値は `HumanBodyBones` と同じ整数のため、`(HumanBodyBones)値` でそのままキャストできます。
- GameObject が無効の巣は無効中も古いスロットが残るため、上のメソッドは「誰も付いていない」（マスク 0・playerId 0・ボーン -1）を返します。有効に戻るとオーナーが退室者の掃除をしてから本来の値を返します。初期無効の巣は、最初に有効になった時点で未処理の同期を受け取ります（音は鳴りません）。

マネージャ（`SurfaceContactDeformerManager`）にも、いま動いている巣を読むメソッドがあります。

| メソッド | 返す値 |
|---|---|
| `GetActiveCount()` | いま登録されている巣の数（誰かが付いている巣と、自分がトリガー内の巣） |
| `GetActive(int i)` | その i 番目の巣（範囲外は null） |

- `GetActive()` の並び順は登録・解除で入れ替わるため、番号を次のフレームまで持ち越さないでください。

**考え方**: 巣が 100 個以上あるワールドで、毎フレームすべての巣の 16 スロットを走査すると無駄が大きくなります。そこで次の 2 段階で絞ります。

1. 誰かが付いている巣は、同期を受け取った時点で [マネージャ](#surfacecontactdeformermanager) に登録されます。そのためシーン全体の巣を回らず、マネージャの一覧（ふだんは 0〜数個）だけを調べれば足ります。
2. 巣の側で占有スロットを 1 つのビットマスクにまとめておくため、読む側は `GetOccupiedSlotMask()` が 0 の巣を 1 回の呼び出しでスキップできます。

巣を調べる例（UdonSharp）:

```csharp
using UdonSharp;
using UnityEngine;
using VRC.SDKBase;

[UdonBehaviourSyncMode(BehaviourSyncMode.None)]
public class WebSlotScanner : UdonSharpBehaviour
{
    public SurfaceContactDeformerManager manager; // シーンの SurfaceContactDeformerManager

    void Update()
    {
        if (manager == null) { return; }
        int n = manager.GetActiveCount();
        for (int k = 0; k < n; k++)
        {
            SurfaceContactDeformer d = manager.GetActive(k);
            if (d == null) { continue; }
            int mask = d.GetOccupiedSlotMask();
            if (mask == 0) { continue; }           // 自分がトリガーに入っているだけの巣はここで終わり
            for (int s = 0; s < SurfaceContactDeformer.MaxSlots; s++)
            {
                if ((mask & (1 << s)) == 0) { continue; }
                int playerId = d.GetSlotPlayerId(s);
                int bone = d.GetSlotHumanBone(s);
                if (playerId <= 0 || bone < 0) { continue; }
                VRCPlayerApi p = VRCPlayerApi.GetPlayerById(playerId);
                if (!Utilities.IsValid(p)) { continue; } // 退室した直後
                HumanBodyBones part = (HumanBodyBones)bone;
                // ここで「p の part に糸が付いている」を記録する
            }
        }
    }
}
```

- 同期済みのスロットのため、各クライアントで読むだけで同じ結果になります。自分が触れた直後はオーナーとの通信往復ぶんだけ反映が遅れます。
- 退室した人のスロットはオーナーが掃除するまで少しの間残ることがあるため、`VRCPlayerApi.GetPlayerById` の結果を `Utilities.IsValid` で確認してください。
- `GetOccupiedSlotCount()` は実行中に `Bones` を短くした場合など `GetSlotHumanBone` が -1 のスロットも数えます。正確な部位数が要るときは上の例のように 1 つずつ確認してください。
- 毎フレーム再構築するのが重いときは、巣ごとに `GetSlotVersion()` を記憶して変わった巣だけ読み直します。
- マネージャを置かない構成では、調べる巣の配列を自分で持って回します（GameObject が無効の巣は飛ばしてください）。

### 推奨設定の例（地面・木などに固定した巣）

作者のワールドで固定設置の巣にそろえて使っている設定です。投げ網など飛んでくる網には当てはまりません。

| 項目 | 値 |
|---|---|
| Bones | `LeftLowerLeg`, `RightLowerLeg`, `LeftUpperLeg`, `RightUpperLeg`, `LeftLowerArm`, `RightLowerArm`, `LeftUpperArm`, `RightUpperArm`, `Hips`, `Neck` |
| Contact Distance By Bone | `0.09, 0.09, 0.12, 0.12, 0.07, 0.07, 0.08, 0.08, 0.15, 0.08` |
| Segment Contact / Pull Only | ON / ON |
| Local Stuck Receivers | Step Ratio `0.6667`・Min Ratio `0.3333` の `PlayerMovementLock` 窓口 |
| Capture Only Below Surface | OFF（初めて触れたときにくっつく） |

- `Bones` の 10 本は、すね・もも・前腕・上腕・腰・首の順に並べています。
- `Contact Distance By Bone` の単位は m（区間の中心線からの距離）で、目安はすね `0.09`・もも `0.12`・前腕 `0.07`・上腕 `0.08`・腰 `0.15`・首 `0.08` です。
- `Local Stuck Receivers` の `PlayerMovementLock`（restraint）の設定は、何枚くっついても速さを 1/3 に抑える例です。

### SurfaceContactDeformerManager

多数の巣を置くとき、各 Deformer が毎フレーム処理を回すと重くなります。シーンに 1 つ Manager を置き、各 Deformer の **Manager** に設定すると、誰かが捕縛中か自分がトリガーの中にいる巣だけが登録されて処理されます。何も起きていない間の負荷は Manager 1 つ分に収まります。

- 設定項目はありません。登録できる Deformer は最大 256 個です。
- Manager を使う場合、Deformer はトリガー進入時に登録されるため、**Require Trigger を OFF にしてもトリガーコライダーは必要**です。
- 少数の巣であれば、Manager を設定せずに各 Deformer を単独で動かしても問題ありません。

### TrackBone（ボーンの指定）

`Bones` で選ぶボーンの種類です。Unity の `HumanBodyBones` と同じ整数値で、`Hips`〜`RightToes` と `UpperChest` を選べます。「Segment Contact」が ON のとき、次のボーンは子ボーンまでの区間で判定し、それ以外は点で判定します。

- `UpperLeg` → `LowerLeg` → `Foot`
- `Shoulder` → `UpperArm` → `LowerArm` → `Hand`
- `Hips` → `Spine` → `Chest` → `Neck` → `Head`

### 同期のしくみ

- 同期は「オーナーがまとめて書く」方式です。各クライアントは自分のボーンだけ判定し、捕縛・解放の要求（`[NetworkCallable]` の `ClaimSlot` / `ReleaseSlot`）をオーナーへ送ります。オーナーだけが同期配列を書くため、更新の取りこぼしが起きません。
- 同期するのは「どのスロットに誰のどのボーンが、どこで捕まったか」だけです。追従先は各クライアントが自分で読むため、通信は増えません。
- 途中から入室した人にも、捕縛の状態が復元されます。

### 注意・制約

- **Batching Static は OFF** にしてください。頂点を動かしても Renderer のバウンズは広がらないため、WebPlane はあらかじめバウンズを広げて保存しています。静的バッチングで結合されるとこのバウンズが失われ、足を上げた部分が画面の端で消えます。
- **GPU Instancing は OFF** にしてください。捕縛点は MaterialPropertyBlock で Renderer ごとに渡します。
- 足を 2 m 以上持ち上げる場合や引っ張り半径を大きくする場合は、WebPlane の生成ツールで `Bounds Up` / `Bounds Lateral` を上げて作り直してください。
- 糸の太さは UV 基準のため、引き伸ばした方向に太く見えます。
- 指定したボーンを持たないアバターでは、そのボーンは捕縛されません。
- 1 枚の面で同時に捕縛できるのは最大 16 か所です（その場にいる全員で先着順に分け合います）。上限を変えるには、シェーダーとスクリプトの両方を直す必要があります（[開発者向けノート](../CONTRIBUTING.md#変更するときの約束)）。
- 面を隠すときは GameObject の `SetActive(false)` ではなく `Renderer.enabled` を使ってください。非アクティブな UdonBehaviour ではイベントが動きません。
- ClientSim ではボーンの情報とネットワークイベントの一部が再現されないため、足の持ち上げや複数人の同時捕縛は実機（Build & Test）で確認してください。

### 確認チェックリスト

1. 巣に踏み込む・手をつくとその場所が捕縛され、上げると追従して伸び、押し込むと凹むこと。一定距離離れると千切れて戻ること。
2. 複数人が同時に触れても、それぞれの手足に追従すること。
3. 実機 2 台で、片方が足を上げるともう片方の画面でも同じ場所が持ち上がること。途中入室者にも復元され、ミラーの中でも変形して見えること。
4. 巣の端の外からカメラを向けても、持ち上げた部分が画面の端で消えないこと。

> Udon を使わずに見た目だけ確かめたいときは、Editor スクリプトから `MaterialPropertyBlock.SetVectorArray` で `_PullAnchors` の 0 番に `(x, y, z, 1)`、`_PullTargets` の 0 番に `(x, y + 0.4, z, 0)` を入れます（どちらも 16 要素の配列で渡します）。同じブロックで `_PullCount` を 1 にして Renderer に `SetPropertyBlock` すると、巣が円錐状に持ち上がります。

---

## 繭のまとめ描き（CocoonGroupLinker）

両手首を合わせた・手を胸に当てた・両足をそろえた、などのときに、くっついた[繭デカール](CocoonDecal.md)を「同じ糸でまとめて巻かれた」1 つの繭として描きます。見た目だけの処理で、同期はしません。

### しくみ

- シェーダーは自分の箱のことしか知らないため、近くの繭との関係は Udon（`CocoonGroupLinker`）が調べて MaterialPropertyBlock で各繭に伝えます。
- 円筒は体より太めのため、半径に `Link Radius Scale`（既定 0.5）を掛けた値を「巻かれた手足の太さ」とみなします。その表面どうしが `Link Distance`（既定 0.02 m）以内の繭を 1 グループにまとめます。
- グループの中で一番大きい繭を**代表**にし、一度まとまった後は離れるまで同じ代表を保ちます。代表が仲間全員の円筒範囲を共通の向きの帯で巻き、代表以外は描かないため、継ぎ目や二重描きが出ません。
- 巻く軸は「大きい繭ほど強く引き寄せる」重み付きの位置に置き、部位ごとの軸にも沿わせます。
- 繭マテリアルの「まとめ描きの膨らみ」が 0 より大きいと、仲間から計算した厚い 1 つの繭（まとめ繭）として描き、近い部位の間も外皮でつなぎます（[設定](CocoonDecal.md#繭まとめ描きのボリューム固有)）。

### セットアップ

1. 空の GameObject に `CocoonGroupLinker` を追加します。**1 人に 1 つ**置きます（理由は[注意](#まとめ描きの注意)）。
2. **Decals** に、まとめたい体に張り付く繭の Renderer を並べます。
   - 対象にできるのは `mecaota/CocoonDecal` の繭だけです（他シェーダーは自動で除外されます）。
   - 繭のメッシュは Unity 標準の Cube（1 辺 1 の箱）にします。
   - 全身を包む繭は一番大きくて代表になってしまうため入れません。
3. ボーンに追従させるなら、その追従スクリプトを **Followers** に**同じ並び**で設定します。同じプレイヤーの装着中の繭だけをまとめるためです（空なら表示中の繭すべてが対象です）。
   - 追従スクリプトは UdonSharpBehaviour で、`int` 型の変数 `targetPlayerId` を持ち、未装着時は負の値にしている必要があります。
   - `targetPlayerId` が負、または変数が無い追従スクリプトの繭はまとめません。
4. Inspector に警告が出たら、指示に従って直します。

Decals と Followers は、Inspector の「子から集める」ボタンでまとめて登録できます。「集める元」に繭の親の GameObject を入れてボタンを押すと、子にある `mecaota/CocoonDecal` とその追従スクリプトが同じ順に入ります（Ctrl+Z 対応）。

### 設定項目

| 項目 | 既定値 | 説明 |
|---|---|---|
| Decals | なし | まとめる候補の体に張り付く繭の Renderer |
| Followers | なし | `Decals` と同じ並びの追従スクリプト |
| Link Distance | 0.02 | 巻かれた手足の表面どうしがこの距離（m）以内ならまとめる |
| Unlink Hysteresis | 0.015 | まとまった後、この距離（m）だけ余分に離れてから分ける |
| Link Radius Scale | 0.5 | 円筒の半径のうち「巻かれた手足の太さ」とみなす割合（1 で円筒そのまま） |
| Wrap Margin | 0.02 | 代表の描画範囲（箱）を仲間の円筒より大きめに取る余白（m） |
| Reference Radius | 0 | 基準にするアバターの円筒の半径（m）。0 で無効 |
| Scan Interval | 1 | 新しく表示された繭を拾うために全繭を調べ直す間隔（秒） |

- **Unlink Hysteresis**: 境目でまとまったり離れたりを繰り返すちらつきを防ぎます。
- **Reference Radius**: 0 より大きいと、`Link Distance`・`Unlink Hysteresis`・`Wrap Margin` を「円筒の半径 ÷ この値」の倍率でアバターの大きさに合わせて伸縮します。
- **Scan Interval**: 全繭の再スキャン以外のフレームは表示中の繭だけを測り直すため、表示中の繭が少なければ登録数が多くても軽く動きます。

### まとめ描きの注意

- linker は 1 人に 1 つ置きます。表示中の繭どうしを総当たりで調べるため、処理量は数の 2 乗で増えます。大勢の繭を 1 つの linker に入れないでください。
- 新しく表示された繭は、最大 `Scan Interval` 秒だけ単独で描かれてからまとまります。すぐまとめたいときは、表示後に `_Rescan` を SendCustomEvent で呼びます。
- 実行順は `DefaultExecutionOrder(100)` で、通常の追従スクリプトより後に動きます。追従スクリプトの実行順を 100 以上にすると、まとめ描きが 1 フレーム遅れる場合があります（100 ちょうどでは順序が不定になります）。
- まとまっている間、代表の繭は全員を包む箱でレイマーチを 2 回（深度と色）行います。作者の環境（エディター）では 5 部位で 2〜4 ms 増えました。
- `Reference Radius` で伸縮するのは `Link Distance`・`Unlink Hysteresis`・`Wrap Margin` だけです。マテリアルの「まとめ描きの膨らみ」はメートルのまま伸縮しません。
- Followers を空にすると、くっついた別のプレイヤーの繭どうしもまとまることがあります。
- まとめ描き中は代表のマテリアルの設定で全員を巻きます。
- 1 グループは最大 16 個です。超えた分は別のグループになります。
- 代表の描画範囲（バウンズ）を広げ、解除時に元に戻します。
- 円筒の半径・高さ・膨らみ・糸の厚みは各繭の共有マテリアルから読むため、MaterialPropertyBlock で上書きしても反映されません。
- 繭の位置をボーンからずらしたいとき（太ももの繭を途中へずらすなど）は、追従スクリプト側でずらしてください。

### まとめ繭の部位を自分で渡すとき

全身を 1 つのまとめ繭で包むなど、`CocoonGroupLinker` を使わずに部位を自分で決めるときは、代表にする繭の Renderer に次の値を MaterialPropertyBlock で渡します（駆動スクリプトは同梱していません）。どの部位に巣が付いているかは、SurfaceContactDeformer の [スロットの状態を外から読む](#スロットの状態を外から読む) メソッドで調べられます。

| 名前 | 内容 |
|---|---|
| `_GroupRole` | 1＝代表（まとめて描く）、0＝単独、-1＝代表に任せて描かない |
| `_GroupCylA` | xyz＝巻き模様の軸が通る点、w＝全体を包む半径（m） |
| `_GroupWrapOrigin` | xyz＝巻き模様の高さを測る原点、w＝1 で有効（0 なら `_GroupCylA` の点） |
| `_GroupBoxHalf` | 代表の箱を広げた半サイズ（オブジェクト空間、全部位を包む大きさ） |
| `_GroupMemA[16]` | 部位ごとの円筒。xyz＝中心（ワールド）、w＝半径（m） |
| `_GroupMemB[16]` | 部位ごとの軸。xyz＝軸の向き × 半分の高さ、w＝端の丸め |
| `_GroupMemCount` / `_GroupLeadIndex` | 有効な部位の数（最大 16）／代表の部位の番号 |
| `_GroupBridgePairs[16]` | 繭同士の接続部位を作る部位の組（x・y＝番号、z＝距離倍率、w＝絞り） |
| `_GroupBridgeCount` | 有効な組の数（0 なら代表から各部位へ放射状に接続部位を作る） |

- `_GroupMemB[16]` の w は 0 で平らな端、1 でカプセルになります。
- `_GroupBridgePairs[16]` の z・w は 0 で既定値・絞りなしになり、名前の `Bridge` は互換のためそのままにしています。
- 代表の描画範囲（Renderer の `localBounds`）も部位全体を包む大きさに広げてください。値の作り方は `CocoonGroupLinker.cs` の `WriteBundle` が参考になります。

---

## 体に覆いかぶさる変形（Drape）

投げつけた網が、当たった人の体の形に沿ってかぶさる表現です。[蜘蛛の巣](SpiderWeb.md)・[蜘蛛の巣ドレープ](SpiderWebDrape.md)・[糸の網](SpiderSilkNet.md)が対応しています。

体の形（ボーンから作ったカプセル）と網の位置・向きを、Udon が MaterialPropertyBlock で毎フレーム渡します。パッケージには汎用の駆動スクリプト [SpiderWebDrapeDriver](#駆動スクリプトspiderwebdrapedriver) が入っており、値が渡されない間は変形しません。作者のワールドでは飛行・着弾同期も含めた独自の `CaptureNetDrape` で駆動しています（[開発者向けノート](../CONTRIBUTING.md#作者のワールドwebbedworldでの使用例と経緯)）。

### しくみ

- 網の頂点位置は **UV だけ**から決まり、Transform は描画範囲を決めるだけです。そのため WebPlane のような 1 枚の平面メッシュ専用です。
- 体はボーンから作ったカプセル（最大 20 本）で近似します。
- **横から投げた網**: 飛んできた方向に垂直な円盤とみなし、各頂点から光線を飛ばして体に当たった所へ頂点を置きます。輪郭からはみ出した部分は背中側へ回り込み、余りは重力で垂れ、床より下には行きません。
- **巻きつき**（「体に巻きつく最大の周回数」が 0 より大きいとき）: 網が体の周りを螺旋状に巻きます。
- **姿勢追従**（スクリプトで有効時）: かぶさった後に体が動いても、網が体に沿って動きます。
- **上から降る網**（スクリプトで有効時）: 頭の上から網をかぶせ、縦のひだを作り、床では外へ広げます。
- 法線（面の向き）は、隣の点を同じ計算に通した差分から求め直します。
- 接触追従の変形と両方 ON のときは、この変形が優先されます。

### シェーダー側の設定（体に覆いかぶさる変形）

| 表示名 | 内部名 | 既定値 | 説明 |
|---|---|---|---|
| 体に覆いかぶさる変形 有効 | `_DrapeEnable` | OFF | ON で変形する（スクリプトが値を渡している間だけ） |
| 体からの浮き m | `_DrapeGap` | 0.025 | 体の表面から浮かせる距離 |
| 部位間のなじみ幅 m | `_DrapeSmooth` | 0.06 | 腕と胴など、部位のつなぎ目をなめらかにする幅 |
| 背中側へ巻き込む量 | `_DrapeWrap` | 1 | 輪郭からはみ出した部分を背中側へ回り込ませる量 |
| 同じ高さの部位に巻きつく強さ | `_DrapeCling` | 3 | 同じ高さにある部位を優先して巻きつく強さ |
| 巻き込んだ余りの伸び | `_DrapeTail` | 0.3 | 回り込んだ余りが伸びる量 |
| 余りの重力たるみ | `_DrapeSag` | 0.2 | 余りが重力で垂れる量 |
| 体に巻きつく最大の周回数 0で従来 | `_DrapeTurns` | 0 | 0 より大きいと螺旋状に巻きつく（最大 3 周） |
| 1周ごとの重なりの厚み m | `_DrapeLayer` | 0.012 | 巻きつくとき、1 周ごとに重なる厚み |
| 巻ききれない余りのふくらみ m/m | `_DrapeBunch` | 0.03 | 巻ききれない余りのふくらみ |
| 伸びすぎた所を薄くする倍率 | `_DrapeStretchFade` | 3 | 大きく引き伸ばされた所を透明にする（巻きつき時だけ） |
| 姿勢追従: 部位の境目のなじみ幅 m | `_DrapeFollowBlend` | 0.05 | 姿勢追従で、部位の境目をなじませる幅 |
| 姿勢追従: 体へのめり込みを押し戻す | `_DrapeFollowPush` | 1 | 体にめり込んだ所を外へ押し戻す強さ |
| 姿勢追従: 体から離れた余りを重力で垂らす | `_DrapeFollowHang` | 1 | 体から離れた余りを重力で垂らす強さ |
| 姿勢追従: 重力で垂れきる体からの距離 m | `_DrapeFollowHangDist` | 0.25 | この距離まで離れると完全に垂れる |
| 有効カプセル数 Udonが設定 | `_DrapeCount` | 0 | スクリプトが設定する値（手で触らない） |

### 駆動スクリプト（SpiderWebDrapeDriver）

`Runtime/WebDrape/SpiderWebDrapeDriver.cs`。網を 1 枚、指定したプレイヤーにかぶせ、毎フレーム体に合わせて値を渡します。網の飛行や当たり判定・同期は含まないため、呼び出し側のギミックで当たり判定と同期を行い、全クライアントでメソッドを呼んでください。

**しくみ**: 頭・首・胸・背骨・骨盤・両腕（上腕・前腕・手）・両脚（腿・すね・足）の 17 本のカプセルを、骨の位置と目の高さから作ります（太さは目の高さに対する割合です）。姿勢追従が ON なら、かぶせた瞬間のカプセルを基準として残し、骨ごとの剛体変換を毎フレーム渡して、アバターのスキニングと同様に網を体へ追従させます。

**セットアップ**:

1. 網の GameObject を作り、MeshFilter に WebPlane（**Tools > SpiderShader > Generate WebPlane Mesh...** で生成）、MeshRenderer に蜘蛛の巣か蜘蛛の巣ドレープのマテリアルを入れます。マテリアルの「体に覆いかぶさる変形 有効」を ON にします（蜘蛛の巣ならプリセット「覆いかぶさる捕獲網」）。
2. 同じ GameObject（または別の GameObject）に `SpiderWebDrapeDriver` を付け、Target Renderer に作成した MeshRenderer を入れます。
3. 網の GameObject の Static はすべて OFF、マテリアルの GPU Instancing も OFF にします。
4. 別の UdonSharp スクリプトから `DrapeThrown` か `DrapeFromAbove` を呼びます。単体テストでは、ボタンなどから `SendCustomEvent("DrapeLocalPlayerFromFront")` で自分にかぶせられます。
   - 持ち主にかぶせておくだけなら、メソッドを呼ぶ代わりに **Drape Owner On Enable** を ON にします（PlayerObject 内に置く網など）。

| 設定項目 | 既定値 | 説明 |
|---|---|---|
| Target Renderer | （同じ GameObject の Renderer） | 網の Renderer |
| Move Renderer To Body | ON | 網の Transform を毎フレーム腰の位置へ動かす |
| Hide When Released | ON | かぶせていない間は Renderer を非表示にする |
| Drape Owner On Enable | OFF | ON で有効化時に持ち主へ上から降る網をかぶせる |
| Capsules Only | OFF | ON で体のカプセルと `_DrapeCenter` だけを渡す（自作シェーダー向け） |
| Net Radius | 1 | 網の半径 m（WebPlane の中心から辺まで） |
| Cover Time | 0.35 | 平らな網が体に沿うまでの秒数 |
| Sag Wobble | 1 | たるみの揺れの倍率 |
| Body Radius Scale | 1 | 体のカプセルの太さの倍率（めり込むときは上げる） |
| Follow Pose | ON | 横から投げた網の姿勢追従（OFF で毎フレームかぶせ直す） |
| Anchor Distance | 0 | 体からこの距離 m より離れた所を固定（姿勢追従時のみ） |
| Fall Height / Fall Time | 1.2 / 0.5 | 上から降る網が落ち始める高さ m と、落ちきるまでの秒数 |
| Fall Hang | 0.6 | 上から降る網の垂れ下がり（0 で貼りつき、1 で真下へ） |
| Fall Edge Lift | 0.15 | 落下中にふちが持ち上がる高さ m |
| Floor Layers | Nothing（＝Default と Environment） | 床として Raycast するレイヤー |
| Floor Probe | 3 | 腰から下へ床を探す距離 m（未検出時は床なし） |

- **Move Renderer To Body**: 網の形は Transform と無関係に決まりますが、画面内判定（バウンズ）を体に付いてこさせるために動かします。
- **Drape Owner On Enable**: GameObject が無効になると外します。持ち主（`Networking.GetOwner`）のアバター読み込み・変更時や、持ち主交代時にも自動でかぶせ直します。
- **Capsules Only**: ON のときは網の向き・床 Raycast・骨の回転取得・Transform 移動を行いません。同梱のシェーダーでは OFF のまま使います。
- **Net Radius**: 1 m 四方の WebPlane をそのまま使うなら `0.5`、2 倍に広げて使うなら `1` にします。
- **Follow Pose**: OFF にすると毎フレーム今の姿勢へ投影し直すため、体を動かすと網が滑ります。

| メソッド | 内容 |
|---|---|
| `DrapeThrown(int playerId, Vector3 direction)` | 横から投げた網をかぶせる（direction は投げた人 → 対象の向き） |
| `DrapeFromAbove(int playerId)` | 頭の上から降ってくる網をかぶせる |
| `SetAnchorDistance(float m)` | 壁などに貼り付いた網にする（0 で解除） |
| `SetPlane(Vector3 point, Vector3 normal)` | 床の代わりにこの平面の手前に余りを寝かせる |
| `ClearPlane()` | 平面をやめて床に戻す |
| `Release()` | 網を外す |
| `GetDrapedPlayerId()` | 今かぶせている人の `playerId`（いなければ 0） |
| `DrapeLocalPlayerFromFront()` / `DrapeLocalPlayerFromAbove()` | 引数なしで自分にかぶせる（`SendCustomEvent` 用） |

- **SetPlane**: `normal` は網がある側を向き、長さ 0 なら解除されます（`Release()` でも解除）。上から降る網では上向きの平面（`normal.y > 0.5`）だけを使い、壁のような平面を渡している間は Raycast で探した床を使います。
- かぶせた人が退室すると自動で外れます。
- このスクリプト自体は同期しません。全員に同じ網を見せたいときは、捕獲判定などの同期スクリプトから全員のクライアントで同じメソッドを呼びます。たとえば `SendCustomNetworkEvent` で対象を伝え、各クライアントが `DrapeThrown` を呼びます。
- 網 1 枚につき 1 つ付けます。同じ網を 2 人に同時にはかぶせられません。
- `Drape Owner On Enable` の持ち主は、このスクリプトを付けた GameObject の持ち主です。PlayerObject 内ではその複製の持ち主、シーン直置きではマスターになります。持ち主が替わったとき、GameObject が有効なら前の持ち主から外して新しい持ち主にかぶせ直し、`SetPlane` の平面は解除されます。

### スクリプトが渡す値（駆動スクリプトを自作する人向け）

変形は `_DrapeEnable` が ON、`_DrapeCount` が 1 以上、`_DrapeCenter.w`（網の半径）が 0 より大きいときだけ動きます。`Capsules Only` が ON のときは `_DrapeCenter` / `_DrapeCapA` / `_DrapeCapB` / `_DrapeCount` だけを渡します。

| 名前 | 内容 |
|---|---|
| `_DrapeCenter` | xyz＝網の中心（ワールド）、w＝網の半径（m） |
| `_DrapeDir` | xyz＝網が飛んできた方向、w＝かぶさり具合（0〜1） |
| `_DrapeUp` | xyz＝上方向の基準、w＝たるみの揺れの倍率 |
| `_DrapeFloor` | xyz＝床の法線、w＝床までの距離（法線が 0 なら床なし） |
| `_DrapeCapA[20]` / `_DrapeCapB[20]` | 体のカプセルの両端（ワールド）。`_DrapeCapA` の w＝カプセルの半径 |
| `_DrapeCount` | 有効なカプセルの数 |
| `_DrapeFollow` | 1 で姿勢追従 |
| `_DrapeCurA[20]` / `_DrapeCurB[20]` | 姿勢追従: 今のカプセルの両端 |
| `_DrapeSkinX[20]` / `_DrapeSkinY[20]` / `_DrapeSkinZ[20]` | 姿勢追従: かぶさった時の姿勢 → 今の姿勢への変換行列（3×4 の各行） |
| `_DrapeFall` | x＝1 で上から降る網、y＝垂れ具合（0〜1）、z＝ふちの持ち上がり（m）、w＝落下の高さ（m） |
| `_DrapeAnchor` | 壁などに貼り付いた網（x＝体から固定までの距離 m、0 で全体が体に追従） |

実装は `Runtime/CGINC/SpiderWeb_Drape.cginc` です。

### Drape の注意

- **Batching Static と GPU Instancing は OFF** にしてください（接触追従の変形と同じ理由）。
- 頂点ごとに最大 20 本のカプセルとの計算を行うため、網の頂点数が多いと重くなります。軽くしたいときは、WebPlane の生成画面（**Tools > SpiderShader > Generate WebPlane Mesh...**）で Segments を下げたメッシュを作って使います（既定 64 で 65×65 頂点、32 で 33×33 頂点）。
- 蜘蛛の巣の標準プリセット「覆いかぶさる捕獲網」は、巻きつき・姿勢追従の値を含まないため今の値が残ります。

---

## 体に沿う繭・束ね巻き（CocoonBodyWrap）

`Runtime/CocoonBodyWrap/SpiderCocoonBodyWrapDriver.cs` と `Runtime/CocoonBodyWrap/SpiderCocoonBoneBundleDriver.cs` は、`mecaota/CocoonBodyWrap` をプレイヤーのボーン座標で駆動する UdonSharp スクリプトです（見た目のみで移動拘束は行いません）。

- **`SpiderCocoonBodyWrapDriver`**: 17 か所のボーン位置と `_WrapHeight`・`_Hem`・`_WindProgress` を `MaterialPropertyBlock` で毎フレーム渡し、体表に沿う全身の繭（Body Wrap / Body Wrap Far）を描きます。`Wrap Owner On Enable` でコードなしでも使え、別スクリプトから `SetTarget` / `ApplyPose` / `ClearTarget` でも制御できます。
- **`SpiderCocoonBoneBundleDriver`**: 2〜4 本のボーン区間（既定は両前腕〜両手）を 1 つの筒にまとめて巻く Bone Bundle モードを駆動します。`Bind Owner On Enable` または `SetBundle` / `ClearBundle` で使います。

設定項目・公開メソッド・渡す uniform の一覧・セットアップ手順は [体に沿う繭（CocoonBodyWrap）](CocoonBodyWrap.md) を参照してください。
