/// ミュージック・Fire・tadori を開くときの、粒の形。土台（粒のもと・写し・時間）は MoonOpen と同じで、ここは描き方だけ。
/// 1 ミュージック：レコード → 渦まく銀河（光の輪が走る） → 星の線 → 花
/// 2 Fire：線香花火。最後に玉が落ちて、はねた光が画面になる
/// 3 tadori：方位磁石。針がゆれて北で止まり、広がって地図になる
enum GrainShapes {
    /// u：画面の大きさ（点）・時間・画面の高さ／アイコンの場所・まんなかの高さ・どの形か（1〜3）
    static let shader = """
    #include <metal_stdlib>
    using namespace metal;
    struct Sky { float4 at [[position]]; };
    vertex Sky skyV(uint i [[vertex_id]]) { Sky o; o.at = float4(i == 1 ? 3. : -1., i == 2 ? 3. : -1., 0., 1.); return o; }
    static float ee(float a, float b, float t) { t = clamp((t - a) / (b - a), 0., 1.); return t * t * t * (t * (t * 6. - 15.) + 10.); }
    static float ss(float a, float b, float t) { return smoothstep(a, b, t); }
    static float md(float a, float b) { return a - b * floor(a / b); }
    static float sq(float a) { return a * a; }
    static float h1(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    static float2 rot(float2 v, float a) { float c = cos(a), n = sin(a); return float2(v.x * c - v.y * n, v.x * n + v.y * c); }
    constant float PI = 3.14159, TAU = 6.2832;
    constant float HOLD = .2;  // レコードの形のまま、とどまる長さ
    constant float MORE = .62; // ミュージックは場面が多いぶん、終わりがおそい
    static float held(float t) { return t < .6 ? t : max(.6, t - HOLD); }

    fragment float4 skyF(Sky o [[stage_in]], constant float *u [[buffer(0)]]) {
      float2 q = o.at.xy * 420. / u[0], C = float2(210., u[6]), I = float2(u[4], u[5]); bool music = u[7] < 1.5; float T = music ? held(u[2]) : u[2], more = music ? MORE : 0.;
      float w = length(q - I) + h1(floor(q / 3.)) * 46., f = ee(0., .5, T) * 1120. - 40., sky = T > .5 ? 1. : 1. - ss(f - 50., f, w); // アイコンから外へ、夜がひろがる
      float3 n = float3(.010, .011, .014); float l = length(q - C);
      if (music) {
        n += float3(1., .98, .95) * (exp(-l / 55.) * .55 + exp(-l / 210.) * .16) * ee(1.30, 1.52, T) * exp(-max(0., T - 1.52) * 6.); // トンネルの出口
        float beat[5] = { .60, .77, .94, 1.78, 1.98 };
        for (int k = 0; k < 5; k++) { float b = T - beat[k]; if (b > 0.) n += float3(.95, .97, 1.) * (exp(-l / 120.) * .22 + .16 * exp(-abs(l - b * 620.) / 34.)) * exp(-b * 7.); }
        n += float3(.95, .96, 1.) * exp(-length((q - C - float2(0., 10.)) * float2(1., 1.4)) / 85.) * .30 * ee(.62, .95, T) * (1. - ee(1.02, 1.3, T)); // 銀河のまんなか
      }
      float al = 1. - ee(1.62 + more, 2.1 + more, T);
      n += (h1(o.at.xy + T) - .5) / 200.; // 暗いところの縞を消す
      return float4(clamp(n, 0., 1.) * al * sky, al * sky);
    }

    struct Ball { float4 s; float4 m; };
    struct Dot { float4 at [[position]]; float3 col; float2 u; float soft; };
    /// 形の中の場所（z は手前）と明るさ。J：画面の自分の場所へ降りるぐあい、mx：形に集まるぐあい
    struct Spot { float3 at; float br; float J; float mx; float spin; };

    static Spot record(float tr, float4 s, float f, float i, float ang, float g1) {
      float t = held(tr); bool rb = i < .24; float ii = rb ? i / .24 : (i - .24) / .76;
      // レコード：溝に光がすべる
      float r0 = rb ? mix(128., 176., sqrt(s.x)) : mix(20., 176., sqrt(ii)); r0 = r0 < 38. ? r0 : floor(r0 / 5.2) * 5.2 + s.z * 1.3;
      float a = ang + tr * 4.6, wo = ss(.72, .98, t), r = r0 * (1. + .22 * wo), w = wo * 30. * sin(r * .085 - t * 17.) * (.55 + .45 * sin(a * 3. + t * 5.)) * ss(20., 80., r);
      float3 D1 = float3(cos(a) * r, sin(a) * r, w); float an = a - 1.5 * (tr - .9), sh = pow(abs(cos(an - .7)), 26.) + .5 * pow(abs(cos(an - 2.1)), 40.);
      float b1 = (r0 < 38. ? .5 : .16) + .85 * sh * (1. - .6 * wo) + wo * .75 * ss(0., 26., w);
      // 溝がほどけて、銀河の2本の腕に
      float lo = ss(.62, .98, t), rg = 14. + 290. * pow(s.x, .85), arm = floor(f * 8.) < 4. ? 0. : PI;
      float tw = arm + log(rg / 14.) * 2.3 + (s.w - .5) * (s.z - .5) * 5.2 + (fract(s.w * 7.) - .5) * .5 + t * (1.2 + 70. / (rg + 40.));
      float3 G = float3(cos(tw) * rg, sin(tw) * rg, (s.y - .5) * 90. * exp(-rg / 60.) + 18. * sin(rg * .05 - t * 9.));
      if (s.y < .16) { float rc = 46. * s.x * s.x + 3.; G = float3(cos(ang) * rc, sin(ang) * rc, (s.z - .5) * rc * 1.2); }
      D1 = mix(D1, G, lo); b1 = mix(b1, s.y < .16 ? .75 : .30 + .9 * pow(s.z, 5.), lo) * .6;
      for (int q = 0; q < 3; q++) { float o = t - .66 - float(q) * .16, pu = step(0., o) * exp(-sq((mix(r0, rg, lo) - o * 760.) / 20.)); b1 += 1.5 * pu; D1.z += pu * 30.; } // 走る光の輪
      float til = mix(mix(1.05, .84, ee(.4, .85, tr)), .80, lo); D1.yz = rot(D1.yz, til); D1.y += wo * 26. * cos(1.5708 - til);
      // まんなかへ吸いこまれ、星が線になって流れる
      float n = floor(f * 230.), n1 = fract(sin(n * 12.9) * 4375.5), n2 = fract(sin(n * 78.2) * 2341.7), n3 = fract(sin(n * 37.7) * 937.5);
      float fl = max(0., t - .96) * 2300., rr = 52. + n2 * 260., Z = -1700. + md(n3 * 2100. + fl * (1. + .3 * n1), 2100.), aa = n1 * TAU + Z * .0006 + t * .5; Z -= s.x * mix(40., 260., ee(1.05, 1.4, t));
      float3 D2 = float3(cos(aa) * rr + (s.y - .5) * 1.6, sin(aa) * rr + (s.z - .5) * 1.6, Z); float b2 = (.25 + 1.1 * (1. - s.x)) * ss(-1700., -700., Z) * (1. - ss(260., 400., Z));
      if (rb) { float k = floor(ii * 5.), c = s.x * TAU * 1.5 + k * 1.2566 + t * 5.; D2 = float3(cos(c) * (20. + s.x * 40.), sin(c) * (20. + s.x * 40.), -1300. + s.x * 500.); b2 = .8 * (1. - s.x); }
      float Zp = 300. - md((t - 1.05) * 3900., 1300.); b2 = b2 * .38 + b2 * 2.6 * exp(-sq((Z - Zp) / 95.)); // 光の帯
      D2.xy += float2(sin(Z * .0032 + t * 2.), cos(Z * .0027 + t * 1.5)) * float2(-Z * .09, -Z * .06);
      // 何重もの花びらが開く
      float kk = rb ? 5. : floor(ii * 5.), np = 5. + kk, op = ee(1.44 + kk * .03, 1.88 + kk * .03, t), bt = 1. + .07 * sin(t * 19. - kk * .8), pe = pow(abs(cos(ang * np * .5)), .55);
      bool eg = rb || s.x < .46; float edge = eg ? 1. : sqrt(s.z), q3 = edge * (.30 + .70 * pe), r3 = (38. + kk * 30.) * bt * mix(.3, 1., op) * q3;
      float3 D3 = float3(cos(ang + 3.) * r3, sin(ang + 3.) * r3, 0.); D3.xy = rot(D3.xy, kk * .52 + t * .55 + (1. - op) * 2.5 * q3);
      D3.z = (1. - op) * q3 * 130. + (6. - kk) * 13. + q3 * q3 * 34. * (1. - .06 * kk); D3.yz = rot(D3.yz, mix(.95, .16, ee(1.6, 2.05, t)));
      float b3 = (eg ? .80 : .10 + .34 * pow(abs(cos(ang * np * 3.5)), 10.)) * (.75 + .35 * sin(t * 19. - kk * .8));
      b3 = b3 * .42 + 1.5 * (eg ? 1. : .4) * (exp(-sq((r3 - (t - 1.78) * 560.) / 16.)) * step(1.78, t) + exp(-sq((r3 - (t - 1.98) * 560.) / 16.)) * step(1.98, t));
      float en = ee(1.98, 2.45, t); D3.xy *= 1. + en * 1.5; D3.z += en * (6. - kk) * 22.;
      float o1 = ee(.98 + s.w * .04, 1.26 + s.w * .04, t), o2 = ee(1.40 + s.x * .08, 1.72 + s.x * .08, t);
      Spot o; o.at = mix(mix(D1, D2, o1), D3, o2); o.br = mix(mix(b1, b2, o1), b3, o2); o.J = ee(2.04 + kk * .02 + s.x * .06, 2.46 + kk * .02 + s.x * .08, t); o.mx = g1; o.spin = 5.; return o;
    }

    static Spot sparkler(float t, float4 s, float f, float i, float ang, float g1) {
      float fall = max(0., t - 1.12), br; float3 B = float3(0., -40. + fall * fall * 900., 0.), D;
      if (i < .14) { float r = 13. * sqrt(s.x); D = B + float3(cos(ang) * r, sin(ang) * r, 0.); br = .5; } // 火の玉
      else if (i < .22) { D = float3((s.y - .5) * 1.5, mix(-470., -54., s.x), 0.); br = .16 * (1. - ss(1.1, 1.2, t)); } // こより
      else { // 火花：1本ずつ、とび出して先で枝分かれする
        float n = floor(f * 70.), per = .16 + fract(n * .37) * .07, tt = t + fract(n * .618) * per, cyc = floor(tt / per), ph = fract(tt / per), rn = fract(sin(n * 91.7 + cyc * 37.3) * 4375.5), ro = fract(sin(n * 17.3 + cyc * 71.9) * 937.5);
        float a = rn * TAU, L = (50. + ro * 130.) * ss(.5, 1., t), w = s.x, hd = ss(0., .45, ph), a2 = a + (floor(s.y * 5.) - 2.) * .55; float2 dir = float2(cos(a), sin(a));
        float2 q = w < .55 ? dir * L * .62 * w / .55 : dir * L * .62 + float2(cos(a2), sin(a2)) * L * .38 * (w - .55) / .45; q.y += w * w * L * .16;
        D = B + float3(q, (ro - .5) * 80.); br = ss(0., .05, hd - w * .95) * (1. - ss(.5, 1., ph)) * (1.25 - .5 * w) * ss(.55, .75, t) * (1. - ss(1.10, 1.18, t));
      }
      float q = max(0., t - 1.30);
      if (t > 1.30) { float r = 1. - exp(-q * 5.), h = pow(s.z, 1.5); D = float3((s.y * 2. - 1.) * 230. * r * (.35 + .65 * (1. - h)), 385. - h * 720. * r + q * q * 260., (s.w - .5) * 200. * r); br = .30 + .5 * exp(-q * 9.); } // 落ちて、はねる
      Spot o; o.at = D; o.br = br; o.J = ee(1.34 + s.x * .12, 1.80 + s.x * .14, t); o.mx = g1; o.spin = 0.; return o;
    }

    static Spot compass(float t, float4 s, float f, float i, float ang, float g1) {
      float q = max(0., t - .50), sw = 2.5 * exp(-q * 4.6) * cos(q * 13.), br; float2 P;
      if (i < .34) { float r = 150. + (s.x - .5) * 5.; P = float2(cos(ang), sin(ang)) * r; br = .42; } // ふち
      else if (i < .60) { float n = floor(f * 72.), a = n / 72. * TAU, big = md(n, 18.) < .5 ? 1. : md(n, 6.) < .5 ? .5 : 0., r = 142. - s.x * (8. + 22. * big); P = float2(cos(a), sin(a)) * r + (s.zw - .5) * (1. + 2. * big); br = .3 + .5 * big; } // めもり
      else { float y = s.x * 2. - 1.; P = rot(float2((s.y * 2. - 1.) * 15. * (1. - abs(y)), y * 118.), sw); br = y < 0. ? .95 : .20; } // 針
      float3 D = float3(P, i < .60 ? 0. : 16.); D.yz = rot(D.yz, .62 * (1. - ee(.9, 1.25, t))); D.xy *= 1. + ee(1.1, 1.5, t) * .7;
      Spot o; o.at = D; o.br = br; o.J = ee(1.20 + s.x * .16, 1.68 + s.x * .18, t); o.mx = g1; o.spin = 3.; return o;
    }

    // xyz：まんなかからの場所（z は手前）、w：明るさ
    static float4 place(float t, int kind, float4 s, float2 k, float3 h, float3 g, float2 C, float2 I) {
      float3 A = float3(h.xy - C, 0.), G = float3(g.xy - C, 0.); float d = length(h.xy - I) / 1080., g1 = ee(d * .3 + s.w * .08, d * .3 + .62, t), ang = s.y * TAU;
      Spot o = kind == 1 ? record(t, s, k.x, k.y, ang, g1) : kind == 2 ? sparkler(t, s, k.x, k.y, ang, g1) : compass(t, s, k.x, k.y, ang, g1);
      float3 p = mix(A, o.at, o.mx); p.xy = rot(p.xy, (1. - o.mx) * o.mx * o.spin); p.z += sin(PI * o.mx) * (s.w - .3) * 220.;
      float b = mix(h.z * .75, o.br, ss(.5, 1., o.mx)), e = kind == 1 ? held(t) : t, more = kind == 1 ? MORE : 0.;
      p = mix(p, G, o.J); b = mix(b, g.z * .5, ss(.4, 1., o.J));
      return float4(p, b * ss(0., .05, e - d * .25) * (1. - ee(1.86 + more, 2.16 + more, e)));
    }
    static float dice(uint n) { n = (n ^ 61u) ^ (n >> 16); n *= 9u; n ^= n >> 4; n *= 0x27d4eb2du; n ^= n >> 15; return float(n >> 8) / 16777216.; }

    vertex Dot dotV(uint i [[vertex_id]], uint n [[instance_id]], constant float *u [[buffer(0)]], const device Ball *ball [[buffer(1)]], const device packed_float3 *from [[buffer(2)]], const device packed_float3 *goal [[buffer(3)]]) {
      const float F = 620.; float2 C = float2(210., u[6]), I = float2(u[4], u[5]), k = float2(float(n) / 15000., dice(n)); float T = u[2]; int kind = int(u[7] + .5); float4 s = ball[n].s;
      float3 h = float3(from[n]), g = float3(goal[n]); float4 was = place(max(0., T - .014), kind, s, k, h, g, C, I), now = place(T, kind, s, k, h, g, C, I);
      float z = min(now.z, F * .93), a = F / (F - z); float2 P = C + now.xy * a, d = P - (C + was.xy * F / (F - min(was.z, F * .93)));
      float l = length(d), L = l > 160. ? 0. : min(l, 70.); d = l > .01 ? d / l : float2(1., 0.);
      float blur = kind == 1 && z < 0. ? max(0., -z - 500.) / 2600. : max(0., abs(z) - 170.) / 170., r = (.46 + s.y * s.y * .62) * mix(1., a, .8) * (1. + blur);
      float2 e = float2(i == 1 || i == 4 || i == 5 ? 1. : -1., i == 2 || i == 3 || i == 5 ? 1. : -1.);
      float2 p = mix(P - d * L, P, e.x * .5 + .5) + d * e.x * r * 1.7 + float2(-d.y, d.x) * e.y * r * 1.7;
      float power = now.w * (.55 + .7 * s.z) / (1. + L / (r * 7.)) / (1. + blur * blur * 1.3); if (z > F * .9) power = 0.;
      Dot o; o.at = float4(p.x / 210. - 1., 1. - p.y / (u[3] * .5), 0., 1.); o.u = e; o.soft = clamp(blur * .6, 0., 1.);
      o.col = mix(float3(1., .95, .88), float3(.90, .94, 1.), ss(.25, .9, s.w)) * power * 1.5; return o;
    }
    fragment float4 dotF(Dot o [[stage_in]]) {
      float y = o.u.y * o.u.y, x = o.u.x * o.u.x, d = exp(-y * 3.) * (1. - x * x), b = (1. - smoothstep(.7, 1., x + y)) * .55;
      return float4(o.col * mix(d, b, o.soft), 0.);
    }
    """
}
