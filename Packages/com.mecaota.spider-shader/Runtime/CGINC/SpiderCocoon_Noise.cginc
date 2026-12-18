#ifndef SPIDERCOCOON_NOISE_INCLUDED
#define SPIDERCOCOON_NOISE_INCLUDED

// ---------------------------------------------------------------------------
// SpiderCocoon_Noise.cginc
// 糸の太さ個体差・うねり用の決定論的 1D ハッシュ／バリューノイズ（テクスチャ不要）。
// ---------------------------------------------------------------------------

// 1D ハッシュ [0, 1)
float SC_Hash11(float p)
{
    p = frac(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return frac(p);
}

// 符号付き 1D ハッシュ [-1, 1)
float SC_Hash11Signed(float p)
{
    return SC_Hash11(p) * 2.0 - 1.0;
}

// 1D バリューノイズ [0, 1)（太さの連続的なうねり用）
float SC_ValueNoise1(float x)
{
    float i = floor(x);
    float f = frac(x);
    float u = f * f * (3.0 - 2.0 * f);
    return lerp(SC_Hash11(i), SC_Hash11(i + 1.0), u);
}

#endif // SPIDERCOCOON_NOISE_INCLUDED
