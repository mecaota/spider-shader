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
//  立位から外れるにつれ全関節の支持平面による包みに移る。TS_WrapMapped の最後の出力は巻き座標(立位では袋の表面の位置、崩れた姿勢では半径 .17 の筒の上の固定の位置。その間は混ぜる)。
//  TS_BUNDLE 定義時は TS_WrapVertex の代わりに TS_BundleVertex を使う(uv.x は共通筒0、各筒1～4、連結5～7)。_TS_A0～3, _TS_B0～3 は筒ローカルの端点と半径(未使用は最初の組を複写)。
//  TS_BUNDLE 定義時も、端点を渡すまではレンダラーを無効にする。
//  崩れた姿勢の袋は、元のメッシュの範囲より横へ広がり、床の下や頭の上へもはみ出すことがある。呼ぶ側でメッシュの Bounds を広げておく。
//  TS_BUNDLE の頂点は筒ローカル。各筒(uv.x 1～4)は、端点から半径の向きへ r、軸の向きへ両端で 0.575r 外に出る(1 軸あたり最大 約 1.16r)。
//  r は各筒の _TS_Ai.w で決まり、_TS_Bi.w は使わない。連結の糸の太さは、筒 1 の側の端で _TS_A0.w の 0.68 倍、筒 i の側の端で r の 0.68 倍になる。
//  共通の筒(uv.x 0)は、端点を半径 .w(A・B とも)の球として包んで丸めるので、水平には端点の広がりに比例して外に出る。
//  Bounds の余白(端点の範囲の外に足す量。安全な上限): 水平は軸ごとに「その軸の端点の広がりの半分 × 0.24 + 最大の .w × 1.24 + 0.004」、上下は「最大の .w × 1.16」。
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

// 水平8方向の支持平面。両端の球を含む半空間は、その間のカプセルも含む。
struct TS_Hull
{
    float4 sides, down, up, low, high, a, b, c, d;
    float4 diag, dd, du, dl, dh, da, db;
    float2 ends;
};

TS_Hull TS_EmptyHull()
{
    TS_Hull h;
    h.sides = h.down = h.up = h.low = h.high = -100;
    h.a = h.b = h.diag = h.dd = h.du = h.dl = h.dh = h.da = h.db = -100;
    h.c = h.d = -100;
    h.ends = -100;
    return h;
}

void TS_AddRing(inout TS_Hull h, float4 b, float radius)
{
    float4 p = float4(b.xz,-b.xz)+radius;
    h.sides = max(h.sides,p+b.w);
    h.down = max(h.down,p-.75*b.y+1.25*b.w);
    h.up = max(h.up,p+.75*b.y+1.25*b.w);
    h.low = max(h.low,p-2.4*b.y+2.6*b.w);
    h.high = max(h.high,p+2.4*b.y+2.6*b.w);
    h.a = max(h.a,p-.29*b.y+1.0412*b.w);
    h.b = max(h.b,p+.29*b.y+1.0412*b.w);
    h.c = max(h.c,p-.12*b.y+1.00718*b.w);
    h.d = max(h.d,p+.12*b.y+1.00718*b.w);
    float2 q = float2(b.x+b.z,b.x-b.z)*.70710678;
    p = float4(q,-q)+radius;
    h.diag = max(h.diag,p+b.w);
    h.dd = max(h.dd,p-.75*b.y+1.25*b.w);
    h.du = max(h.du,p+.75*b.y+1.25*b.w);
    h.dl = max(h.dl,p-2.4*b.y+2.6*b.w);
    h.dh = max(h.dh,p+2.4*b.y+2.6*b.w);
    h.da = max(h.da,p-.29*b.y+1.0412*b.w);
    h.db = max(h.db,p+.29*b.y+1.0412*b.w);
    h.ends = max(h.ends,float2(-b.y,b.y)+b.w);
}

void TS_AddBall(inout TS_Hull h, float4 b)
{
    TS_AddRing(h,b,0);
}

