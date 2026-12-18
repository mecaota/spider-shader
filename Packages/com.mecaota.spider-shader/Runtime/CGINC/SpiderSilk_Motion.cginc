#ifndef SPIDER_SILK_MOTION_INCLUDED
#define SPIDER_SILK_MOTION_INCLUDED

// 共有弾性波形。出力 [-1, 1]、シミュレーション状態なし。
// phase は糸・区間ごとに定数、coordinate はスパン上の座標。
float SSM_ElasticWave(float coordinate, float waves, float time, float phase)
{
    float p = coordinate * max(waves, 0.0) * 6.28318530718 + phase;
    return 0.72 * sin(time + p) + 0.28 * sin(time * 1.63 - p * 0.73 + 1.7);
}

// 両端の支点で厳密に 0 となる垂れ包絡線（スパン外 UV はクランプ）。
float SSM_PinEnvelope(float along)
{
    float t = saturate(along);
    return 4.0 * t * (1.0 - t);
}

// 垂れ下がり変位（m）。基準軌道より常に下側（>= 0）。
float SSM_GravitySag(float along, float amount, float oscillation,
                     float waves, float time, float phase)
{
    return max(amount, 0.0) * SSM_PinEnvelope(along)
         * (1.0 + saturate(oscillation) * SSM_ElasticWave(along, waves, time, phase));
}
#endif
