// =============================================================================
// CocoonProjector.shader — 繭プロジェクター用マスクシェーダー (VRChat / Unity 6000.0 / Built-in RP)
//
//  用途: 色を描かず（ColorMask 0）、対象アバター画素へ受け手ステンシル（既定 32）を設定。
//  判定と膨張: 既定の _OwnerMode = 1 のみ頂点で所有者原点（_OwnerRoot/_OwnerHips/_OwnerPt0..5）を絞り込み（0 は絞り込みなし）、
//              いずれのモードでも法線を視線側へ _Inflate 膨張するため輪郭の外までマスクが広がり得る。
//              フラグメントでは _CameraDepthTexture で手前の遮蔽物を除外（_OccluderCut）。
//  パス構成（Queue: Transparent-100 = 2900, DisableBatching: True）:
//    Pass 0 RECEIVERMASK : ステンシル書込のみ（デバッグ時のみ緑描画）
//  セットアップ要点:
//    - Orthographic Projector（Ignore Layers = Player/PlayerLocal/MirrorReflection 以外、Layer = Default）
//    - Projector ごとに専用マテリアルを用意し、Udon で _OwnerRoot/_OwnerHips/_OwnerPt0..5 を毎フレーム更新
//    - 繭デカール側は _GlueStencilRef = 32 / _GlueStencilReadMask = 240 に設定
//  前提: PC 専用（深度テクスチャ必須、SPS-I 片目未描画の Unity 制約あり）。IgnoreProjector=True 部位は非対象。
// =============================================================================
Shader "mecaota/CocoonProjector"
{
    Properties
    {
        // ※ ShaderLab の属性引数は ASCII のみ（日本語を書くとパースエラー）。
        [Header(Receiver Stencil)]
        // デカールの Glue Stencil Ref と同じ値にする（既定 32。64 = 糸の芯、128 = ジャックは使えない）
        [IntRange] _StencilReceiverBit ("受け手ビット 繭デカールの Glue Stencil Ref と同じ (Receiver Bit)", Range(0, 255)) = 32
        // デカールの糸の厚み（_GlueThickness）と同じ値にする
        _Inflate ("輪郭の外への膨張 m 繭デカールの糸の厚みと同じ (Inflate)", Range(0, 0.2)) = 0.06

        [Header(Occluder Cut)]
        // 体の面より手前にある物（腰に置いた手など）には印を立てない。深度テクスチャを読む（繭デカールと同じ）
        [ToggleUI] _OccluderCut ("手前の物で切る (Occluder Cut)", Float) = 1
        // 見えている面が体の面よりこの距離以上手前なら「手前の物」とみなす。手の厚み（2〜3 cm）より小さくする
        _OccluderTolerance ("手前とみなす距離 m (Occluder Tolerance)", Range(0, 0.05)) = 0.01

        [Header(Owner)]
        [Enum(Everyone In Frustum,0,Owner Only,1)] _OwnerMode ("対象 0=視錐台の全員 1=所有者のみ (Owner Mode)", Float) = 1
        _OwnerRoot ("所有者のルート xyz=位置 w=許容半径 m (Owner Root)", Vector) = (0, -9999, 0, 0)
        _OwnerHips ("所有者の腰 xyz=位置 w=許容半径 m (Owner Hips)", Vector) = (0, -9999, 0, 0)

        [Header(Owner Points)]
        // 所有者の頭・胸・左手・右手・左足・右足。装着物の原点がここに近ければ所有者扱い（w <= 0 で無効）
        _OwnerPt0 ("所有者の頭 xyz=位置 w=許容半径 m (Owner Point 0)", Vector) = (0, -9999, 0, 0)
        _OwnerPt1 ("所有者の胸 xyz=位置 w=許容半径 m (Owner Point 1)", Vector) = (0, -9999, 0, 0)
        _OwnerPt2 ("所有者の左手 xyz=位置 w=許容半径 m (Owner Point 2)", Vector) = (0, -9999, 0, 0)
        _OwnerPt3 ("所有者の右手 xyz=位置 w=許容半径 m (Owner Point 3)", Vector) = (0, -9999, 0, 0)
        _OwnerPt4 ("所有者の左足 xyz=位置 w=許容半径 m (Owner Point 4)", Vector) = (0, -9999, 0, 0)
        _OwnerPt5 ("所有者の右足 xyz=位置 w=許容半径 m (Owner Point 5)", Vector) = (0, -9999, 0, 0)

        [Header(Clip And Debug)]
        // 所有者モードでは体を丸ごと塗る（指先が切れない）ので既定 OFF。全員モードで範囲を絞るときだけ ON
        [ToggleUI] _FrustumClip ("視錐台の外を切る (Frustum Clip)", Float) = 0
        // ColorMask の値。0 = 色を書かない（本番）、15 = 緑で塗って確認（デバッグ）
        [Enum(Off,0,On,15)] _DebugView ("デバッグ表示 緑で塗る (Debug View)", Float) = 0
    }

    SubShader
    {
        // Queue 2900: アバターの不透明(2000)/カットアウト(2450)/lilToon 半透明(2460) の後、
        // 蜘蛛糸の芯(2990)・繭デカール(3000) の前。
        // DisableBatching: 動的バッチで unity_ObjectToWorld が単位行列になると原点判定が壊れる。
        Tags { "Queue" = "Transparent-100" "RenderType" = "Transparent" "IgnoreProjector" = "True" "DisableBatching" = "True" }

        Pass
        {
            Name "RECEIVERMASK"
            ColorMask [_DebugView]     // 既定 0 = 色を書かない。デバッグ時 15 = RGBA
            ZWrite    Off
            ZTest     LEqual           // 受け手の実深度と比較。手前の柱・壁・他人には負ける
            Cull      Off              // 両面ポリゴン（髪カード・スカートの裏）も対象
            Offset    -1, -1           // _Inflate = 0 でも同一面の Z ファイトで落ちない（ブロブシャドウの定石）
            Blend     SrcAlpha OneMinusSrcAlpha   // デバッグ表示用（ColorMask 0 では無関係）
            Stencil
            {
                Ref       [_StencilReceiverBit]
                WriteMask [_StencilReceiverBit]  // このビットだけ触る（64 / 128 は壊さない）
                ReadMask  0
                Comp      Always
                Pass      Replace
                ZFail     Keep                   // 深度テストに負けた画素には立てない
            }

            CGPROGRAM
            #pragma vertex   vert
            #pragma fragment frag
            #pragma target   3.5           // 深度テクスチャを VR のシングルパスインスタンシング（テクスチャ配列）でも読むため
            #pragma multi_compile_instancing
            #include "UnityCG.cginc"

            // 手前の物で切る判定に使う深度テクスチャ（繭デカールと同じもの）
            UNITY_DECLARE_SCREENSPACE_TEXTURE(_CameraDepthTexture);

            // Projector コンポーネントが受け手ごとに供給する行列（受け手のオブジェクト空間から）。
            //   unity_Projector     : 頂点 → Projector の 0..1 座標（xy/w）
            //   unity_ProjectorClip : 頂点 → Projector の near..far（x/w = 0..1）
            float4x4 unity_Projector;
            float4x4 unity_ProjectorClip;

            float  _Inflate;
            float  _OccluderCut;
            float  _OccluderTolerance;
            float  _OwnerMode;
            float  _FrustumClip;
            float4 _OwnerRoot;
            float4 _OwnerHips;
            float4 _OwnerPt0, _OwnerPt1, _OwnerPt2, _OwnerPt3, _OwnerPt4, _OwnerPt5;

            // 原点が点 pt（xyz = 位置、w = 半径）の半径内か。w <= 0 の点は無効（distance >= 0 なので常に false）
            bool SCPM_Near(float3 origin, float4 pt)
            {
                return distance(origin, pt.xyz) < pt.w;
            }

            // 画面 UV（片目ローカル 0..1）から深度テクスチャの読み先へ。Single-Pass(double-wide) では横長テクスチャの片目側へ、
            // それ以外では恒等変換（CocoonDecal の SC_DEPTH_UV と同じ）
            #define SCPM_DEPTH_UV(uv) UnityStereoTransformScreenSpaceTex(uv)

            // 生の深度から視線方向の深さ m を戻す。ミラーカメラの斜めの近クリップ面（oblique 投影）でも正しい
            // （CocoonDecal の SC_EyeDepthOblique と同じ。通常の透視投影でも同じ値になる）
            float SCPM_EyeDepthOblique(float2 uv, float rawDepth)
            {
                float2 ndc = float2(uv.x * 2.0 - 1.0, (uv.y * 2.0 - 1.0) * _ProjectionParams.x);
                #if defined(UNITY_REVERSED_Z)
                    float ndcZ = rawDepth;
                #else
                    float ndcZ = rawDepth * 2.0 - 1.0;
                #endif
                float K = UNITY_MATRIX_P._m20 * (ndc.x + UNITY_MATRIX_P._m02) / UNITY_MATRIX_P._m00
                        + UNITY_MATRIX_P._m21 * (ndc.y + UNITY_MATRIX_P._m12) / UNITY_MATRIX_P._m11
                        - UNITY_MATRIX_P._m22;
                float denom = ndcZ - K;
                denom = (abs(denom) < 1e-8) ? 1e-8 : denom;
                return UNITY_MATRIX_P._m23 / denom;
            }

            // 見えている面が、体の位置 bodyPos より _OccluderTolerance 以上手前か（＝手前に別の物がある）。
            // 深度が無い画素（背景・空）と正射影のカメラでは false（今までどおり印を立てる）
            bool SCPM_Occluded(float4 screenPos, float3 bodyPos)
            {
                if (unity_OrthoParams.w > 0.5) return false;
                float2 uv  = screenPos.xy / max(screenPos.w, 1e-5);
                float  raw = UNITY_SAMPLE_SCREENSPACE_TEXTURE(_CameraDepthTexture, SCPM_DEPTH_UV(uv)).r;
                #if defined(UNITY_REVERSED_Z)
                    if (raw < 1e-7) return false;
                #else
                    if (raw > 1.0 - 1e-7) return false;
                #endif
                float sceneZ = SCPM_EyeDepthOblique(uv, raw);
                float bodyZ  = -mul(UNITY_MATRIX_V, float4(bodyPos, 1.0)).z;   // 体の位置の視線方向の深さ
                return sceneZ < bodyZ - _OccluderTolerance;
            }

            struct appdata
            {
                float4 vertex : POSITION;
                float3 normal : NORMAL;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f
            {
                float4 pos     : SV_POSITION;
                float4 uvProj  : TEXCOORD0;   // Projector の 0..1 座標（視錐台クリップ用）
                float4 uvDepth : TEXCOORD1;   // Projector の near..far
                float3 bodyPos : TEXCOORD2;   // 膨張前の体の位置（手前の物で切る判定用、ワールド座標）
                float4 screenPos : TEXCOORD3; // 画面の位置（手前の物で切る判定で深度テクスチャを読む）
                UNITY_VERTEX_OUTPUT_STEREO
            };

            // 受け手レンダラーの原点が所有者のものか。ドロー単位で一定なので頂点で判定する。
            bool SCPM_IsOwner()
            {
                if (_OwnerMode < 0.5) return true;
                float3 origin = unity_ObjectToWorld._m03_m13_m23;
                if (distance(origin, _OwnerRoot.xyz) < _OwnerRoot.w) return true;   // 足元（GetPosition）
                if (distance(origin, _OwnerHips.xyz) < _OwnerHips.w) return true;   // 腰（SMR の rootBone）
                // 装着物（手に持つ物・帽子・靴など）: 原点が頭・胸・両手・両足のどれかに近いか
                return SCPM_Near(origin, _OwnerPt0) || SCPM_Near(origin, _OwnerPt1)
                    || SCPM_Near(origin, _OwnerPt2) || SCPM_Near(origin, _OwnerPt3)
                    || SCPM_Near(origin, _OwnerPt4) || SCPM_Near(origin, _OwnerPt5);
            }

            v2f vert(appdata v)
            {
                v2f o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_OUTPUT(v2f, o);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);

                // 所有者でなければ縮退させてフラグメントを 1 つも出さない。
                // (2, 2, 2, 1) は x > w なので必ず視錐台の外でクリップされる（w = 0 は除算が未定義になる環境がある）
                if (!SCPM_IsOwner()) { o.pos = float4(2.0, 2.0, 2.0, 1.0); return o; }

                float3 wp = mul(unity_ObjectToWorld, v.vertex).xyz;
                o.bodyPos = wp;
                float3 nw = UnityObjectToWorldNormal(v.normal);   // SkinnedMeshRenderer はスキニング済みの法線
                float  ln = length(nw);
                float3 n  = ln > 1e-6 ? nw / ln : float3(0.0, 0.0, 0.0);   // 法線の無いメッシュは膨らませない
                // 法線をカメラ側へ向けてから膨らませる（裏面も手前に来て ZTest に通る）。
                // _WorldSpaceCameraPos は VR の目ごと・ミラーカメラごとの値なので、どの視点でも正しい。
                float  s  = dot(n, _WorldSpaceCameraPos - wp) < 0.0 ? -1.0 : 1.0;
                wp += n * (s * _Inflate);

                o.pos     = mul(UNITY_MATRIX_VP, float4(wp, 1.0));
                // 非ステレオ版（片目ローカル 0..1）。ステレオの変換は深度を読む瞬間に SCPM_DEPTH_UV で 1 回だけ行う（CocoonDecal と同じ約束）
                o.screenPos = ComputeNonStereoScreenPos(o.pos);
                o.uvProj  = mul(unity_Projector,     v.vertex);   // 視錐台の判定は膨張前の頂点で
                o.uvDepth = mul(unity_ProjectorClip, v.vertex);
                return o;
            }

            fixed4 frag(v2f i) : SV_Target
            {
                UNITY_SETUP_STEREO_EYE_INDEX_POST_VERTEX(i);
                if (_FrustumClip > 0.5)
                {
                    float2 uv = i.uvProj.xy / max(i.uvProj.w, 1e-5);
                    float  d  = i.uvDepth.x / max(i.uvDepth.w, 1e-5);
                    if (any(uv < 0.0) || any(uv > 1.0) || d < 0.0 || d > 1.0) discard;
                }
                // 体の面より手前に別の物（腰に置いた手など）が見えている画素には立てない
                if (_OccluderCut > 0.5 && SCPM_Occluded(i.screenPos, i.bodyPos)) discard;
                // ColorMask 0 なら捨てられる。デバッグ表示（15）では緑で塗る
                return fixed4(0.1, 1.0, 0.3, 0.35);
            }
            ENDCG
        }
    }

    Fallback Off
}