float3 TS_HullPoint(TS_Hull h, float t, float2 n)
{
    float cap = 1;
#ifndef TS_BUNDLE
    float d = saturate(min(t,1-t)*12);
    cap = sqrt(d*(2-d));
    float y = lerp(-h.ends.x,h.ends.y,saturate((t*12-1)*.1));
#else
    float y = lerp(-h.ends.x,h.ends.y,t);
#endif
    float4 e = min(h.sides,min(min(h.down+.75*y,h.up-.75*y),min(h.low+2.4*y,h.high-2.4*y)));
    e = min(e,min(h.a+.29*y,h.b-.29*y));
    e = min(e,min(h.c+.12*y,h.d-.12*y));
    float4 diag = min(h.diag,min(min(h.dd+.75*y,h.du-.75*y),min(h.dl+2.4*y,h.dh-2.4*y)));
    diag = min(diag,min(h.da+.29*y,h.db-.29*y));
    float2 mid = (e.xy-e.zw)*.5;
    float2 halfSize = (e.xy+e.zw)*.5;
    float2 ray = n*halfSize;
    float2 m = float2(mid.x+mid.y,mid.x-mid.y)*.70710678;
    float2 v = float2(ray.x+ray.y,ray.x-ray.y)*.70710678;
    // 対角面に中心が近づいても、細い突起が出ないようにする。
    float limit = .48*max(halfSize.x,halfSize.y);
#ifdef TS_BUNDLE
    limit = max(limit,.035);
    float pad = .004;
    float roundness = 2.35;
#else
    limit = max(limit,.085);
    float pad = .016;
    float roundness = min(2.85,2.05+1.8*max(halfSize.x,halfSize.y));
#endif
    float4 k = float4(abs(n),max(v/max(limit,diag.xy-m),-v/max(limit,diag.zw+m)));
    k *= k;
    float scale = sqrt(sqrt(roundness/dot(k,k)));
    float2 xz = mid + cap*(ray*scale+pad*n);
#ifndef TS_BUNDLE
    y += (t<.5 ? -.043 : .043)*(1-d);
#endif
    return float3(xz.x,y,xz.y);
}

void TS_HullVertex(TS_Hull h, float t, float2 n, float3 size, out float3 posOS, out float3 normalWS)
{
    float3 p = TS_HullPoint(h,t,n);
    float2 stepN = float2(-n.y,n.x)*.046;
#ifdef TS_NORMAL_FORWARD
    float3 around = TS_HullPoint(h,t,normalize(n+stepN))-p;
    float3 up = TS_HullPoint(h,t+.005,n)-p;
#else
    float3 around = TS_HullPoint(h,t,normalize(n+stepN))-TS_HullPoint(h,t,normalize(n-stepN));
    float3 up = TS_HullPoint(h,t+.005,n)-TS_HullPoint(h,t-.005,n);
#endif
    float3 normal = cross(up,around) + float3(n.x,0,n.y)*1e-7;
#ifndef TS_BUNDLE
    if (t<=0 || t>=1) normal = float3(0,t-.5,0);
#endif
    normalWS = UnityObjectToWorldNormal(normal*size);
    posOS = p/size;
}

#ifdef TS_BUNDLE
float4 _TS_A0, _TS_B0, _TS_A1, _TS_B1, _TS_A2, _TS_B2, _TS_A3, _TS_B3;

float _TS_Count, _TS_Split;

