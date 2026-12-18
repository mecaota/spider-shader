#ifndef SPIDERCOCOON_CORE_INCLUDED
#define SPIDERCOCOON_CORE_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Core.cginc
// 繭・袋繭シェーダーの共通 include スタック（標準順序）。
// CGINC/ 内の他ヘッダに先立って UnityCG / Lighting と粘液の帯一式を読み込む。
// ---------------------------------------------------------------------------
#include "UnityCG.cginc"
#include "Lighting.cginc"

#include "SpiderCocoon_Noise.cginc"
#include "SpiderCocoon_Common.cginc"
#include "SpiderCocoon_Thread.cginc"
#include "SpiderCocoon_Lighting.cginc"
#include "SpiderGoo_Shading.cginc"
#include "SpiderCocoon_Goo.cginc"

#endif // SPIDERCOCOON_CORE_INCLUDED
