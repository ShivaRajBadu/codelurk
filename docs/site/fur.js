// Draws the creature: one WebGL2 canvas that lies over the page and is see-through where there is nothing.
//
// How the hair works
//   Each hair is a ribbon along a curve from a root to a tip. The roots sit on the skin (a body made by skin(), or capsules for
//   fingers, arms and ears). Every frame a first pass ("sim", transform feedback) moves all roots with the pose, and lets every tip
//   swing behind on its own spring, pushed by air and by the pointer. A second pass draws the hairs into a shadow map as the lamp
//   sees them, a third draws them for the viewer. Hairs are in random order, so drawing fewer of them thins the coat evenly.
// How it can stand behind the headline
//   The headline is real text under the canvas. Its letters are also drawn here, but only into the depth buffer ("matte"). What is
//   behind them isn't drawn, so the page's own sharp text shows through the hole. Fingers, tongue and letters are in front of it.
// Units: the creature's head reaches about 1 to each side. x right, y up, z to the viewer. lurk.js makes the numbers (see pose()).
(() => {
'use strict'
const TAU = Math.PI * 2, clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), smooth = (a, b, x) => { x = clamp((x - a) / (b - a)); return x * x * (3 - 2 * x) }, mix = (a, b, t) => a + (b - a) * t
const len = v => Math.hypot(v[0], v[1], v[2]), norm = v => { const l = len(v) || 1; return [v[0] / l, v[1] / l, v[2] / l] }, dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
const random = seed => () => { seed = seed + 0x6D2B79F5 | 0; let t = Math.imul(seed ^ seed >>> 15, 1 | seed); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296 }

// ---------------------------------------------------------------- the shape
const EYE = { x: .365, y: .30, z: .74, r: .325 }, MOUTH = { y: -.33, w: .36, curve: .07 }, CAPS = 14, LETTERS = 12, BITS = 24
// Capsules: 0-3 fingers, 4 back of the hand, 5 arm (left), 6-11 the same on the right, 12 and 13 ears

// The skin: from a direction to a point. A dome above the middle, a sack below it.
function skin(x, y, z) {
  let p
  if (y >= 0) p = [x * 1.04, y, z * .92]
  else { const q = Math.sqrt(1 - y * y) || 1e-6, w = q ** .35 * (1 + .15 * smooth(0, 1, -y)) / q; p = [x * w * 1.04, y * 1.7, z * w * .92] }
  p[0] *= 1 + .07 * Math.exp(-((Math.abs(p[0]) - .8) ** 2 * 5 + (p[1] + .12) ** 2 * 7))      // cheeks
  return p
}
function skinNormal(d) {
  const a = norm(Math.abs(d[1]) < .9 ? cross(d, [0, 1, 0]) : cross(d, [1, 0, 0])), b = cross(d, a), e = .004, p = skin(...d)
  const s = v => { const q = skin(...norm([d[0] + v[0] * e, d[1] + v[1] * e, d[2] + v[2] * e])); return [q[0] - p[0], q[1] - p[1], q[2] - p[2]] }
  const n = norm(cross(s(a), s(b))); return dot(n, d) < 0 ? [-n[0], -n[1], -n[2]] : n
}
// The way it is combed: down, up on the crown, and away from the eyes and the mouth, like the face of an owl.
function comb(p, n) {
  const top = smooth(.5, 1, p[1]); let f = [mix(p[0] * .55, p[0] * 1.9 + .2, top), mix(-1, .35, top), mix(.1, .3, top)]
  if (p[2] > 0) {
    for (const s of [-1, 1]) { const x = p[0] - s * EYE.x, y = p[1] - EYE.y, l = Math.hypot(x, y) || 1, w = (1 - smooth(.3, .78, l)) * 3.2; f[0] += x / l * w; f[1] += y / l * w }
    const x = p[0] * .6, y = p[1] - MOUTH.y, l = Math.hypot(x, y) || 1, w = (1 - smooth(.05, .5, l)) * 2.6; f[0] += x / l * w; f[1] += y / l * w * .9
  }
  const k = dot(f, n); return norm([f[0] - n[0] * k, f[1] - n[1] * k, f[2] - n[2] * k])
}
const toEye = p => Math.min(Math.hypot(p[0] - EYE.x, p[1] - EYE.y), Math.hypot(p[0] + EYE.x, p[1] - EYE.y)), toMouth = p => Math.hypot(Math.max(0, Math.abs(p[0]) - MOUTH.w * .8), p[1] - MOUTH.y)
const toLip = p => Math.abs(p[0]) < MOUTH.w ? Math.abs(p[1] - MOUTH.y - MOUTH.curve * (p[0] * p[0] / MOUTH.w ** 2 - .35)) : 1

// Grows all hairs, a slice at a time so that nothing stutters. 32 bytes of numbers and 12 of small ones each.
function* grow(count, out) {
  const rnd = random(11), R = (a, b) => a + (b - a) * rnd(), floats = out.floats = new Float32Array(count * 8), bytes = out.bytes = new Int8Array(count * 4), colours = out.colours = new Uint8Array(count * 8)
  const put = (i, x, y, z, part, rest, length, n, width, shade, tip, curl, dark, pale, warm, blush) => {
    const o = i * 8, v = [width, shade, tip, curl, dark, pale, warm, blush]
    floats[o] = x; floats[o + 1] = y; floats[o + 2] = z; floats[o + 3] = part; floats[o + 4] = rest[0]; floats[o + 5] = rest[1]; floats[o + 6] = rest[2]; floats[o + 7] = length
    bytes[i * 4] = n[0] * 127; bytes[i * 4 + 1] = n[1] * 127; bytes[i * 4 + 2] = n[2] * 127; bytes[i * 4 + 3] = rnd() * 127
    for (let k = 0; k < 8; k++) colours[o + k] = clamp(v[k]) * 255
  }
  // Hairs come in locks, and locks in tufts: the tips lean towards the middle of theirs. A third of the locks is for the face.
  const around = face => { for (;;) { const y = face ? R(-.5, .75) : R(-.84, 1), a = R(-1, 1) * (face ? .85 : 2), q = Math.sqrt(1 - y * y), d = [Math.sin(a) * q, y, Math.cos(a) * q], p = skin(...d); if ((y > -.45 || rnd() < .5) && !(p[2] > 0 && toEye(p) < EYE.r * .96) && (!face || toEye(p) < .55 || toMouth(p) < .4)) return [d, p] } }
  const tufts = Array.from({ length: 420 }, () => ({ p: around()[1], l: R(.82, 1.22), x: R(-.16, .16), y: R(-.16, .16) })), locks = []
  for (let i = 0; i < 4200; i++) {
    const [d, p] = around(i % 3 === 0), n = skinNormal(d), e = toEye(p), m = toMouth(p), f = comb(p, n), top = smooth(.5, 1, p[1]), front = p[2] > 0
    let tuft, far = 9; for (const t of tufts) { const q = (t.p[0] - p[0]) ** 2 + (t.p[1] - p[1]) ** 2 + (t.p[2] - p[2]) ** 2; if (q < far) { far = q; tuft = t } }
    const l = mix(.31, .34, top) * tuft.l * R(.86, 1.14) * (front ? mix(.30, 1, smooth(.33, .8, e)) * mix(.34, 1, smooth(.02, .4, m)) : 1) * (1 + .22 * smooth(.5, 1, Math.abs(p[0])))
    const lay = mix(.6, .46, top) + R(-.08, .08), dir = norm([n[0] * (1 - lay) + f[0] * lay + tuft.x + R(-.08, .08), n[1] * (1 - lay) + f[1] * lay + tuft.y + R(-.08, .08), n[2] * (1 - lay) + f[2] * lay + R(-.08, .08)])
    const own = [p[0] + dir[0] * l, p[1] + dir[1] * l - l * .22, p[2] + dir[2] * l], to = .3 * smooth(.03, .2, l) * smooth(.02, .0, far)
    locks.push({ d, l, lay, shade: R(-1, 1), tip: own.map((v, k) => mix(v, tuft.p[k] + dir[k] * l * 1.25, to)) })
    if (i % 300 === 299) yield
  }
  for (let i = 0; i < count; i++) {
    if (i % 1500 === 1499) yield
    if (i % 25 < 7) {                                                     // hands, arms and ears
      const k = rnd(), ear = k < .22, part = ear ? 12 + (rnd() < .5 ? 0 : 1) : (rnd() < .5 ? 0 : 6) + (k < .62 ? Math.floor(rnd() * 4) : k < .74 ? 4 : 5), finger = !ear && part % 6 < 4, palm = !ear && part % 6 === 4
      const arm = !ear && part % 6 === 5, cap = rnd() < (finger ? .46 : .2), a = R(0, TAU), b = cap ? Math.asin(rnd()) * (rnd() < (ear ? .08 : finger ? .25 : .5) ? -1 : 1) : 0, t = cap ? (b < 0 ? 0 : 1) : rnd(), n = [Math.cos(a) * Math.cos(b), Math.sin(b), Math.sin(a) * Math.cos(b)]
      const under = rnd() < .5, l = (ear ? mix(.11, .22, t * t) * R(.7, 1.25) : finger ? .040 * R(.6, 1.2) * (b > 0 ? 1 - .5 * n[1] : 1) : palm ? .075 * R(.6, 1.2) : .21 * R(.6, 1.25) * mix(.42, 1, smooth(.0, .4, t))) * (under ? .6 : 1), lay = ear ? .74 : finger ? .78 : arm ? .70 : .80, j = finger ? .09 : .1, f = palm ? [-.8, 0, .3] : part % 6 === 5 && !ear ? [0, -1, 0] : [0, 1, 0]
      const dir = norm([n[0] * (1 - lay) + f[0] * lay + R(-j, j), n[1] * (1 - lay) + f[1] * lay + R(-j, j), n[2] * (1 - lay) + f[2] * lay + R(-j, j)])
      put(i, t, 0, 0, part + 1, [dir[0] * l, dir[1] * l, dir[2] * l], l, n, finger ? .10 : palm ? .14 : arm ? .36 : .34, (arm ? .68 : .5) + R(-.1, .1), under ? .2 : R(.4, .9), rnd(), ear ? .3 + .6 * smooth(.55, 1, t) : finger ? .45 : arm ? .1 : .3, 0, ear && n[2] > .2 ? .5 * smooth(.9, .3, t) : 0, 0)
      continue
    }
    let c, d, p
    for (let k = 0; k < 5; k++) {
      c = locks[(i * 7919 + k * 1237) % locks.length]; const r = Math.sqrt(rnd()) * mix(.045, .066, smooth(.08, .25, c.l)), a = R(0, TAU), s = norm(Math.abs(c.d[1]) < .9 ? cross(c.d, [0, 1, 0]) : cross(c.d, [1, 0, 0])), u = cross(c.d, s), ca = Math.cos(a) * r, sa = Math.sin(a) * r
      d = norm([c.d[0] + s[0] * ca + u[0] * sa, c.d[1] + s[1] * ca + u[1] * sa, c.d[2] + s[2] * ca + u[2] * sa]); p = skin(...d); if (p[2] < 0 || toEye(p) > EYE.r * 1.035) break
    }
    const n = skinNormal(d), front = p[2] > 0, f = comb(p, n)
    const kind = rnd(), under = kind < .38, fly = kind > .975; let l = c.l * R(.8, 1.14) * (under ? .5 : fly ? 1.28 : 1); if (front) l *= mix(.3, 1, smooth(.015, .11, toLip(p)))
    const j = fly ? .45 : .07, dir = norm([n[0] * (1 - c.lay) + f[0] * c.lay + R(-j, j), n[1] * (1 - c.lay) + f[1] * c.lay + R(-j, j), n[2] * (1 - c.lay) + f[2] * c.lay + R(-j, j)]), hold = under ? .2 : fly ? 0 : R(.55, .9)
    let rest = [mix(dir[0] * l, c.tip[0] - p[0], hold), mix(dir[1] * l - l * .22, c.tip[1] - p[1], hold), mix(dir[2] * l, c.tip[2] - p[2], hold)]; const L = len(rest); if (L > l) rest = rest.map(v => v * l / L)
    // The markings: a bandit's mask around the eyes, a pale snout, pale brows, and cheeks that can blush.
    const ax = Math.abs(p[0]), mask = front ? smooth(.66, .4, Math.hypot((ax - .43) * .82, (p[1] - .24 + (ax - .36) * .3) * 1.12)) : 0, snout = front ? smooth(.52, .26, Math.hypot(p[0] * .85, (p[1] - MOUTH.y) * 1.25)) : 0
    const brow = front ? Math.exp(-((ax - .34) ** 2 * 16 + (p[1] - .80) ** 2 * 70)) : 0, cheek = front ? Math.exp(-((ax - .44) ** 2 * 40 + (p[1] + .15) ** 2 * 75)) : 0
    put(i, p[0], p[1], p[2], 0, rest, l, n, (under ? .5 : fly ? .2 : .4) * (.55 + .45 * smooth(.04, .22, l)) + R(-.06, .06), .5 + c.shade * .13 + R(-.08, .08), under ? .25 : fly ? 1 : R(.5, 1), rnd(), mask * .95 - snout, Math.max(snout, brow * .8), 0, cheek)
  }
}

// ---------------------------------------------------------------- shaders
const COMMON = `#version 300 es
precision highp float; precision highp int; precision highp sampler2D;
#define sat(x) clamp(x,0.,1.)
uniform vec4 uCam,uPx;                // eye x, y, distance, and the plane that never moves on screen (the headline) | scale x, y, depth
vec4 proj(vec3 p){float w=uCam.z-p.z;return vec4((uCam.xy*w+(p.xy-uCam.xy)*(uCam.z-uCam.w))*uPx.xy,uPx.z*w+uPx.w,w);}
vec3 look(vec3 p){return normalize(vec3(uCam.xy,uCam.z)-p);}
float hash(vec2 p){return fract(52.9829189*fract(dot(p,vec2(.06711056,.00583715))));}
float h2(vec2 p){p=fract(p*vec2(123.34,456.21));p+=dot(p,p+45.32);return fract(p.x*p.y);}
float noise(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);vec2 e=vec2(1,0);return mix(mix(h2(i),h2(i+e),f.x),mix(h2(i+e.yx),h2(i+e.xx),f.x),f.y);}
`
const LIP = `
uniform vec4 uM0;                     // the mouth: open, width, curve, y
float lip(float x){return uM0.w+uM0.z*(x*x/(uM0.y*uM0.y)-.35);}
float gape(float x){float q=1.-x*x/(uM0.y*uM0.y);return q>0.?uM0.x*sqrt(q):0.;}
`
const PLACE = LIP + `
uniform vec4 uB0,uB1,uB2,uM1;         // x y z roll | yaw pitch stretch breath | fat, and a dent: x y depth | left cheek, right cheek, gulp y, gulp
uniform vec4 uCA[${CAPS}],uCB[${CAPS}],uEar[2]; // limbs from A to B with their radius | what the ears bend over
mat3 rx(float a){float s=sin(a),c=cos(a);return mat3(1,0,0,0,c,s,0,-s,c);} mat3 ry(float a){float s=sin(a),c=cos(a);return mat3(c,0,-s,0,1,0,s,0,c);} mat3 rz(float a){float s=sin(a),c=cos(a);return mat3(c,s,0,-s,c,0,0,0,1);}
vec3 bodyAt(vec3 p,vec3 n,out mat3 M){
  if(p.z>0.){float v=p.y-lip(p.x),h=gape(p.x);p.y+=v>0.?h*.4*exp(-v*3.5):-h*exp(v*2.2);
    vec3 c=vec3(.6,-.16,.66),a=p-c,b=p-c*vec3(-1,1,1);p+=n*(uM1.y*exp(-dot(a,a)*9.)+uM1.x*exp(-dot(b,b)*9.));
    vec2 k=p.xy-uB2.yz;p-=n*uB2.w*exp(-dot(k,k)*9.);}
  p+=n*uM1.w*exp(-pow(p.y-uM1.z,2.)*30.);
  p.xz*=(1.+uB1.w*mix(.012,.035,smoothstep(.5,-.7,p.y)))*(1.+uB2.x*smoothstep(.75,-.4,p.y));
  float k=smoothstep(-1.25,.15,p.y);p.y=(p.y+1.3)*uB1.z-1.3;p.xz/=sqrt(uB1.z);
  M=rz(uB0.w*k)*ry(uB1.x*k)*rx(uB1.y*k);vec3 o=vec3(0,-.9,0);return M*(p-o)+o+uB0.xyz;}
void capAt(int i,float t,vec3 d,out vec3 P,out mat3 M){vec4 a=uCA[i],b=uCB[i];vec3 x=b.xyz-a.xyz,c=mix(a.xyz,b.xyz,t);float r=mix(a.w,b.w,t);
  if(i>=12){vec3 e=uEar[i-12].xyz;c=mix(mix(a.xyz,e,t),mix(e,b.xyz,t),t);x=mix(e-a.xyz,b.xyz-e,t);r*=1.+1.1*sin(3.1*min(t,.97));d.z*=.5;}
  x/=max(length(x),1e-4);vec3 f=vec3(0,.2,1),w=normalize(f-x*dot(f,x)),u=cross(x,w);M=mat3(u,x,w);P=c+M*d*r;}
`
// The soft pads of a paw: 1 where they are. q runs around a limb and along it.
const PAD = `
uniform vec2 uPalm; // how far the left and the right hand show their inner side
float padAt(int i,vec2 q,float grow){if(i>11||i%6==5)return 0.;float a=q.x*6.28318,x=sin(a);return (i<6?uPalm.x:uPalm.y)*step(0.,cos(a))*(i%6<4?smoothstep(1.,.72,length(vec2(x*1.16,(q.y-.72)*4.2))/grow):smoothstep(1.,.8,length(vec2(x*1.02,(q.y-.5)*2.5))/grow));}
`
const LIGHT = `
uniform vec4 uKey,uSide,uTone;        // the lamp: where, how bright | red, green, sky, blush | exposure, fade from, fade to, eye shine
uniform mat4 uSun; uniform sampler2D uShade; uniform float uSoft; uniform vec3 uFur[5]; // colours: root, middle, tip, mask, snout
const vec3 WARM=vec3(1.,.74,.46),SKY=vec3(.36,.52,.85),RED=vec3(1.,.13,.1),GREEN=vec3(.08,.8,.16);
const vec3 DR=normalize(vec3(-.95,.02,-.38)),DG=normalize(vec3(.95,-.02,-.38));
vec3 film(vec3 c){c*=uTone.x;c=(c*(2.51*c+.03))/(c*(2.43*c+.59)+.14);return pow(sat(c),vec3(1./2.2));}
float lit(vec3 p,float thick,float seed){vec3 q=(uSun*vec4(p,1)).xyz*.5+.5;float s=0.,a=seed*6.283;vec2 d=vec2(cos(a),sin(a))*uSoft;
  for(int i=0;i<2;i++){float z=textureLod(uShade,q.xy+d,0.).r;s+=exp(-max(0.,(q.z-z)*6.-.012)*thick);d=vec2(-d.y,d.x)*1.25;}return s*.5;}
`
const SIM_VS = COMMON + PLACE + PAD + `
layout(location=0) in vec4 aRoot; layout(location=1) in vec4 aRest; layout(location=2) in vec4 aNrm;
layout(location=5) in vec3 sTip; layout(location=6) in vec3 sVel; layout(location=7) in vec3 sComb;
uniform vec4 uT,uHand,uHand2,uFluff,uPush[2]; // time, step, air, reset | the pointer on the fur: now, size | and before, strength | puff, shiver, and the wind when the page moves | hands that push hair aside
out vec3 oRoot,oTip,oVel,oComb,oNrm;
void main(){
  vec3 P;mat3 M;int part=int(aRoot.w+.5);
  if(part==0)P=bodyAt(aRoot.xyz,aNrm.xyz,M);else capAt(part-1,aRoot.x,aNrm.xyz,P,M);
  vec3 N=normalize(M*aNrm.xyz),r=M*aRest.xyz;float L=aRest.w,dt=uT.y,seed=aNrm.w,soft=smoothstep(.04,.3,L);
  if(part==0)r=mix(r,N*L*1.15,uFluff.x*(.35+.4*seed));
  // stroking: hairs lie down along the way of the hand, and get up again slowly
  vec3 cmb=sComb*exp(-dt*mix(.9,.42,soft)),mid=P+r*.6;
  vec3 ab=uHand.xyz-uHand2.xyz;float h=sat(dot(mid-uHand2.xyz,ab)/max(dot(ab,ab),1e-6));vec3 away=mid-(uHand2.xyz+ab*h);float d=length(away),w=uHand2.w*(1.-smoothstep(uHand.w*.25,uHand.w,d));
  away-=N*dot(away,N);cmb+=w*(ab*7.+normalize(away+1e-5)*dt*20.);float cl=length(cmb);if(cl>1.5)cmb*=1.5/cl;
  vec3 g=r/L+cmb;g-=N*dot(g,N)*min(.75,w*.9+length(cmb)*.35);
  float q=uT.x;vec3 air=vec3(sin(P.y*3.1+q*1.3)+.6*sin(P.y*8.3-q*2.3+P.x*5.),.5*sin(P.x*4.+q*1.7)+.4*sin(P.x*11.-q*3.1),.7*sin(P.x*3.3-q*1.1+P.y*2.));
  g+=(air*uT.z+vec3(uFluff.zw,0.)*.55)*soft+vec3(sin(q*61.+seed*40.),cos(q*57.+seed*70.),0.)*uFluff.y;
  vec3 to=P+normalize(g)*L*(1.+.16*uFluff.x);
  float k=mix(420.,130.,soft)*(.7+.6*seed),c=2.*sqrt(k)*mix(.5,.3,soft);vec3 tip=sTip,vel=sVel;
  if(uT.w>.5){tip=to;vel=vec3(0);cmb=vec3(0);}else{vel+=(k*(to-tip)-c*vel)*dt;tip+=vel*dt;}
  if(part==0||part>12)for(int i=0;i<2;i++){vec3 a=tip-uPush[i].xyz;float l=length(a);if(l<uPush[i].w)tip+=a/max(l,1e-4)*(uPush[i].w-l);}
  vec3 a=tip-P;float n=dot(a,N);if(n<L*.06)a+=N*(L*.06-n);float l=length(a);a*=clamp(l,L*.55,L*1.08)/max(l,1e-4);
  if(part>0&&part<13)a*=(1.-((part-1)%6==4?.55*(part<7?uPalm.x:uPalm.y)*smoothstep(-.4,.2,aNrm.z):0.))*(1.-.93*smoothstep(.0,.3,padAt(part-1,vec2(atan(aNrm.x,aNrm.z)/6.28318,(aNrm.y<-.01?asin(aNrm.y)/1.5708*.3+.3:aNrm.y>.01?.7+asin(aNrm.y)/1.5708*.3:.3+.4*aRoot.x)),1.16)));
  oRoot=P;oTip=P+a;oVel=vel;oComb=cmb;oNrm=N;gl_Position=vec4(0);gl_PointSize=1.;
}`
const NOTHING_FS = `#version 300 es
precision mediump float; void main(){}`
const hairVS = (segments, shadow) => COMMON + LIGHT + LIP + `
layout(location=0) in vec4 aRoot; layout(location=1) in vec4 aRest; layout(location=2) in vec4 aNrm; layout(location=3) in vec4 aCol; layout(location=4) in vec4 aTint;
layout(location=5) in vec3 sTip; layout(location=8) in vec3 sNrm; layout(location=9) in vec3 sRoot;
uniform vec4 uHair; uniform vec3 uDirs; // width, pixels for one unit, extra width when there are fewer hairs | towards the lamp
out vec3 vC; out vec2 vU;
void main(){
  float t=float(gl_VertexID>>1)/${segments}.,s=float(gl_VertexID&1)*2.-1.,L=min(aRest.w,length(sTip-sRoot)*1.2),seed=aNrm.w;int part=int(aRoot.w+.5);
` + (shadow ? '' : `
  if(dot(sNrm,look(sRoot))<-.45||(part==0&&sRoot.y<uTone.z)){vC=vec3(0);vU=vec2(0);gl_Position=vec4(2,2,2,1);return;}`) + `
  vec3 a=sRoot,c=sTip,b=a+sNrm*L*.34+(c-a)*.3,P=mix(mix(a,b,t),mix(b,c,t),t),T=normalize(mix(b-a,c-b,t)+1e-5);
  vec3 side=normalize(cross(T,sNrm)+1e-4);P+=side*sin(t*5.+seed*50.)*L*.045*t;
  float width=uHair.x*(.35+aCol.x*1.3)*(1.-t*t*.78)*uHair.z;
` + (shadow ? `
  vec3 S=normalize(cross(T,uDirs)+1e-5);P+=S*s*width*2.;gl_Position=uSun*vec4(P,1);vC=vec3(0);vU=vec2(0);}`
: `
  vec3 V=look(P),S=normalize(cross(T,V)+1e-5);float px=uHair.y*uCam.z/(uCam.z-P.z);
  if(part==0&&P.y<uTone.y+.3)P.z=min(P.z,uCam.w-.01);gl_Position=proj(P+S*s*max(width,.56/px));
  // colour
  float tip=aCol.z,shade=.35+1.3*aCol.y,lips=1.;
  vec3 C=mix(mix(uFur[0],uFur[1],smoothstep(0.,.6,t)),uFur[2],smoothstep(.4,1.,t)*tip)*shade;
  C=mix(C,mix(uFur[0]*.5,uFur[3],t)*shade,aTint.x);C=mix(C,mix(uFur[1],uFur[4],smoothstep(0.,.7,t))*shade,aTint.y);
  C=mix(C,mix(vec3(.1,.03,.03),vec3(.5,.2,.17),t)*shade,aTint.z);C=mix(C,C*.5+vec3(.92,.33,.34)*(.1+t*.75),aTint.w*uSide.w*.72);
  if(part>0&&part<13&&(part-1)%6<4)C*=mix(1.15,.16,smoothstep(.45,.95,abs(aNrm.x)));
  if(part==0&&aRoot.z>0.){float m=abs(aRoot.y-lip(aRoot.x)),in1=smoothstep(1.08,.8,abs(aRoot.x)/uM0.y);lips=1.-in1*.93*smoothstep(.07,.02,m);C*=lips;}
  // light: the lamp (two gleams, one white and one in the colour of the hair), the sky, and the two rims
  vec3 N=normalize(sNrm+T*t*.5),K=normalize(uKey.xyz-P);
  float nl=dot(N,K),tk=dot(T,K),gl=sqrt(max(0.,1.-tk*tk)),sh=lit(P+sNrm*.01,mix(11.,7.,t),seed),front=sat(nl*.85+.18);
  vec3 H=normalize(K+V);float th=dot(T,H)+(seed-.5)*.3,g1=pow(max(0.,1.-(th-.06)*(th-.06)),80.),g2=pow(max(0.,1.-(th+.1)*(th+.1)),14.),root=mix(part==0?.2:.5,1.,smoothstep(0.,.7,t));
  vec3 O=WARM*uKey.w*sh*root*front*(C*mix(.6,1.,gl)+(vec3(.03)+C*.3)*g1+C*g2*.55);
  O+=C*SKY*uSide.z*(.3+.7*sat(N.y*.5+.6))*root;
  float e=1.-sat(dot(N,V)),back=mix(.1,1.,t)*e*e*e*e*1.5*smoothstep(.85,.1,sNrm.y);
  O+=(C*1.7+.07)*back*(RED*smoothstep(.0,.75,dot(N,DR))*uSide.x+GREEN*smoothstep(.0,.75,dot(N,DG))*uSide.y);
  float fade=part==0||part==6||part==12||part>12?smoothstep(uTone.z,uTone.y,P.y):1.;
  vC=film(O*fade*lips);vU=vec2(s,smoothstep(0.,.12,fade));}`)
const HAIR_FS = COMMON + `
in vec3 vC; in vec2 vU; out vec4 o;
void main(){o=vec4(vC*(1.-vU.x*vU.x*.35),1)*vU.y;}`

// Everything that isn't hair, out of one grid of points that is bent into shape by surf().
const solidVS = shadow => COMMON + PLACE + PAD + (shadow ? 'uniform mat4 uSun;' : LIGHT) + `
layout(location=0) in vec3 aP; layout(location=2) in vec3 aN;
uniform int uKind; uniform vec4 uEye[2],uLid[2],uTongue[4],uTooth[2],uLamp,uCable; uniform mat3 uHead; uniform float uArch;
out vec3 vP,vN,vL; out float vS; out vec2 vQ; flat out int vI;
const float PI=3.14159265;
vec3 ball(vec2 q){float a=q.x*2.*PI,b=(q.y-.5)*PI;return vec3(sin(a)*cos(b),sin(b),cos(a)*cos(b));}
vec3 surf(vec2 q){int i=gl_InstanceID;vec3 P;mat3 M;
  if(uKind==1){float v=q.y,b=v<.3?(v/.3-1.)*PI*.5:v>.7?(v-.7)/.3*PI*.5:0.,a=q.x*2.*PI;vec3 d=vec3(sin(a)*cos(b),sin(b),cos(a)*cos(b));capAt(i,sat((v-.3)/.4),d,P,M);return P+M*d*padAt(i,q,1.)*(i%6==4?.02:.014);}
  if(uKind==2)return uEye[i].xyz+uHead*ball(q)*uEye[i].w;
  if(uKind==3){int e=i>>1;float s=(i&1)==0?1.:-1.,a=(q.x-.5)*3.7,in1=sin(a)*(e==0?1.:-1.),h=(s>0.?uLid[e].x+uLid[e].z*in1:uLid[e].y+uLid[e].w*in1)+uArch*(cos(a)-.6),l=asin(clamp(h,-.97,.97)),r=uEye[e].w*mix(1.,.9,smoothstep(.74,.95,h*s)),k=.05*r;
    float v=q.y;vec3 R=vec3(sin(a)*cos(l),sin(l),cos(a)*cos(l)),U=vec3(-sin(a)*sin(l),cos(l),-cos(a)*sin(l))*s;vec3 p;
    if(v<.4){float f=PI*(1.+v/.4);p=R*(r*1.01+k)+k*(cos(f)*R+sin(f)*U);}else{float m=mix(l,s*2.,(v-.4)/.6);p=vec3(sin(a)*cos(m),sin(m),cos(a)*cos(m))*(r*1.01+2.*k);}
    return uEye[e].xyz+uHead*p;}
  if(uKind==4){vec3 d=ball(q);d=sign(d)*pow(abs(d),vec3(.75));d.x*=1.-.22*d.y;vec4 t=uTooth[i];return t.xyz+uHead*(d*t.w*vec3(.72,1.25,.6));}
  if(uKind==6){float t=q.y,f=1.-t,a=q.x*2.*PI;vec3 p=uTongue[0].xyz*f*f*f+uTongue[1].xyz*3.*f*f*t+uTongue[2].xyz*3.*f*t*t+uTongue[3].xyz*t*t*t,
      T=normalize(3.*(f*f*(uTongue[1].xyz-uTongue[0].xyz)+2.*f*t*(uTongue[2].xyz-uTongue[1].xyz)+t*t*(uTongue[3].xyz-uTongue[2].xyz))+1e-5),B=normalize(cross(T,vec3(.01,.02,1))),W=cross(B,T);
    float r=mix(uTongue[0].w,uTongue[1].w,smoothstep(0.,.6,t));r=mix(r,uTongue[3].w,smoothstep(.72,.93,t));r*=sqrt(sat(1.-pow(sat((t-.9)/.1),2.)));return p+(B*sin(a)*1.15+W*cos(a)*.75)*r;}
  if(uKind==7){float v=q.y,H=uCable.x,a=q.x*2.*PI;vec2 p;
    if(v<.15)p=vec2(.007,-v/.15*H);else if(v<.28){float s=(v-.15)/.13;p=vec2(mix(.02,.055,smoothstep(0.,.3,s)),-H-s*.11);}
    else{bool in1=v>.64;float s=in1?(1.-v)/.36:(v-.28)/.36;p=vec2(.055+.375*pow(sin(s*PI*.5),1.15),-H-.11-.25*(1.-cos(s*PI*.5)));if(in1)p.x-=.012;}
    return uLamp.xyz+rz(uLamp.w)*vec3(p.x*sin(a),p.y,p.x*cos(a))*vec3(uCable.y,1,uCable.y);}
  if(uKind==8)return uLamp.xyz+rz(uLamp.w)*(vec3(0,-uCable.x-.27,0)+ball(q)*.085*uCable.y);
  if(uKind==9){int c=i<4?i:i+2;vec4 a=uCA[c],b=uCB[c];vec3 x=normalize(b.xyz-a.xyz),f=vec3(0,.2,1),w=normalize(f-x*dot(f,x)),d=ball(q);d.xz*=1.-.22*sat(d.y);return b.xyz+mat3(cross(x,w),x,w)*((d*vec3(.42,.58,.42)+vec3(0,1.06,.10-.12*d.y))*b.w);}
  return vec3(0);}
void main(){vI=gl_InstanceID;vec2 q=aP.xy;vQ=q;vL=aP;vS=1.;
  if(uKind==0){mat3 M;vP=bodyAt(aP*.985,aN,M);vN=M*aN;${shadow ? '' : 'vS=lit(vP+vN*.03,14.,.3);'}}
  else{q.y=clamp(q.y,.002,.998);float e=.0015;vP=surf(q);vN=normalize(cross(surf(q+vec2(0,e))-surf(q-vec2(0,e)),surf(q+vec2(e,0))-surf(q-vec2(e,0)))+1e-9);}
  gl_Position=${shadow ? 'uSun*vec4(vP,1)' : 'proj(vP)'};}`
const SOLID_FS = COMMON + LIGHT + LIP + PAD + `
uniform int uKind; uniform vec4 uEye[2],uLid[2],uGaze[2],uWin,uB0; uniform mat3 uHead; uniform float uBulb,uTime,uStretch;
in vec3 vP,vN,vL; in float vS; in vec2 vQ; flat in int vI; out vec4 o;
float soft(vec3 p,vec3 n){float s=0.,a=hash(gl_FragCoord.xy)*6.283;vec3 q=(uSun*vec4(p+n*.02,1)).xyz*.5+.5;for(int i=0;i<8;i++){float r=sqrt((float(i)+.5)/8.)*uSoft*4.;a+=2.4;s+=exp(-max(0.,(q.z-textureLod(uShade,q.xy+vec2(cos(a),sin(a))*r,0.).r)*6.-.02)*30.);}return s/8.;}
vec2 hit(vec3 p,vec3 d,vec3 c,vec3 r){p=(p-c)/r;d/=r;float a=dot(d,d),b=dot(p,d),k=b*b-a*(dot(p,p)-1.);return k<0.?vec2(1e9,-1.):vec2(-b-sqrt(k),-b+sqrt(k))/a;}
void main(){
  vec3 V=look(vP),N=normalize(vN);if(dot(N,V)<0.)N=-N;vec3 K=normalize(uKey.xyz-vP),O=vec3(0),R=reflect(-V,N);float nl=dot(N,K),alpha=1.;
  float sky=.35+.65*sat(N.y*.5+.5);vec3 rims=RED*smoothstep(.0,.9,dot(N,DR))*uSide.x+GREEN*smoothstep(.0,.9,dot(N,DG))*uSide.y;
  if(uKind==0){
    float ax=abs(vL.x),mask=smoothstep(.66,.4,length(vec2((ax-.43)*.82,(vL.y-.24+(ax-.36)*.3)*1.12))),snout=smoothstep(.52,.26,length(vec2(vL.x*.85,(vL.y-uM0.w)*1.25)));
    vec3 C=mix(mix(uFur[1]*.3,uFur[3]*.3,mask),uFur[4]*.085,vL.z>0.?snout:0.);float rim=vL.z>0.?smoothstep(.11,.03,abs(vL.y-lip(vL.x)))*smoothstep(1.12,.9,abs(vL.x)/uM0.y):0.;C=mix(C,vec3(.022,.010,.011),rim);O=WARM*uKey.w*.05*rim*vS*pow(sat(dot(R,K)),12.)+C*(WARM*uKey.w*sat(nl*.7+.3)*.5*vS+SKY*uSide.z*sky);
    // The mouth: where the lips are apart, look into a cave behind the skin.
    float h=gape(vL.x);
    if(vL.z>0.&&h>.001){vec3 o9=vec3(0,-.9,0),q=transpose(uHead)*(vP-uB0.xyz-o9)+o9,d=transpose(uHead)*(-V);float m=lip(vL.x),y=(q.y+1.3)/uStretch-1.3;
      float in1=min(smoothstep(h*.4,h*.4-.02,y-m),smoothstep(-h,-h+.02,y-m));
      if(in1>0.){float yc=uM0.w-h*.3,w=uM0.y,H=uM0.x;vec2 far=hit(q,d,vec3(0,yc,.55),vec3(w*1.05,H*.85+.02,.5));vec3 Q=q+d*max(far.y,0.);float deep=sat((.95-Q.z)/.75),glow=uKey.w*(.25+.75*smoothstep(H*.6,-H,Q.y-yc));
        vec3 I=mix(vec3(.30,.035,.04),vec3(.012,.001,.002),smoothstep(.0,.75,deep))*(WARM*glow*.5+uTone.w*.05+SKY*uSide.z*.3);
        vec3 c=vec3(0,uM0.w-H*.98,.60),r=vec3(w*.66,H*.42+.01,.34);vec2 t=hit(q,d,c,r);if(t.x<1e8&&t.y>0.){vec3 T=q+d*max(t.x,0.),n=normalize((T-c)/(r*r));vec3 k=transpose(uHead)*K;
          I=vec3(.72,.15,.17)*(1.-.4*smoothstep(.05,.0,abs(T.x)))*(WARM*uKey.w*(.12+.5*sat(dot(n,k)))*smoothstep(.35,.9,T.z)+SKY*uSide.z*.3)+WARM*uKey.w*.35*smoothstep(.9,.99,dot(reflect(d,n),k));}
        c=vec3(0,uM0.w+H*.16,.34);r=vec3(.036,.02+H*.2,.036);t=hit(q,d,c,r);if(t.x<1e8&&t.x>0.){vec3 n=normalize((q+d*t.x-c)/(r*r));I=vec3(.5,.07,.08)*WARM*uKey.w*(.06+.16*sat(n.y*.4+n.z*.7));}
        O=mix(O,I,in1);}
      float shut=smoothstep(.075,.03,abs(y-m))*smoothstep(1.,.8,abs(vL.x)/uM0.y);O*=1.-.95*shut*(1.-smoothstep(0.,.05,uM0.x-.014));}
  }
  else if(uKind==1){float pad=smoothstep(.25,.6,padAt(vI,vQ,1.)),s=soft(vP,N);vec3 C=mix(uFur[1]*.22,vec3(.46,.19,.19)*(.86+.28*noise(vQ*vec2(70.,44.))),pad);
    O=C*(WARM*uKey.w*sat(nl*.8+.2)*.6*s+SKY*uSide.z*sky*1.2+rims*.5)+WARM*uKey.w*.05*pad*pow(sat(dot(R,K)),9.)*s;}
  else if(uKind==9){float s=soft(vP,N);O=vec3(.045,.036,.036)*(WARM*uKey.w*sat(nl*.7+.3)*s+SKY*uSide.z*sky*2.)+rims*.05;O+=vec3(1.,.92,.8)*uKey.w*s*(.16*smoothstep(.93,.99,dot(R,K))+.02*pow(sat(dot(R,K)),5.))+(SKY*.05+rims*.2)*pow(1.-sat(dot(N,V)),3.);}
  else if(uKind==2){
    vec4 E=uEye[vI],G=uGaze[vI],L=uLid[vI];vec3 eo=vP-E.xyz;{float b=dot(eo,-V),c=dot(eo,eo)-E.w*E.w;N=normalize(eo-V*(-b-sqrt(max(0.,b*b-c))));}
    R=reflect(-V,N);nl=dot(N,K);vec3 q=transpose(uHead)*N;float in1=q.x*(vI==0?1.:-1.),edge=length(q.xy);
    float up=L.x+L.z*in1-q.y,lo=q.y-L.y-L.w*in1,ang=acos(clamp(dot(N,G.xyz),-1.,1.)),aa=fwidth(ang)*.9,pupil=smoothstep(G.w+aa,G.w-aa,ang);
    float ao=(smoothstep(-.05,.55,up)*.72+.28)*(smoothstep(-.1,.35,lo)*.45+.55)*(1.-.6*smoothstep(.6,1.05,edge)),s=soft(vP,N);
    vec3 C=mix(vec3(.93,.86,.74),vec3(.90,.55,.44),smoothstep(.62,1.05,edge)*.4);C*=1.-.25*smoothstep(.1,.0,ang-G.w);
    O=C*(WARM*uKey.w*(sat(nl*.75+.28)*.60)*mix(.35,1.,s)*ao+SKY*uSide.z*1.1*sky*ao+rims*.5+uTone.w*vec3(1.,.97,.9)*(.3+.7*ao)*(1.-.45*smoothstep(.2,1.,edge)));
    vec3 B=vec3(.006,.007,.010)+vec3(.030,.040,.060)*smoothstep(.2,1.,(dot(transpose(uHead)*G.xyz,vec3(0,1,0))-q.y)/max(G.w,.01)*.5+.3)*(uKey.w*.4+uTone.w*.5);O=mix(O,B,pupil);
    // wet: the lamp, both rims and Kevin's window are mirrored in it
    float kk=dot(R,normalize(uKey.xyz-vP+vec3(0,-.2,.9)));O+=mix(vec3(1),WARM,.3)*(smoothstep(.965,.985,kk)*1.15+.07*pow(sat(kk),24.))*uKey.w*smoothstep(-.02,.1,up);
    O+=vec3(.9,.93,1.)*.035*uKey.w*smoothstep(.95,1.,dot(R,normalize(vec3(-.55,-.35,.75))));
    O+=vec3(1.,.96,.88)*uTone.w*1.6*smoothstep(.975,.99,dot(R,normalize(vec3(-.45,.75,.6))));
    float fr=pow(1.-sat(dot(N,V)),3.);O+=(RED*uSide.x*smoothstep(.72,.98,dot(R,normalize(vec3(-.97,.1,-.15))))+GREEN*uSide.y*smoothstep(.72,.98,dot(R,normalize(vec3(.97,.05,-.15)))))*fr*.9;
    if(uWin.w>0.){vec3 w=normalize(uWin.xyz-E.xyz),x=normalize(cross(vec3(0,1,0),w)),y=cross(w,x);float z=dot(R,w);vec2 p=vec2(dot(R,x),dot(R,y))/max(z,.01)/vec2(.50,.36);
      if(z>0.){vec2 b=smoothstep(vec2(1.06),vec2(.94),abs(p));float in2=b.x*b.y,row=floor((p.y*.5+.5)*7.),wide=.3+.6*hash(vec2(row*3.1,7.+floor(uTime*.33))),line=smoothstep(.2,.35,abs(fract((p.y*.5+.5)*7.)-.5)*-1.+.5)*step(p.x*.5+.5,wide)*step(.08,p.x*.5+.5);
        O+=(vec3(.10,.12,.15)+mix(vec3(.55,.55,.5),vec3(.15,.7,.25),step(3.,row)*step(row,4.))*line)*in2*uWin.w;}}
    O+=vec3(1.,.95,.9)*.35*(uKey.w*.3+uTone.w*.2)*smoothstep(.04,.0,abs(lo-.04))*smoothstep(.8,.2,abs(q.x))*smoothstep(-.95,-.8,L.y);
  }
  else if(uKind==3){bool up=(vI&1)==0;vec3 C=up?vec3(.86,.125,.15):vec3(.05,.46,.12);float edge=smoothstep(.42,.36,vQ.y);C*=mix(.55,1.12,edge)*(.95+.10*noise(vQ*vec2(190.,80.)));
    float s=soft(vP,N);O=C*(WARM*uKey.w*sat(nl*.65+.35)*.62*mix(.35,1.,s)+SKY*uSide.z*sky+uTone.w*.13*edge)+C*rims*.5;
    O+=WARM*uKey.w*.03*pow(sat(dot(R,K)),12.)*s;float f=1.-sat(dot(N,V));O+=C*f*f*.25*uKey.w*s;}
  else if(uKind==4){vec3 C=mix(vec3(.62,.46,.28),vec3(.9,.82,.66),smoothstep(.2,.6,vQ.y));O=C*(WARM*uKey.w*sat(nl*.6+.4)*.6*mix(.4,1.,soft(vP,N))+SKY*uSide.z*sky+rims*.3);O+=WARM*uKey.w*.5*smoothstep(.93,.985,dot(R,K));}
  else if(uKind==6){vec3 C=vec3(.80,.16,.19)*(1.-.35*smoothstep(.18,.0,abs(fract(vQ.x+.5)-.5)));O=C*(WARM*uKey.w*sat(nl*.6+.4)*.8+SKY*uSide.z*sky+rims*.5);O+=vec3(1.,.9,.85)*uKey.w*.5*smoothstep(.9,.98,dot(R,K));}
  else if(uKind==7){if(vQ.y>.64){float s=(1.-vQ.y)/.36;O=mix(vec3(.9,.88,.8)*(.006+.02*uSide.z),vec3(1.,.66,.34)*mix(1.9,.42,smoothstep(.1,1.,s)),uBulb);}
    else{vec3 C=vec3(.03,.045,.042);O=C*(SKY*uSide.z*sky*.6+.02*uBulb)+rims*C*1.4+WARM*uBulb*.02*smoothstep(.5,.64,vQ.y)+vec3(.10)*(uSide.z*.2+uBulb*.08)*pow(sat(dot(R,normalize(vec3(-.3,.8,.6)))),30.);}}
  else if(uKind==8){O=mix(vec3(.02),vec3(1.,.86,.6)*9.,uBulb);}
  if(uKind==0||(uKind>1&&uKind<5)||(uKind==1&&(vI==5||vI>10))){float f=smoothstep(uTone.z,uTone.y,vP.y);O*=f;alpha=smoothstep(0.,.12,f);}
  o=vec4(film(O),1)*alpha;}`

// The room. Only adds light, so the page behind it stays visible. Behind the creature: the lamp's pool on the wall, and the creature's
// own shadow in it. In front of it: the beam, the glow around the lamp, and the shine of the eyes in the dark.
const ROOM_VS = COMMON + `out vec2 vP; uniform vec2 uSize; void main(){vec2 p=vec2(gl_VertexID&1,gl_VertexID>>1)*2.-1.;vP=(p*.5+.5)*uSize;vP.y=uSize.y-vP.y;gl_Position=vec4(p,0,1);}`
const ROOM_FS = COMMON + `in vec2 vP; out vec4 o; uniform vec4 uBeam,uRoom; uniform vec3 uHalo[2]; uniform int uLayer; // the lamp's mouth in pixels, angle, scale | light, rims, the creature in pixels | eyes in pixels, shine
void main(){vec3 O=vec3(0),W=vec3(1.,.70,.43);float on=uRoom.x;
  if(uLayer==0){vec2 c=(vP-uRoom.zw)/uBeam.w,e=c-vec2(.55+uBeam.z*2.4,-.25);float pool=exp(-dot(e*vec2(.50,.74),e*vec2(.50,.74)));
    vec2 q=c-vec2(-.34-uBeam.z*1.4,.12);float dark=exp(-pow(dot(q*vec2(.74,.72),q*vec2(.74,.72)),2.)),n=noise(vP*.007+3.)*.55+noise(vP*.021)*.27+noise(vP*.09)*.18;
    O=W*on*pool*(1.-.70*dark)*.21*(.66+.68*n);O+=uRoom.y*.028*exp(-dot(c*.62,c*.62))*mix(vec3(.1,.9,.3),vec3(1.,.25,.2),smoothstep(.9,-.9,c.x));}
  else{vec2 d=(vP-uBeam.xy)/uBeam.w;float s=sin(uBeam.z),c=cos(uBeam.z);d=vec2(c*d.x-s*d.y,s*d.x+c*d.y);float r=length(d);
    float w=.355+max(d.y,0.)*.62,x=abs(d.x)/w,beam=(1.-smoothstep(.72,1.0,x))*(.62+.38*smoothstep(1.,.2,x))*smoothstep(-.02,.06,d.y)*exp(-d.y*.95);
    O=W*on*(beam*.155+exp(-r*5.2)*.40+exp(-r*1.9)*.07);
    for(int i=0;i<2;i++){vec2 e=(vP-uHalo[i].xy)/uBeam.w;float q=dot(e,e);O+=vec3(1.,.95,.84)*uHalo[i].z*(exp(-q*9.)*.10+exp(-q*1.6)*.035);}}
  o=vec4(O+(hash(gl_FragCoord.xy)-.5)*.002,1);}`
// The last step: the light behind the creature, the creature, and the light in front of it. Edges are smoothed on the way (after the
// FXAA of Timothy Lottes), which costs a third of what the browser's own smoothing does with so many hairs.
const LAST_FS = COMMON + `in vec2 vP; out vec4 o; uniform sampler2D uBack,uFront,uView; uniform vec2 uSize,uDot; uniform vec4 uHole; uniform float uTime;
#define T(x) textureLod(uView,x,0.)
float luma(vec4 c){return dot(c.rgb,vec3(.3,.59,.11))+c.a*.3;}
void main(){vec2 q=vec2(vP.x,uSize.y-vP.y)/uSize;vec3 B=textureLod(uBack,q,0.).rgb,F=textureLod(uFront,q,0.).rgb;
  if(uHole.z>0.){vec2 z=abs(vP-uHole.xy-uHole.zw*.5)-uHole.zw*.5+11.;B*=smoothstep(-.7,.7,length(max(z,0.))+min(max(z.x,z.y),0.)-11.);}
  vec4 m=T(q),a=T(q-uDot),b=T(q+uDot*vec2(1,-1)),c=T(q+uDot*vec2(-1,1)),d=T(q+uDot);float la=luma(a),lb=luma(b),lc=luma(c),ld=luma(d),lm=luma(m),lo=min(lm,min(min(la,lb),min(lc,ld))),hi=max(lm,max(max(la,lb),max(lc,ld)));
  if(hi-lo>.03){vec2 e=vec2(lc+ld-la-lb,la+lc-lb-ld);e=clamp(e/(min(abs(e.x),abs(e.y))+max((la+lb+lc+ld)*.03,.008)),-6.,6.)*uDot;
    vec4 x=.5*(T(q-e*.1667)+T(q+e*.1667)),y=x*.5+.25*(T(q-e*.5)+T(q+e*.5));float l=luma(y);m=l<lo||l>hi?x:y;}
  vec3 O=B*(1.-m.a)+m.rgb+F;O=max(O+(hash(gl_FragCoord.xy)-.5)*.0075*step(.002,max(O.r,O.g)),0.);
  // Light needs some opacity of its own: Safari drops all that is brighter than it is solid. On the dark page (PAGE) it looks the same.
  const vec3 PAGE=vec3(.043,.051,.063);float a1=clamp((max(O.r,max(O.g,O.b))-.05*m.a)/.94,m.a,1.);o=vec4(min(O+PAGE*(a1-m.a),a1),a1);}`
// The headline, as a hole in the depth; soft shadows under the fingers; letters that were typed; crumbs and dust.
const FLAT_VS = COMMON + `
uniform int uKind; uniform vec4 uRect,uBox[${LETTERS}],uTurn[${LETTERS}],uBit[${BITS}]; uniform vec3 uLampAt; uniform float uTime,uDpr; uniform vec2 uSize; out vec2 vU; out float vA; flat out int vI;
void main(){vec2 c=vec2(gl_VertexID&1,gl_VertexID>>1);int i=gl_InstanceID;vI=i;vA=1.;
  if(uKind==0){vec2 p=uRect.xy+c*uRect.zw;vU=c;gl_Position=vec4(p/uSize*vec2(2,-2)+vec2(-1,1),uPx.z+uPx.w/(uCam.z-uCam.w),1);}
  else if(uKind==1){vec4 b=uBox[i],t=uTurn[i];vec2 d=(c*2.-1.)*b.w*vec2(1.+t.y,1.-t.y*.7);float s=sin(t.x),k=cos(t.x);gl_Position=proj(b.xyz+vec3(d.x*k-d.y*s,d.x*s+d.y*k,0));vU=vec2((float(i)+c.x)/${LETTERS}.,1.-c.y);vA=t.w;}
  else if(uKind==2){vec4 b=uBit[i];vec2 d=c*2.-1.;gl_Position=proj(b.xyz+vec3(d*b.w*vec2(1.5,2.1),0));vU=d;vA=uTurn[0].w;}
  else if(uKind==3){vec4 b=uBit[i];gl_Position=proj(b.xyz);gl_PointSize=max(1.,b.w*uPx.y*uSize.y*.5*uDpr);}
  else{float h=float(i),t=uTime*.05;vec3 r=fract(sin(vec3(h*12.99,h*78.23,h*37.72))*43758.5453);
    vec3 p=vec3((r.x-.5)*3.4+sin(t*3.+h)*.18,1.3-fract(r.y+t*(.25+.4*r.z))*2.6,(r.z-.35)*2.6)+vec3(uLampAt.x,0,0);p.x+=sin(t*7.+h*2.)*.06;
    float in1=smoothstep(.5,.1,abs(p.x-uLampAt.x)/(.5+max(0.,1.35-p.y)*.9));gl_Position=proj(p);gl_PointSize=(1.1+2.6*r.x*r.x*(p.z>0.9?1.8:1.))*uDpr;vA=in1*(.25+.75*r.y)*(.6+.4*sin(t*22.+h*9.));}}`
const FLAT_FS = COMMON + `in vec2 vU; in float vA; flat in int vI; out vec4 o; uniform int uKind; uniform sampler2D uInk; uniform vec4 uTint;
void main(){
  if(uKind==0){if(texture(uInk,vU).a<.5)discard;o=vec4(0);}
  else if(uKind==1){float a=texture(uInk,vU).a;o=vec4(uTint.rgb*vA,1)*a;}
  else if(uKind==2)o=vec4(0,0,0,.62*vA*exp(-dot(vU,vU)*3.));
  else if(uKind==3){vec2 p=gl_PointCoord*2.-1.;float a=smoothstep(1.,.7,max(abs(p.x),abs(p.y)));o=vec4(uTint.rgb*.9,1)*a;}
  else{float a=exp(-dot(gl_PointCoord*2.-1.,gl_PointCoord*2.-1.)*3.)*vA*uTint.w;o=vec4(vec3(1.,.8,.55)*a*.55,0);}}`

// ---------------------------------------------------------------- the renderer
window.Fur = function (canvas, options) {
  const gl = canvas.getContext('webgl2', { alpha: true, antialias: false, depth: false, premultipliedAlpha: true, powerPreference: 'high-performance' })
  if (!gl) return null
  const later = gl.getExtension('KHR_parallel_shader_compile'), COUNT = options.hairs, SEG = options.segments, SHADE = options.shade
  const program = (vs, fs, feedback) => {
    const p = gl.createProgram(), shaders = [[gl.VERTEX_SHADER, vs], [gl.FRAGMENT_SHADER, fs]].map(([type, source]) => { const s = gl.createShader(type); gl.shaderSource(s, source); gl.compileShader(s); gl.attachShader(p, s); return s })
    if (feedback) gl.transformFeedbackVaryings(p, feedback, gl.INTERLEAVED_ATTRIBS)
    gl.linkProgram(p); return { p, shaders, names: null }
  }
  const finished = o => {
    if (o.names) return true
    if (later && !gl.getProgramParameter(o.p, later.COMPLETION_STATUS_KHR)) return false
    if (!gl.getProgramParameter(o.p, gl.LINK_STATUS)) throw new Error('shader: ' + o.shaders.map(s => gl.getShaderInfoLog(s)).join('') + gl.getProgramInfoLog(o.p))
    o.names = {}; for (let i = gl.getProgramParameter(o.p, gl.ACTIVE_UNIFORMS); i--;) { const u = gl.getActiveUniform(o.p, i); o.names[u.name.replace('[0]', '')] = [gl.getUniformLocation(o.p, u.name), u.type] }
    return true
  }
  const use = (o, ...sets) => {
    gl.useProgram(o.p)
    for (const set of sets) for (const name in set) {
      const u = o.names[name], v = set[name]; if (!u) continue
      switch (u[1]) {
        case gl.FLOAT: gl.uniform1f(u[0], v); break
        case gl.INT: case gl.SAMPLER_2D: gl.uniform1i(u[0], v); break
        case gl.FLOAT_VEC2: gl.uniform2fv(u[0], v); break
        case gl.FLOAT_VEC3: gl.uniform3fv(u[0], v); break
        case gl.FLOAT_VEC4: gl.uniform4fv(u[0], v); break
        case gl.FLOAT_MAT3: gl.uniformMatrix3fv(u[0], false, v); break
        case gl.FLOAT_MAT4: gl.uniformMatrix4fv(u[0], false, v); break
      }
    }
  }
  // First what is needed in the dark, then the hair.
  const solid = program(solidVS(false), SOLID_FS), room = program(ROOM_VS, ROOM_FS), last = program(ROOM_VS, LAST_FS), flat = program(FLAT_VS, FLAT_FS)
  const sim = program(SIM_VS, NOTHING_FS, ['oRoot', 'oTip', 'oVel', 'oComb', 'oNrm']), hair = program(hairVS(SEG, false), HAIR_FS), hairShade = program(hairVS(3, true), NOTHING_FS), solidShade = program(solidVS(true), NOTHING_FS)

  const buffer = (data, usage = gl.STATIC_DRAW, target = gl.ARRAY_BUFFER) => { const b = gl.createBuffer(); gl.bindBuffer(target, b); gl.bufferData(target, data, usage); return b }
  const at = (location, buf, size, type, stride, offset, divisor, normal = false) => { gl.bindBuffer(gl.ARRAY_BUFFER, buf); gl.enableVertexAttribArray(location); gl.vertexAttribPointer(location, size, type, normal, stride, offset); gl.vertexAttribDivisor(location, divisor) }
  // The grid for all solid things, and the skin of the body.
  const mesh = (w, h, point) => {
    const p = [], n = [], ix = []
    for (let j = 0; j <= h; j++) for (let i = 0; i <= w; i++) { const [a, b] = point(i / w, j / h); p.push(...a); n.push(...b) }
    for (let j = 0; j < h; j++) for (let i = 0; i < w; i++) { const a = j * (w + 1) + i, b = a + w + 1; ix.push(a, b, a + 1, a + 1, b, b + 1) }
    const v = gl.createVertexArray(); gl.bindVertexArray(v); at(0, buffer(new Float32Array(p)), 3, gl.FLOAT, 0, 0, 0); at(2, buffer(new Float32Array(n)), 3, gl.FLOAT, 0, 0, 0)
    buffer(new Uint16Array(ix), gl.STATIC_DRAW, gl.ELEMENT_ARRAY_BUFFER); gl.bindVertexArray(null); return { v, n: ix.length }
  }
  const grid = mesh(40, 32, (u, v) => [[u, v, 0], [0, 0, 1]])
  const body = mesh(80, 60, (u, v) => { const y = Math.sin((.5 - v) * Math.PI * .96 + .03 * Math.PI), q = Math.sqrt(Math.max(0, 1 - y * y)), a = (u - .5) * TAU, d = [Math.sin(a) * q, y, Math.cos(a) * q]; return [skin(...d), skinNormal(d)] })
  const empty = gl.createVertexArray()

  const texture = (filter, wrap = gl.CLAMP_TO_EDGE) => { const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t); for (const k of [gl.TEXTURE_MIN_FILTER, gl.TEXTURE_MAG_FILTER]) gl.texParameteri(gl.TEXTURE_2D, k, filter); for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, k, wrap); return t }
  const shade = texture(gl.NEAREST), shadeTo = gl.createFramebuffer(); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.DEPTH_COMPONENT24, SHADE, SHADE)
  gl.bindFramebuffer(gl.FRAMEBUFFER, shadeTo); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, shade, 0); gl.drawBuffers([gl.NONE]); gl.readBuffer(gl.NONE); gl.bindFramebuffer(gl.FRAMEBUFFER, null)
  const matte = texture(gl.LINEAR), ink = texture(gl.LINEAR), ROOM = [384, 256], rooms = [0, 1].map(() => { const t = texture(gl.LINEAR), f = gl.createFramebuffer(); gl.texStorage2D(gl.TEXTURE_2D, 1, gl.RGB10_A2, ...ROOM); gl.bindFramebuffer(gl.FRAMEBUFFER, f); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0); gl.bindFramebuffer(gl.FRAMEBUFFER, null); return { t, f } })
  const view = { to: gl.createFramebuffer(), t: texture(gl.LINEAR), z: gl.createRenderbuffer(), w: 0, h: 0 }, fit = (w, h) => {
    if (view.w === w && view.h === h) return; view.w = w; view.h = h
    gl.bindTexture(gl.TEXTURE_2D, view.t); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null); gl.bindRenderbuffer(gl.RENDERBUFFER, view.z); gl.renderbufferStorage(gl.RENDERBUFFER, gl.DEPTH_COMPONENT24, w, h)
    gl.bindFramebuffer(gl.FRAMEBUFFER, view.to); gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, view.t, 0); gl.framebufferRenderbuffer(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.RENDERBUFFER, view.z)
  }
  gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true)
  let rect = null, vaos, feedback, states, turn = 0, fresh = true

  const hairs = {}, growing = grow(COUNT, hairs)
  const plant = () => {
    const b0 = buffer(hairs.floats), b1 = buffer(hairs.bytes), b2 = buffer(hairs.colours); states = [0, 1].map(() => buffer(COUNT * 60, gl.DYNAMIC_COPY)); hairs.floats = hairs.bytes = hairs.colours = null
    vaos = states.map(s => [0, 1].map(draw => {
      const v = gl.createVertexArray(); gl.bindVertexArray(v)
      at(0, b0, 4, gl.FLOAT, 32, 0, draw); at(1, b0, 4, gl.FLOAT, 32, 16, draw); at(2, b1, 4, gl.BYTE, 4, 0, draw, true); at(5, s, 3, gl.FLOAT, 60, 12, draw)
      if (draw) { at(3, b2, 4, gl.UNSIGNED_BYTE, 8, 0, 1, true); at(4, b2, 4, gl.UNSIGNED_BYTE, 8, 4, 1, true); at(8, s, 3, gl.FLOAT, 60, 48, 1); at(9, s, 3, gl.FLOAT, 60, 0, 1) }
      else { at(6, s, 3, gl.FLOAT, 60, 24, 0); at(7, s, 3, gl.FLOAT, 60, 36, 0) }
      return v
    }))
    gl.bindVertexArray(null); gl.bindBuffer(gl.ARRAY_BUFFER, null); feedback = gl.createTransformFeedback()
  }
  // The lamp looks at the creature from far away: a box 3.6 wide and 6 deep.
  const sunMatrix = (key, b) => {
    const z = norm([key[0] - b[0], key[1] - b[1], key[2]]), x = norm(cross([0, 1, 0], z)), y = cross(z, x), s = 1 / 1.8, d = 1 / 3, c = [b[0], b[1] - .05, .1]
    return { z, m: [x[0] * s, y[0] * s, -z[0] * d, 0, x[1] * s, y[1] * s, -z[1] * d, 0, x[2] * s, y[2] * s, -z[2] * d, 0, -dot(x, c) * s, -dot(y, c) * s, dot(z, c) * d, 1] }
  }
  const bake = (m, n = 1) => gl.drawElementsInstanced(gl.TRIANGLES, m.n, gl.UNSIGNED_SHORT, 0, n)
  let eyes = false, coat = false

  return {
    gl, count: COUNT,
    get eyes() { return eyes }, get coat() { return coat },
    // Call this every frame until coat is true. It works for about the given number of milliseconds.
    load(ms) {
      if (!eyes) eyes = [solid, room, last, flat].map(finished).every(Boolean)
      if (coat) return
      const until = performance.now() + ms
      if (growing) while (performance.now() < until) if (growing.next().done) { if (!vaos) plant(); break }
      if (vaos && eyes) coat = [sim, hair, hairShade, solidShade].map(finished).every(Boolean)
    },
    // The headline: a picture of its letters, and where it is.
    title(picture, x, y, w, h) { gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, matte); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, picture); rect = [x, y, w, h] },
    // The letters that were typed: a strip of pictures.
    letters(picture) { gl.activeTexture(gl.TEXTURE2); gl.bindTexture(gl.TEXTURE_2D, ink); gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, picture) },
    reset() { fresh = true },
    // s: what pose() made. share: how many of the hairs (0 to 1). only: let the hair swing, but don't draw.
    draw(s, share = 1, only = false) {
      if (!eyes) return
      const n = Math.floor(COUNT * share), W = canvas.width, H = canvas.height, near = 2, far = 14, dpr = W / s.width, k = s.scale * s.uCam[2] / (s.uCam[2] - s.uCam[3])
      const sun = sunMatrix(s.uKey, s.uB0), all = { ...s, uSun: sun.m, uDirs: sun.z, uShade: 0, uSoft: 2.2 / SHADE, uSize: [s.width, s.height], uDpr: dpr,
        uHair: [.0058, s.scale * dpr, Math.min(2, share ** -.6) * options.width, 0], uPx: [2 * k / s.width, 2 * k / s.height, (far + near) / (far - near), -2 * far * near / (far - near)] }
      if (fresh && coat) { all.uT = [s.uT[0], s.uT[1], s.uT[2], 1]; fresh = false }
      let b
      gl.disable(gl.BLEND)
      if (coat) {
        // 1. let the hairs swing
        b = vaos[1 - turn]; use(sim, all); gl.bindVertexArray(vaos[turn][0]); gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, feedback); gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, states[1 - turn])
        gl.enable(gl.RASTERIZER_DISCARD); gl.beginTransformFeedback(gl.POINTS); gl.drawArrays(gl.POINTS, 0, n); gl.endTransformFeedback(); gl.disable(gl.RASTERIZER_DISCARD)
        gl.bindBufferBase(gl.TRANSFORM_FEEDBACK_BUFFER, 0, null); gl.bindTransformFeedback(gl.TRANSFORM_FEEDBACK, null); turn = 1 - turn
        if (only) return
        // 2. what the lamp sees
        gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, null); gl.enable(gl.DEPTH_TEST); gl.depthMask(true)
        gl.bindFramebuffer(gl.FRAMEBUFFER, shadeTo); gl.viewport(0, 0, SHADE, SHADE); gl.clear(gl.DEPTH_BUFFER_BIT)
        if (s.uKey[3] > .01) {
          use(hairShade, all); gl.bindVertexArray(b[1]); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 8, Math.ceil(n * .5))
          use(solidShade, all, { uKind: 0 }); gl.bindVertexArray(body.v); bake(body); gl.bindVertexArray(grid.v)
          for (const [kind, many] of [[1, CAPS], [2, 2], [3, 4]]) { use(solidShade, { uKind: kind }); bake(grid, many) }
        }
        gl.bindFramebuffer(gl.FRAMEBUFFER, null)
      } else if (only) return
      // 3. the light in the room
      const look = (unit, t) => { gl.activeTexture(gl.TEXTURE0 + unit); gl.bindTexture(gl.TEXTURE_2D, t) }
      look(3, null); look(4, null); look(5, null); gl.bindVertexArray(empty); gl.disable(gl.DEPTH_TEST); gl.viewport(0, 0, ...ROOM)
      rooms.forEach((r, i) => { gl.bindFramebuffer(gl.FRAMEBUFFER, r.f); use(room, i ? {} : all, { uLayer: i }); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4) })
      // 4. the creature and everything that stands in the room
      look(0, null); fit(W, H); gl.bindFramebuffer(gl.FRAMEBUFFER, view.to); look(0, shade); look(1, matte); look(2, ink)
      gl.viewport(0, 0, W, H); gl.clearColor(0, 0, 0, 0); gl.depthMask(true); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT); gl.blendFunc(gl.ONE, gl.ONE_MINUS_SRC_ALPHA)
      use(flat, all)
      if (s.fingers) { gl.enable(gl.BLEND); use(flat, { uKind: 2, uBit: s.fingers, uTurn: [0, 0, 0, s.light] }); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, 8); gl.disable(gl.BLEND) }
      gl.enable(gl.DEPTH_TEST)
      if (rect && s.light > .02) { gl.colorMask(false, false, false, false); use(flat, { uKind: 0, uRect: rect, uInk: 1 }); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4); gl.colorMask(true, true, true, true) }
      use(solid, all, { uKind: 0 }); gl.bindVertexArray(body.v); bake(body); gl.bindVertexArray(grid.v)
      for (const [kind, many] of [[1, CAPS], [9, 8], [2, 2], [3, 4], [4, 2], [7, 1], [8, 1]]) { use(solid, { uKind: kind }); bake(grid, many) }
      if (s.tongue) { use(solid, { uKind: 6 }); bake(grid) }
      if (coat) { use(hair, all); gl.bindVertexArray(b[1]); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 2 * SEG + 2, n) }
      gl.enable(gl.BLEND); gl.depthMask(false); gl.bindVertexArray(empty); use(flat, all)
      if (s.bits) { use(flat, { uKind: 3, uBit: s.bits }); gl.drawArraysInstanced(gl.POINTS, 0, 1, s.bits.length / 4) }
      if (s.typed) { use(flat, { uKind: 1, uInk: 2, uBox: s.uBox, uTurn: s.uTurn }); gl.drawArraysInstanced(gl.TRIANGLE_STRIP, 0, 4, LETTERS) }
      if (s.light > .01) { use(flat, { uKind: 4 }); gl.drawArraysInstanced(gl.POINTS, 0, 1, 110) }
      // 5. all of it together
      gl.disable(gl.DEPTH_TEST); gl.disable(gl.BLEND); gl.bindFramebuffer(gl.FRAMEBUFFER, null); look(3, rooms[0].t); look(4, rooms[1].t); look(5, view.t)
      use(last, all, { uBack: 3, uFront: 4, uView: 5, uDot: [1 / W, 1 / H] }); gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4)
      gl.depthMask(true); gl.bindVertexArray(null)
    }
  }
}
Object.assign(window.Fur, { EYE, MOUTH, LETTERS, BITS, random })
})()
