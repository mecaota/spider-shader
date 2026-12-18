#ifndef SPIDERCOCOON_CORE_INCLUDED
#define SPIDERCOCOON_CORE_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Core.cginc
// 繭系シェーダー（Cocoon / CocoonMesh / CocoonBodyWrap）共通の標準 include スタック。
// UnityCG / Lighting に続き、共通基盤から粘液の帯までを依存順に読み込む。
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