void TS_BundleVertex(float height, float2 n, float part, out float3 posOS, out float3 normalWS, out float fade)
{
    float t = height+.5;
    bool cord = part>=5;
    float i = cord ? part-3 : part;
    fade = part==0 ? 1-_TS_Split : (i<=_TS_Count ? _TS_Split : 0);
    posOS = 0;
    normalWS = float3(0,1,0);
    if (fade<=0) return;
    if (part==0)
    {
        TS_Hull h = TS_EmptyHull();
        TS_AddBall(h,_TS_A0); TS_AddBall(h,_TS_B0);
        TS_AddBall(h,_TS_A1); TS_AddBall(h,_TS_B1);
        TS_AddBall(h,_TS_A2); TS_AddBall(h,_TS_B2);
        TS_AddBall(h,_TS_A3); TS_AddBall(h,_TS_B3);
        TS_HullVertex(h,t,n,float3(1,1,1),posOS,normalWS);
        return;
    }
    float3 a = i==1 ? _TS_A0.xyz : i==2 ? _TS_A1.xyz : i==3 ? _TS_A2.xyz : _TS_A3.xyz;
    float3 b = i==1 ? _TS_B0.xyz : i==2 ? _TS_B1.xyz : i==3 ? _TS_B2.xyz : _TS_B3.xyz;
    float r = i==1 ? _TS_A0.w : i==2 ? _TS_A1.w : i==3 ? _TS_A2.w : _TS_A3.w;
    if (cord)
    {
        b = (a+b)*.5;
        a = (_TS_A0.xyz+_TS_B0.xyz)*.5;
        r = lerp(_TS_A0.w,r,t)*(.19+.49*pow(abs(2*t-1),4));
    }
    float3 axis = b-a;
    if (dot(axis,axis)<1e-8) { fade = 0; return; }
    axis = normalize(axis);
    float3 x = normalize(cross(axis,abs(axis.z)<.95 ? float3(0,0,1) : float3(1,0,0)));
    float3 radial = n.x*x+n.y*cross(x,axis);
    posOS = lerp(a,b,t)+r*radial;
    if (!cord) posOS += axis*(height*r*1.15);
    normalWS = UnityObjectToWorldNormal(radial);
}

// 単一包絡ハル＋底極丸め版の頂点（手首束ね等の単体メッシュ向け）。
void TS_BundleHullVertex(float3 vertexOS, out float3 posOS, out float3 normalWS)
{
    TS_Hull h = TS_EmptyHull();
    TS_AddBall(h,_TS_A0); TS_AddBall(h,_TS_B0);
    TS_AddBall(h,_TS_A1); TS_AddBall(h,_TS_B1);
    TS_AddBall(h,_TS_A2); TS_AddBall(h,_TS_B2);
    TS_AddBall(h,_TS_A3); TS_AddBall(h,_TS_B3);
    float t = vertexOS.y + .5;
    TS_HullVertex(h,max(0,(t-.1)/.9),vertexOS.xz,float3(1,1,1),posOS,normalWS);
    if (t < .1)
    {
        float3 pole = .5*(TS_HullPoint(h,0,float2(1,0))+TS_HullPoint(h,0,float2(-1,0)));
        float d = 1-10*t;
        posOS = lerp(pole,posOS,sqrt(saturate(1-d*d)));
        posOS.y -= .021*d;
        normalWS = normalize(lerp(normalWS,UnityObjectToWorldNormal(float3(0,-1,0)),d));
    }
}

