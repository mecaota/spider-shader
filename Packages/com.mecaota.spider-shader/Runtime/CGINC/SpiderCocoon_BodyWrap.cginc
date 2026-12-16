// =============================================================================
//  SpiderCocoon_BodyWrap.cginc — 体の形に沿う袋の頂点変形と、裾の広がりの補正
//
//  Udon が体の 17 か所を MaterialPropertyBlock で渡し、筒のメッシュを体の輪郭へ寄せる。
//  糸の見た目は含まない。呼ぶ側のシェーダーが塗る。
//
//  s = 目の高さ(m) / 1.6。関節の float4 = (床からのローカル位置 / s, 半径)。半径は s で割った単位(標準の体格での寸法)。
//  左右 L/R: F 足, K 膝, T 腿, H 指先, W 手首, E 肘, S 肩。ほかに _Pelvis, _Ribs, _Skull。
//  _WrapHeight = 高さ / s。0 より大きい値が必須(0 だと頂点が NaN になる)。値を渡すまではレンダラーを無効にする。
//  _Hem.xy = (裾の半径, 骨盤からの高さ)。半径と同じ単位。_Hem.x が .215 以下で無効、.265 で全部効く。
//  メッシュは高さの中央が原点、スケール = s * (1.75, _WrapHeight, 1.75)。
//  頂点をオブジェクト空間の値から作るので、呼ぶ側のシェーダーに "DisableBatching"="True" が必須。
//  include 前に TS_NORMAL_FORWARD を定義すると、法線は中央差分(5点)から片側差分(3点)に切り替わる。
//  UNITY_SETUP_INSTANCE_ID の後で:
//    float3 posOS, normalWS;
//    TS_WrapVertex(v.vertex.y, v.vertex.xz, posOS, normalWS); // y は [-.5,.5]、xz は単位ベクトル
//  裾だけ使う(_LF, _RF, _Pelvis, _Hem が要る):
//    float cover = TS_ApplyHem(y, TS_HemProfile(), xz); // y と xz は関節と同じ空間。xz は外へ押し出されて書き換わる
// =============================================================================
#ifndef SPIDER_COCOON_BODYWRAP_INCLUDED
#define SPIDER_COCOON_BODYWRAP_INCLUDED

#include "UnityCG.cginc"

float4 _LF, _RF, _LK, _RK, _LT, _RT, _LH, _RH, _LE, _RE, _LS, _RS;
float4 _Hem;
float4 _LW, _RW;
float4 _Pelvis, _Ribs, _Skull;
float _WrapHeight;

float2 TS_HemProfile()
{
    return float2(_Hem.x, _Pelvis.y + _Hem.y);
}

float TS_ApplyHem(float y, float2 skirt, inout float2 p)
{
    float cover = 0;
    if (skirt.x > .215)
    {
        float bottom = min(_LF.y,_RF.y);
        float t = saturate((y-skirt.y)/max(.05,_Pelvis.y+.04-skirt.y));
        cover = smoothstep(bottom,max(bottom+.01,skirt.y),y) * (1-t*t*(2-t));
        cover *= smoothstep(.215,.265,skirt.x);
        float2 delta = p-_Pelvis.xz;
        p += normalize(delta+float2(.00001,0))*max(0,skirt.x+.035-length(delta))*cover;
    }
    return cover;
}

float4 TS_Section(float4 a, float4 b, float y)
{
    return lerp(a,b,saturate((y-a.y)/max(.001,b.y-a.y)));
}

float4 TS_Side(float4 foot, float4 knee, float4 thigh, float4 hand,
            float4 wrist, float4 elbow, float4 shoulder, float y, float4 trunk)
{
    float4 leg = y < knee.y ? TS_Section(foot,knee,y) : TS_Section(knee,thigh,y);
    float calf = y-lerp(foot.y,knee.y,.67);
    leg.w += .012*exp2(-95*calf*calf);
    float4 base = lerp(leg,trunk,smoothstep(thigh.y-.09,thigh.y+.12,y));
    float4 arm = y < wrist.y ? TS_Section(hand,wrist,y) :
                 y < elbow.y ? TS_Section(wrist,elbow,y) : TS_Section(elbow,shoulder,y);
    float span = length(hand.xz-_Pelvis.xz);
    float tension = smoothstep(hand.y-.16-.83*span,hand.y-.012,y);
    tension *= 1-smoothstep(shoulder.y,shoulder.y+.10,y);
    arm.w += .018*exp2(-180*(y-hand.y)*(y-hand.y));
    arm.w += .016*exp2(-115*(y-shoulder.y)*(y-shoulder.y));
    return lerp(base,arm,tension);
}