#ifdef SPIDERCOCOON_GOO_INCLUDED
// 単一包絡ハル束ね（TS_BUNDLE）のピクセル陰影（螺旋＋下地＋ほつれ＋パール艶）。
fixed4 TS_BundleShade(float3 localPos, float3 worldPos, float3 N, float3 V, float3 keyDir)
{
    float u = atan2(localPos.z,localPos.x)/(2*UNITY_PI)+.5;
    float count = max(1,round(_WindingCount*_ThreadDensity));
    float y = localPos.y+.5;
    float row = y*count;
    float wave = STG_ValueNoise2Wrap(float2(u*13,row*.64),float2(13,0));
    float grain = STG_ValueNoise2Wrap(float2(u*37,row*1.21),float2(37,0));
    float du = min(fwidth(u),fwidth(frac(u+.5)));
    float detail = 1-smoothstep(.25,.85,du*89);
    float fuzz = STG_ValueNoise2Wrap(float2(u*89,row*.93),float2(89,0));
    float fine = (fuzz-.5)*detail;
    float cx = SCG_LayerCx(0,count,true);
    float3 wrap = localPos;
    float drift = .35*(wave-.5)+.21*(grain-.5)+.13*fine;
    float cycle = row+drift+u*cx;
    wrap.y += (drift+.049*sin(2*UNITY_PI*cycle)*(grain-wave))/count;
    float lip = (1-y)*count;
    float fray = STG_ValueNoise2Wrap(float2(u*47,row*.5),float2(47,0));
    float edge = saturate((lip+1.15*(fray-.5)+.55*fine-.22)/1.85);
    fixed4 silk = SC_ShadeCocoonAtExUnclipped(wrap,worldPos,N,
        unity_ObjectToWorld._m00_m10_m20,unity_ObjectToWorld._m01_m11_m21,edge);

    // 既存の螺旋と半巻きずらした糸を、巻き終えた部分だけに重ねる。
    float phase = (wrap.y+.5)*count + u*cx;
    float aa = clamp(fwidth(wrap.y)*count+du,.015,.5);
    float d = abs(frac(phase+.21*(grain-.5)+.09*fine)-.5);
    float width = .16+.21*wave+.14*grain+.08*fine;
    width *= smoothstep(.04,1.36,lip+1.22*(fray-.5)+.6*fine);
    float wound = _WindEnable > .5 ? smoothstep(0,.09,_WindProgress-y*.91) : 1;
    float fill = (1-smoothstep(width-aa*.5,width+aa*.5,d))*wound;
    fill *= .96*smoothstep(0,.08,width)*_GooOpacity;
    float backing = fill*(1-silk.a);
    float alpha = silk.a+backing;
    float3 pearl = lerp(float3(.58,.55,.73),float3(.90,.88,.99),smoothstep(0,.28,width-d));
    silk.rgb = (silk.rgb*silk.a+pearl*backing)/max(alpha,.001);
    silk.a = alpha;
    float loose = abs(frac(phase+.31*wave+.18*fine)-.5);
    float strand = 1-smoothstep(.025,.085+aa*.32,loose);
    float endMask = smoothstep(.22,.62,fray+.32*fine)*saturate(lip*4)*_GooOpacity;
    silk.a *= lerp(.32+.68*edge,1,smoothstep(.6,1.6,lip));
    silk.a = max(silk.a,strand*endMask*wound*(1-smoothstep(.6,1.7,lip)));
    silk.rgb = lerp(float3(.83,.81,.96),silk.rgb,smoothstep(.01,.3,alpha));
    float ridge = abs(frac(phase+.37+.09*fine)-.5);
    float glint = 1-smoothstep(.018,.063+aa*.38,ridge);
    silk.rgb *= lerp(float3(.83,.81,.94),float3(1,1,1),saturate(dot(N,V)));
    silk.rgb *= .84 + .105*saturate(dot(N,V)) + .10*dot(N,keyDir);
    silk.rgb *= lerp(float3(.80,.78,.93),float3(1,1,1),smoothstep(.025,.24,d+aa*.42));
    silk.rgb += _GooGlossColor.rgb*_GooGlossColor.a*_GooGloss*_GooAmount*glint*(.08+.38*smoothstep(.22,.72,grain+.48*fine))
        *(.25+.75*saturate(dot(N,normalize(V+keyDir*.48))))*(1-smoothstep(.22,.5,aa));
    return silk;
}
#endif // SPIDERCOCOON_GOO_INCLUDED
#else
float TS_Ordered(float4 f, float4 k, float4 t, float4 a, float4 w, float4 e, float4 s, float2 side)
{
    float2 front = float2(-side.y,side.x);
    float3 lateral = float3(dot(a.xz-_Pelvis.xz,side),dot(w.xz-_Pelvis.xz,side),dot(e.xz-_Ribs.xz,side));
    float3 depth = float3(dot(a.xz-_Pelvis.xz,front),dot(w.xz-_Pelvis.xz,front),dot(e.xz-_Ribs.xz,front));
    float gap = min(min(k.y-f.y,t.y-k.y)-.12,_Pelvis.y+.09-t.y);
    gap = min(gap,min(w.y+.01-a.y,min(e.y-w.y,s.y-e.y)-.055));
    gap = min(gap,min(_Skull.y-.04-s.y,min(lateral.x,min(lateral.y,lateral.z))-.065));
    gap = min(gap,min(dot(f.xz-_Pelvis.xz,side)-.005,dot(k.xz-_Pelvis.xz,side)));
    gap = min(gap,min(.14-abs(dot(k.xz-_Pelvis.xz,front)),.18-abs(dot(f.xz-_Pelvis.xz,front))));
    depth = abs(depth);
    float reach = max(depth.x,max(depth.y,depth.z));
    return min(smoothstep(-.045,0,gap),1-smoothstep(.115,.17,reach));
}

float TS_Upright()
{
    float2 side = _RS.xz-_LS.xz;
    float len = length(side);
    side /= max(len,.001);
    float gap = min(len-.09,.12-abs(_RS.y-_LS.y));
    gap = min(gap,min(_Ribs.y-_Pelvis.y-.13,_Skull.y-_Ribs.y-.09));
    gap = min(gap,.19-length(_Skull.xz-_Pelvis.xz));
    gap = min(gap,min(.095-abs(_LF.y-_RF.y),.14-abs(_LK.y-_RK.y)));
    return min(smoothstep(-.045,0,gap),min(
        TS_Ordered(_LF,_LK,_LT,_LH,_LW,_LE,_LS,-side),
        TS_Ordered(_RF,_RK,_RT,_RH,_RW,_RE,_RS,side)));
}

void TS_FreePose(float height, float2 n, out float3 posOS, out float3 normalWS)
{
    TS_Hull h = TS_EmptyHull();
    TS_AddBall(h,float4(_Skull.xyz,.16));
    TS_AddBall(h,float4(_Ribs.xyz,.165));
    TS_AddBall(h,float4(_Pelvis.xyz,.153));
    TS_AddBall(h,float4(_LF.xyz,.115)); TS_AddBall(h,float4(_RF.xyz,.115));
    TS_AddBall(h,float4(_LK.xyz,.086)); TS_AddBall(h,float4(_RK.xyz,.086));
    TS_AddBall(h,float4(_LT.xyz,.105)); TS_AddBall(h,float4(_RT.xyz,.105));
    TS_AddBall(h,float4(_LH.xyz,.078)); TS_AddBall(h,float4(_RH.xyz,.078));
    TS_AddBall(h,float4(_LW.xyz,.071)); TS_AddBall(h,float4(_RW.xyz,.071));
    TS_AddBall(h,float4(_LE.xyz,.078)); TS_AddBall(h,float4(_RE.xyz,.078));
    TS_AddBall(h,float4(_LS.xyz,.115)); TS_AddBall(h,float4(_RS.xyz,.115));
    if (_Hem.x>.215)
    {
        float r = (_Hem.x+.035)*smoothstep(.215,.265,_Hem.x);
        float y = _Pelvis.y+_Hem.y;
        TS_AddRing(h,float4(_Pelvis.x,y,_Pelvis.z,.035),r);
    }
    float wrapH = max(_WrapHeight, 1e-4);
    TS_HullVertex(h,height+.5,n,float3(1.75,wrapH,1.75),posOS,normalWS);
    posOS.y -= .5;
}

void TS_Standing(float height, float2 direction, out float3 posOS, out float3 normalWS)
{
    float wrapH = max(_WrapHeight, 1e-4);
    float y = (height+.5)*wrapH;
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
    float3 size = float3(1.75,wrapH,1.75);
    normalWS = UnityObjectToWorldNormal(cross(up,around)*size + float3(n.x,0,n.y)*1e-7);
    posOS = p/size - float3(0,.5,0);
}

void TS_WrapMapped(float height, float2 direction, out float3 posOS, out float3 normalWS, out float3 wrap)
{
    float upright = TS_Upright();
    float3 p = 0, a = 0, q = 0, b = 0;
    [branch] if (upright>0) TS_Standing(height,direction,p,a);
    [branch] if (upright<1) TS_FreePose(height,direction,q,b);
    posOS = lerp(q,p,upright);
    normalWS = normalize(lerp(b,a,upright));
    wrap = lerp(float3(direction.x*.17,height,direction.y*.17),p,upright);
}

void TS_WrapVertex(float height, float2 direction, out float3 posOS, out float3 normalWS)
{
    float3 wrap;
    TS_WrapMapped(height,direction,posOS,normalWS,wrap);
}
#endif

#endif