float TS_Ridge(float3 p, float2 axis, float4 a, float4 b, float width)
{
    float2 q = float2(dot(p.xz-a.xz,axis),p.y-a.y);
    float2 d = float2(dot(b.xz-a.xz,axis),b.y-a.y);
    q -= d*saturate(dot(q,d)/max(dot(d,d),1e-5));
    return exp2(-dot(q,q)/(width*width));
}

float TS_Limb(float3 p, float2 axis, float4 a, float4 b, float4 c, float width)
{
    float upper = TS_Ridge(p,axis,a,b,width);
    float lower = TS_Ridge(p,axis,b,c,width*.84);
    return upper + (1-upper)*lower;
}

float3 TS_Shell(float y, float2 n, float2 skirt)
{
    float4 trunk = y < _Ribs.y ? TS_Section(_Pelvis,_Ribs,y) : TS_Section(_Ribs,_Skull,y);
    float4 l = TS_Side(_LF,_LK,_LT,_LH,_LW,_LE,_LS,y,trunk);
    float4 r = TS_Side(_RF,_RK,_RT,_RH,_RW,_RE,_RS,y,trunk);
    float2 axis = normalize(_RS.xz-_LS.xz+float2(.0001,0));
    float x = dot(n,axis);
    float4 edge = x < 0 ? l : r;
    float4 mid = lerp((l+r)*.5,trunk,smoothstep(_Pelvis.y-.24,_Pelvis.y,y));
    float span = lerp(length(l.xz-mid.xz),length(r.xz-mid.xz),smoothstep(-.32,.32,x));
    float u = sin(abs(x)*1.5707963);
    float radius = lerp(mid.w,edge.w,x*x) + (.12-.09*x*x)*span + .012;
    float crown = y-_Skull.y-.035;
    radius += .014*exp2(-210*crown*crown);
    float2 p = lerp(mid.xz,edge.xz,u) + n*radius;
    float flare = saturate((span-.14)*3);
    float2 front = float2(-axis.y,axis.x);
    p += front*dot(n,front)*(.018 + .042*flare + .065*x*x);
    float cover = TS_ApplyHem(y,skirt,p);
    float3 q = float3(p.x,y,p.y);
    float arms = TS_Limb(q,axis,_LS,_LE,_LW,.061) + TS_Limb(q,axis,_RS,_RE,_RW,.061);
    float legs = TS_Limb(q,axis,_LT,_LK,_LF,.074) + TS_Limb(q,axis,_RT,_RK,_RF,.074);
    float body = .052*TS_Ridge(q,axis,_Ribs,_Ribs,.139) + .034*TS_Ridge(q,axis,_Pelvis,_Pelvis,.116);
    float head = .022*TS_Ridge(q,axis,_Skull,_Skull,.09);
    float relief = body + head + .042*arms + .036*legs;
    p += front*dot(n,front)*relief*(1-cover)*(1-cover);
    float lower = smoothstep(min(_LF.y,_RF.y)-.09,min(_LF.y,_RF.y)-.015,y);
    float upper = 1-smoothstep(_Skull.y,_Skull.y+.13,y);
    p = lerp(y<_Pelvis.y ? (_LF.xz+_RF.xz)*.5 : _Skull.xz,p,lower*upper);
    return float3(p.x,y,p.y);
}

void TS_WrapVertex(float height, float2 direction, out float3 posOS, out float3 normalWS)
{
    float y = (height+.5)*_WrapHeight;
    float2 n = direction;
    float2 skirt = TS_HemProfile();
    float3 p = TS_Shell(y,n,skirt);
    float2 stepN = float2(-n.y,n.x)*.046;
#ifdef TS_NORMAL_FORWARD
    float3 around = TS_Shell(y,normalize(n+stepN),skirt)-p;
    float3 up = TS_Shell(y+.018,n,skirt)-p;
#else
    float3 around = TS_Shell(y,normalize(n+stepN),skirt)-TS_Shell(y,normalize(n-stepN),skirt);
    float3 up = TS_Shell(y+.018,n,skirt)-TS_Shell(y-.018,n,skirt);
#endif
    float3 size = float3(1.75,_WrapHeight,1.75);
    normalWS = UnityObjectToWorldNormal(cross(up,around)*size + float3(n.x,0,n.y)*1e-7);
    posOS = p/size - float3(0,.5,0);
}

#endif
