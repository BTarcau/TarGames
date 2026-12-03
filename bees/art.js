/* Bee Kingdom art: icons, the shaded flower illustration for each meadow, and the hive mat.
   Everything is drawn as inline SVG strings, shared by the game and the card gallery.
   Needs cards.js loaded first (the hive mat reads the level ladder from BeeCards.LEVELS). */
(function (root) {
'use strict';

// ---------- icons ----------
// Each takes a size (and sometimes a color) and returns an <svg> string.
const I = {
  nectar:(s=16,c="#3f86c4")=>`<svg width="${s}" height="${s}" viewBox="0 0 16 16"><path d="M8 1.5C6 5 3.5 7.5 3.5 10a4.5 4.5 0 0 0 9 0C12.5 7.5 10 5 8 1.5z" fill="${c}"/><ellipse cx="6.3" cy="9.8" rx="1" ry="1.6" fill="#fff" opacity=".6"/></svg>`,
  pollen:(s=16,c="#e07a26")=>`<svg width="${s}" height="${s}" viewBox="0 0 16 16"><circle cx="8" cy="8" r="5.5" fill="${c}"/><g fill="#fff" opacity=".55"><circle cx="6" cy="6.5" r="1"/><circle cx="9.6" cy="7" r=".8"/><circle cx="7.6" cy="10" r=".9"/></g></svg>`,
  dance:(s=16,c="#7a4fb3")=>`<svg width="${s}" height="${s}" viewBox="0 0 16 16"><path d="M8 8c-2.6-4-6-3-6 0s3.4 4 6 0 6-4 6 0-3.4 4-6 0" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round"/><path d="M5 8h6" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-dasharray="1.2 1.4"/></svg>`,
  buzz:(s=16,c="#2f8a5b")=>`<svg width="${s}" height="${s}" viewBox="0 0 16 16"><path d="M1.5 9.5l2.2-3 2.2 3 2.2-3 2.2 3 2.2-3 2 3" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  bee:(s=20)=>`<svg width="${s}" height="${s}" viewBox="0 0 24 24"><path d="M5.4 9.6 Q4.4 6 3 5.4 M7.4 9.4 Q7.6 5.8 6.6 4.6" stroke="#2a2008" stroke-width=".8" fill="none" stroke-linecap="round"/><circle cx="3" cy="5.4" r=".9" fill="#2a2008"/><circle cx="6.6" cy="4.6" r=".9" fill="#2a2008"/><ellipse cx="11.6" cy="7.2" rx="3.6" ry="4.6" fill="#ffffff" fill-opacity=".85" stroke="#9fbfd6" stroke-width=".7" transform="rotate(-28 11.6 7.2)"/><ellipse cx="15.4" cy="7.6" rx="3.1" ry="4" fill="#eef7ff" fill-opacity=".85" stroke="#9fbfd6" stroke-width=".7" transform="rotate(22 15.4 7.6)"/><path d="M19.8 15.6 l2.6 .8 -2.4 1z" fill="#2a2008"/><ellipse cx="13.4" cy="15" rx="7.2" ry="5.8" fill="#f7c41f"/><path d="M9.6 9.8 h2.4 v10.4 h-2.4z M14.2 9.4 h2.4 v11.2 h-2.4z M18.4 11.4 h1.8 v7.2 h-1.8z" fill="#2a2008"/><ellipse cx="12.4" cy="11.6" rx="3.4" ry="1.4" fill="#ffffff" opacity=".35"/><circle cx="6.2" cy="14.4" r="4" fill="#2a2008"/><circle cx="5" cy="13.4" r="1.3" fill="#ffffff"/><circle cx="4.8" cy="13.5" r=".7" fill="#2a2008"/><path d="M3.6 16 q1.2 1 2.6 .2" stroke="#ffffff" stroke-width=".6" fill="none" stroke-linecap="round"/><circle cx="7.6" cy="15.6" r=".8" fill="#f28a9c" opacity=".8"/></svg>`,
  flower:(s=20)=>`<svg width="${s}" height="${s}" viewBox="0 0 24 24"><g fill="#e98bb0">${[0,72,144,216,288].map(a=>`<ellipse cx="12" cy="6.5" rx="3.4" ry="5" transform="rotate(${a} 12 12)"/>`).join("")}</g><circle cx="12" cy="12" r="3.2" fill="#f2b81c"/></svg>`,
  garden:(s=20)=>`<svg width="${s}" height="${s}" viewBox="0 0 24 24"><path d="M3 20h18" stroke="#6b8f3a" stroke-width="2" stroke-linecap="round"/><path d="M7 20v-7M12 20V9M17 20v-5" stroke="#6b8f3a" stroke-width="2"/><circle cx="7" cy="11" r="2.6" fill="#e07a26"/><circle cx="12" cy="7" r="3" fill="#e98bb0"/><circle cx="17" cy="13" r="2.4" fill="#3f86c4"/></svg>`,
  press:(s=20)=>`<svg width="${s}" height="${s}" viewBox="0 0 24 24"><path d="M12 2l8 4.5v9L12 20l-8-4.5v-9z" fill="#f2b81c" stroke="#a6740e" stroke-width="1.5"/><path d="M8.5 11.5l2.5 2.5 4.5-5" fill="none" stroke="#5a3d05" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  crown:(s=20)=>`<svg width="${s}" height="${s}" viewBox="0 0 24 24"><path d="M3 18l1.5-10 5 4.5L12 5l2.5 7.5 5-4.5L21 18z" fill="#f2b81c" stroke="#a6740e" stroke-width="1.4" stroke-linejoin="round"/></svg>`,
};
const comb = (s=120,c="#f2b13c") => { let h=""; const r=14, w=r*Math.sqrt(3);
  for(let y=0;y<5;y++)for(let x=0;x<4;x++){const cx=x*w+(y%2?w/2:0)+r, cy=y*r*1.5+r;
    h+=`<polygon points="${[0,1,2,3,4,5].map(k=>{const a=Math.PI/3*k+Math.PI/6;return (cx+r*.92*Math.cos(a)).toFixed(1)+","+(cy+r*.92*Math.sin(a)).toFixed(1)}).join(" ")}" fill="none" stroke="${c}" stroke-width="2.5"/>`}
  return `<svg class="comb" width="${s}" height="${s}" viewBox="0 0 110 110">${h}</svg>`; };

// ---------- flower art ----------
// Shaded illustrations on a light garden background. m is a meadow from BeeCards.MEADOWS.
// uid keeps gradient ids unique when the same meadow is drawn twice on one page.
function rng(seed){let s=seed*9301+49297;return()=>((s=(s*9301+49297)%233280)/233280)}
const mix=(a,b,t)=>{const p=h=>[1,3,5].map(k=>parseInt(h.slice(k,k+2),16));const A=p(a),B=p(b);return "#"+A.map((v,k)=>Math.round(v+(B[k]-v)*t).toString(16).padStart(2,"0")).join("")};
function flower(m,uid){
  const idx=m.num-1, kind=m.shape, c=m.colors, R=rng(idx+11), u="fa"+(uid||idx);
  const P=c.pc, Q=c.pc2||mix(P,"#ffffff",.35), CC=c.cc||"#f2c12d";
  const white=mix(P,"#ffffff",0)==="#ffffff";
  const edge=white?"#a9b596":mix(P,"#000000",.25);
  const tint=white?"#e4efd6":mix(P,"#eef4e2",.82);
  let defs=`<radialGradient id="${u}bg" cx="50%" cy="42%" r="78%"><stop offset="0" stop-color="${white?"#eaf2df":"#ffffff"}"/><stop offset=".62" stop-color="${white?"#e2edd4":"#f7faf1"}"/><stop offset="1" stop-color="${tint}"/></radialGradient>`+
    `<radialGradient id="${u}p" cx="50%" cy="15%" r="95%"><stop offset="0" stop-color="${mix(P,"#ffffff",white?0:.45)}"/><stop offset="1" stop-color="${white?"#eef0e6":P}"/></radialGradient>`+
    `<radialGradient id="${u}q" cx="50%" cy="15%" r="95%"><stop offset="0" stop-color="${mix(Q,"#ffffff",.4)}"/><stop offset="1" stop-color="${Q}"/></radialGradient>`+
    `<radialGradient id="${u}c" cx="38%" cy="32%" r="75%"><stop offset="0" stop-color="${mix(CC,"#ffffff",.45)}"/><stop offset="1" stop-color="${mix(CC,"#000000",.3)}"/></radialGradient>`+
    `<linearGradient id="${u}l" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#94c96e"/><stop offset="1" stop-color="#3b7731"/></linearGradient>`;
  const PF=`url(#${u}p)`, QF=`url(#${u}q)`, CF=`url(#${u}c)`, LF=`url(#${u}l)`, OUT=`stroke="${edge}" stroke-opacity="${white?.8:.35}" stroke-width="${white?.5:.35}"`;
  const n1=v=>v.toFixed(1);
  // building blocks
  const stem=(x1,y1,x2,y2,b=6,w=1.8)=>`<path d="M${n1(x1)} ${n1(y1)} Q${n1((x1+x2)/2+b)} ${n1((y1+y2)/2)} ${n1(x2)} ${n1(y2)}" stroke="#4d8a38" stroke-width="${w}" fill="none" stroke-linecap="round"/>`;
  const leaf=(x,y,a,L,W)=>`<g transform="translate(${n1(x)} ${n1(y)}) rotate(${n1(a)})"><path d="M0 0 C${n1(W*.65)} ${n1(-L*.2)} ${n1(W*.7)} ${n1(-L*.72)} 0 ${n1(-L)} C${n1(-W*.7)} ${n1(-L*.72)} ${n1(-W*.65)} ${n1(-L*.2)} 0 0Z" fill="${LF}"/><path d="M0 -1 L0 ${n1(-L*.86)}" stroke="#d4ebbf" stroke-width=".5" opacity=".75"/></g>`;
  const needle=(x,y,a,L)=>`<path d="M${n1(x)} ${n1(y)} l${n1(Math.cos(a)*L)} ${n1(Math.sin(a)*L)}" stroke="#3f6e3a" stroke-width="1.3" stroke-linecap="round"/>`;
  const petal=(shape,L,W)=>shape==="thin"?`M0 0 C${n1(W)} ${n1(-L*.25)} ${n1(W)} ${n1(-L*.85)} 0 ${n1(-L)} C${n1(-W)} ${n1(-L*.85)} ${n1(-W)} ${n1(-L*.25)} 0 0Z`
    :shape==="point"?`M0 0 C${n1(W)} ${n1(-L*.3)} ${n1(W*.6)} ${n1(-L*.88)} 0 ${n1(-L)} C${n1(-W*.6)} ${n1(-L*.88)} ${n1(-W)} ${n1(-L*.3)} 0 0Z`
    :`M0 0 C${n1(W*1.1)} ${n1(-L*.15)} ${n1(W*1.15)} ${n1(-L*.95)} 0 ${n1(-L)} C${n1(-W*1.15)} ${n1(-L*.95)} ${n1(-W*1.1)} ${n1(-L*.15)} 0 0Z`;
  const ring=(n,L,W,rot,fill,shape)=>{let h="";for(let k=0;k<n;k++)h+=`<path d="${petal(shape,L,W)}" fill="${fill}" ${OUT} transform="rotate(${n1(rot+360/n*k)})"/>`;return h};
  // a flower head seen at a slight tilt
  const head=(x,y,s,o)=>{const t=o.tilt??.82, n=o.n, L=o.len*s, W=o.w*s, sh=o.shape||"round"; let h="";
    if(o.back)h+=ring(n,L*.95,W,180/n,QF,sh);
    const rings=o.rings||1;for(let k=0;k<rings;k++)h+=ring(n,L*(1-k*.27),W*(1-k*.12),k*(90/n)+(o.rot||0),k%2&&o.alt?QF:PF,sh);
    if(o.disk){h+=`<circle r="${n1(o.disk*s)}" fill="${CF}"/>`;
      if(o.seeds)for(let k=0;k<o.seeds;k++){const a=k*2.4, r=Math.sqrt(k/o.seeds)*o.disk*s*.85;h+=`<circle cx="${n1(Math.cos(a)*r)}" cy="${n1(Math.sin(a)*r)}" r="${n1(.45*s)}" fill="${mix(CC,"#000000",.5)}" opacity=".7"/>`}}
    if(o.dome)h+=`<ellipse cy="${n1(-o.dome*s*.5)}" rx="${n1(o.dome*s)}" ry="${n1(o.dome*s*1.15)}" fill="${CF}"/>`;
    return `<g transform="translate(${n1(x)} ${n1(y)}) rotate(${n1(o.lean||0)}) scale(1 ${t})">${h}</g>`};
  const floret=(x,y,r,n,fill,cen)=>{let h="";for(let k=0;k<n;k++){const a=Math.PI*2/n*k+(x*7%3);h+=`<circle cx="${n1(x+Math.cos(a)*r*.55)}" cy="${n1(y+Math.sin(a)*r*.55)}" r="${n1(r*.5)}" fill="${fill}" ${OUT}/>`}
    if(cen)h+=`<circle cx="${n1(x)}" cy="${n1(y)}" r="${n1(r*.3)}" fill="${cen}"/>`;return h};
  const bell=(x,y,s,fill,flare=1)=>`<path d="M${n1(x)} ${n1(y)} C${n1(x+4.5*s)} ${n1(y)} ${n1(x+4.5*s)} ${n1(y+6*s)} ${n1(x+5.5*s*flare)} ${n1(y+8*s)} Q${n1(x+2.6*s)} ${n1(y+6.6*s)} ${n1(x)} ${n1(y+8*s)} Q${n1(x-2.6*s)} ${n1(y+6.6*s)} ${n1(x-5.5*s*flare)} ${n1(y+8*s)} C${n1(x-4.5*s)} ${n1(y+6*s)} ${n1(x-4.5*s)} ${n1(y)} ${n1(x)} ${n1(y)}Z" fill="${fill}" ${OUT}/>`;
  const cup=(x,y,s)=>`<g transform="translate(${n1(x)} ${n1(y)}) scale(${s})"><path d="M-9 -4 C-10 8 -6 13 0 13 C6 13 10 8 9 -4 C6 1 3 -1 0 -9 C-3 -1 -6 1 -9 -4Z" fill="${PF}" ${OUT}/><path d="M0 -9 C-3 0 -4 6 0 13 C4 6 3 0 0 -9Z" fill="${QF}" opacity=".85"/></g>`;
  const dots=(x,y,rx,ry,n,r,fills)=>{let h="";for(let k=0;k<n;k++){const a=R()*Math.PI*2,d=Math.sqrt(R());h+=`<circle cx="${n1(x+Math.cos(a)*rx*d)}" cy="${n1(y+Math.sin(a)*ry*d)}" r="${n1(r*(.75+R()*.5))}" fill="${fills[k%fills.length]}"/>`}return h};

  let g="";
  // background: soft garden light with bokeh
  g+=`<rect width="100" height="100" fill="url(#${u}bg)"/>`;
  for(let k=0;k<9;k++){const x=R()*100,y=R()*100,r=2+R()*7;g+=`<circle cx="${n1(x)}" cy="${n1(y)}" r="${n1(r)}" fill="${k%3?"#ffffff":tint}" opacity="${n1(.35+R()*.4)}"/>`}
  g+=`<ellipse cx="50" cy="97" rx="34" ry="4" fill="#3b5a20" opacity=".08"/>`;

  const D={
    daisy(){[[34,44,.95,-12],[64,32,1.05,10],[52,64,.8,0]].forEach(([x,y,s,l])=>{g+=stem(x,y,50,99,-4)});g+=leaf(48,92,-40,22,7)+leaf(52,90,35,20,6);
      [[34,44,.95,-12],[64,32,1.05,10],[52,64,.8,0]].forEach(([x,y,s,l])=>{g+=head(x,y,s,{n:20,len:15,w:2.6,shape:"thin",back:1,disk:5,lean:l})})},
    aster(){const pts=[[30,40],[46,30],[64,36],[38,56],[58,54],[72,50],[50,44]];pts.forEach(([x,y])=>g+=stem(x,y,50,99,0,1.2));g+=leaf(46,88,-50,18,5)+leaf(54,84,40,16,5);
      pts.forEach(([x,y],k)=>g+=head(x,y,.55+R()*.15,{n:24,len:14,w:1.8,shape:"thin",disk:4.5,lean:R()*30-15}))},
    sunflower(){g+=stem(38,40,44,99,4,3)+stem(68,52,56,99,-4,2.6)+leaf(42,80,-60,24,12)+leaf(48,70,55,22,11)+leaf(58,88,50,20,10);
      g+=head(68,52,.78,{n:21,len:15,w:4.2,shape:"point",back:1,disk:8.5,seeds:45,tilt:.8,lean:12})+head(38,40,1.15,{n:22,len:15,w:4.2,shape:"point",back:1,disk:8.5,seeds:60,tilt:.88,lean:-6})},
    coneflower(){[[36,42],[64,34]].forEach(([x,y])=>g+=stem(x,y+4,50,99,0,2));g+=leaf(46,86,-45,22,7)+leaf(54,84,45,20,7);
      [[36,42,.9],[64,34,1]].forEach(([x,y,s])=>{g+=head(x,y+6*s,s,{n:13,len:17,w:3.6,shape:"point",tilt:.42,rot:7});g+=`<ellipse cx="${x}" cy="${y}" rx="${7*s}" ry="${7.5*s}" fill="${CF}"/>`+dots(x,y,5*s,5.5*s,14,.8*s,[mix(CC,"#ffb347",.4)])})},
    calendula(){[[36,46,.9],[64,38,1]].forEach(([x,y])=>g+=stem(x,y,50,99,0,2));g+=leaf(44,84,-55,22,8)+leaf(56,80,50,20,8);
      [[36,46,.9],[64,38,1]].forEach(([x,y,s])=>g+=head(x,y,s,{n:18,len:14,w:3,rings:2,disk:4.5,tilt:.85}))},
    marigold(){[[30,52,.85],[56,36,1],[70,60,.75]].forEach(([x,y])=>g+=stem(x,y,50,99,0,1.8));g+=leaf(40,86,-50,18,8)+leaf(60,84,45,18,8)+leaf(50,74,10,14,6);
      [[30,52,.85],[56,36,1],[70,60,.75]].forEach(([x,y,s])=>g+=head(x,y,s,{n:14,len:13,w:3.6,rings:4,alt:1,tilt:.9}))},
    cosmos(){[[36,40,.95],[66,48,.85]].forEach(([x,y])=>g+=stem(x,y,50,99,0,1.3));for(let k=0;k<7;k++)g+=needle(48+R()*6,70+R()*20,-Math.PI/2+R()*2-1,8+R()*6);
      [[36,40,.95],[66,48,.85]].forEach(([x,y,s])=>g+=head(x,y,s,{n:8,len:16,w:5.5,disk:3.8,tilt:.85,rot:10}))},
    poppy(){[[36,42,1],[66,50,.85]].forEach(([x,y])=>g+=stem(x,y+4,50,99,5,1.4));g+=leaf(46,90,-55,16,6)+leaf(54,92,50,15,6);
      [[36,42,1],[66,50,.85]].forEach(([x,y,s])=>{g+=head(x,y,s,{n:4,len:15,w:10,tilt:.78,back:1,rot:45});g+=`<circle cx="${x}" cy="${y}" r="${4*s}" fill="#22201a"/>`+dots(x,y,6*s,5*s,12,.7*s,["#3a3424"])})},
    rose(){g+=stem(38,44,50,99,0,2)+stem(66,36,50,99,0,2)+leaf(42,76,-60,16,8)+leaf(58,70,60,15,8)+leaf(50,86,0,14,7);
      [[38,44,.95],[66,36,.85]].forEach(([x,y,s])=>g+=head(x,y,s,{n:5,len:14,w:8,rings:2,disk:2.6,tilt:.85}))},
    blossom(){g+=`<path d="M8 92 C30 76 46 60 92 22" stroke="#6b4a2c" stroke-width="3.2" fill="none" stroke-linecap="round"/><path d="M40 64 C48 58 56 60 64 54" stroke="#6b4a2c" stroke-width="1.8" fill="none"/>`;
      g+=leaf(30,80,-20,14,6)+leaf(56,52,70,14,6)+leaf(76,36,-10,12,5);
      [[22,82,.75],[36,68,.9],[50,58,1],[64,52,.8],[70,40,.95],[84,28,.8],[46,70,.65]].forEach(([x,y,s])=>g+=head(x,y,s,{n:5,len:9,w:c.point?4:5.5,shape:c.point?"point":"round",disk:2,tilt:.9,rot:R()*60}))},
    star5(){const big=c.big;const hs=big?[[50,50,1.6]]:[[34,40,.9],[62,34,.85],[50,58,.8]];hs.forEach(([x,y])=>g+=stem(x,y,50,99,0,big?3:1.4));
      g+=big?leaf(34,88,-60,26,16)+leaf(66,90,60,26,16):leaf(46,88,-45,18,7)+leaf(54,86,40,18,7);
      hs.forEach(([x,y,s])=>g+=head(x,y,s,{n:5,len:12,w:6.5,shape:"point",back:big?1:0,disk:big?4:2.6,tilt:.85,rot:R()*40}))},
    crocus(){[[30,58,.9],[50,50,1],[70,60,.85]].forEach(([x,y,s])=>{g+=stem(x,y+12*s,x,99,0,2)+leaf(x-2,99,-8,30,3)+leaf(x+2,99,10,28,3);g+=cup(x,y,s*1.05)+`<path d="M${x} ${y+4} v-6 M${x-2} ${y+4} l-1 -5 M${x+2} ${y+4} l1 -5" stroke="${CC}" stroke-width="1.2"/>`})},
    tulip(){[[30,44,.95],[52,36,1.05],[72,48,.9]].forEach(([x,y,s])=>{g+=stem(x,y+12*s,x+3,99,2,2.2);g+=leaf(x+2,99,-14,34,6)});[[30,44,.95],[52,36,1.05],[72,48,.9]].forEach(([x,y,s])=>g+=cup(x,y,s))},
    dandelion(){g+=stem(36,46,44,99,-3,1.6)+stem(66,30,56,99,4,1.3);g+=leaf(40,96,-50,22,6)+leaf(56,96,50,20,6);
      g+=head(36,46,1,{n:30,len:13,w:1.6,shape:"thin",rings:3,tilt:.9});
      let pf="";for(let k=0;k<36;k++){const a=Math.PI*2/36*k;pf+=`<path d="M66 30 l${n1(Math.cos(a)*11)} ${n1(Math.sin(a)*11)}" stroke="#ffffff" stroke-width=".6" opacity=".9"/><circle cx="${n1(66+Math.cos(a)*11)}" cy="${n1(30+Math.sin(a)*11)}" r=".9" fill="#ffffff"/>`}
      g+=`<circle cx="66" cy="30" r="12" fill="#ffffff" opacity=".35"/>`+pf+`<circle cx="66" cy="30" r="2" fill="#c9c2a0"/>`},
    lavender(){[[30,18],[42,12],[56,14],[68,20],[48,24]].forEach(([x,y])=>{g+=stem(x,y,50,99,0,1.2);for(let t=0;t<9;t++){const yy=y+t*4,xx=x+(50-x)*t*4/87;g+=`<ellipse cx="${n1(xx-1.6)}" cy="${n1(yy)}" rx="2" ry="2.6" fill="${t%2?QF:PF}" ${OUT}/><ellipse cx="${n1(xx+1.6)}" cy="${n1(yy+1.5)}" rx="2" ry="2.6" fill="${PF}" ${OUT}/>`}});g+=leaf(44,96,-30,16,3)+leaf(56,96,30,16,3)},
    sage(){[[34,18],[52,14],[68,22]].forEach(([x,y])=>{g+=stem(x,y,50,80,0,1.6);for(let t=0;t<6;t++){const yy=y+t*6,xx=x+(50-x)*t*6/62;g+=`<path d="M${n1(xx)} ${n1(yy)} c-5 -1 -6 3 -3 5 c1 -2 3 -3 3 -5z" fill="${PF}" ${OUT}/><path d="M${n1(xx)} ${n1(yy+2)} c5 -1 6 3 3 5 c-1 -2 -3 -3 -3 -5z" fill="${QF}" ${OUT}/>`}});
      g+=`<g opacity=".95">${leaf(50,98,-60,26,10).replace(LF,"#8fae84")}${leaf(50,98,60,26,10).replace(LF,"#7d9e74")}${leaf(50,96,-15,22,9).replace(LF,"#9bbb90")}</g>`},
    rosemary(){[[20,36,40],[50,20,0],[80,34,-40]].forEach(([x,y,b])=>{g+=stem(x,y,50,99,b*.2,1.6);for(let t=0;t<14;t++){const tt=t/14,xx=x+(50-x)*tt,yy=y+(99-y)*tt;g+=needle(xx,yy,-2.4+R()*.3,6)+needle(xx,yy,-.7-R()*.3,6)}
      [[0,.08],[.12,.2],[.25,.32]].forEach(([a])=>{const xx=x+(50-x)*a,yy=y+(99-y)*a;g+=floret(xx+3,yy-2,3.2,5,PF,"#ffffff")})})},
    foxglove(){[[38,14],[64,22]].forEach(([x,y],k)=>{g+=stem(x,y,48+k*4,99,0,2);for(let t=0;t<7;t++){const yy=y+t*8,xx=x+(48+k*4-x)*t*8/80+3;g+=`<g transform="rotate(${-18+t} ${n1(xx)} ${n1(yy)})">${bell(xx,yy,.8+t*.04,t%2?QF:PF,.9)}</g>`+`<circle cx="${n1(xx)}" cy="${n1(yy+5)}" r=".9" fill="${mix(P,"#000000",.4)}"/>`}});g+=leaf(42,98,-60,24,9)+leaf(60,98,55,22,9)},
    goldenrod(){[[32,30],[50,22],[68,30]].forEach(([x,y])=>{g+=stem(x,y,50,99,0,1.6);for(let t=0;t<6;t++){const yy=y+t*5,xx=x+(50-x)*t*5/70;g+=`<path d="M${n1(xx)} ${n1(yy)} q6 -3 10 1" stroke="#7a9a3a" stroke-width=".8" fill="none"/>`+dots(xx+5,yy-1,5,2.4,9,1,[P,QF])}});g+=leaf(44,92,-50,18,4)+leaf(56,90,50,18,4)+leaf(50,80,-20,14,3)},
    beebalm(){[[34,40,.9],[62,32,1]].forEach(([x,y])=>g+=stem(x,y,50,99,0,2));g+=leaf(44,80,-60,16,7)+leaf(56,74,60,16,7)+leaf(50,90,0,14,6);
      [[34,40,.9],[62,32,1]].forEach(([x,y,s])=>{let h="";for(let k=0;k<16;k++){const a=-Math.PI+Math.PI*k/15;h+=`<path d="M${x} ${y} q${n1(Math.cos(a)*6*s)} ${n1(Math.sin(a)*8*s)} ${n1(Math.cos(a)*13*s)} ${n1(Math.sin(a)*10*s-2)}" stroke="${k%2?QF:P}" stroke-width="${n1(2*s)}" fill="none" stroke-linecap="round"/>`}g+=h+`<ellipse cx="${x}" cy="${y+2}" rx="${5*s}" ry="${3.5*s}" fill="${mix(P,"#000000",.35)}"/>`})},
    thistle(){[[34,40],[56,30],[70,48]].forEach(([x,y])=>{g+=stem(x,y+8,50,99,0,2);let h="";for(let i=0;i<16;i++)h+=`<path d="M${x} ${y+2} l${n1((i-7.5)*1.2)} -13" stroke="${i%2?QF:P}" stroke-width="2" stroke-linecap="round"/>`;
      g+=h+`<ellipse cx="${x}" cy="${y+6}" rx="7" ry="6.5" fill="#6d9a4c"/><path d="M${x-6} ${y+3} l12 5 M${x-6} ${y+8} l12 -5 M${x} ${y} v12" stroke="#3e6a2c" stroke-width=".8"/>`});g+=leaf(42,90,-60,20,6)+leaf(58,88,60,20,6)},
    catkin(){g+=`<path d="M6 30 C30 34 52 26 96 10 M40 30 C52 40 58 56 60 74" stroke="#6b4a2c" stroke-width="2.4" fill="none" stroke-linecap="round"/>`;
      [[18,32,20],[32,32,10],[48,27,-5],[64,22,-12],[80,16,-20],[50,44,30],[56,58,10]].forEach(([x,y,a])=>g+=`<g transform="rotate(${a} ${x} ${y})"><rect x="${x-3.2}" y="${y}" width="6.4" height="15" rx="3.2" fill="${PF}" ${OUT}/>${dots(x,y+7.5,2.6,6.5,10,.7,["#fff6b0",mix(P,"#000000",.2)])}</g>`)},
    bluebell(){g+=`<path d="M38 99 Q34 50 52 26 Q64 18 76 26" stroke="#4d8a38" stroke-width="2" fill="none"/>`+leaf(36,99,-20,36,5)+leaf(42,99,14,34,5);
      [[46,36],[54,28],[64,26],[73,30],[42,50],[40,64]].forEach(([x,y],k)=>g+=`<path d="M${x} ${y-3} v4" stroke="#4d8a38" stroke-width="1"/>`+bell(x,y,.9-k*.03,k%2?QF:PF,1.2))},
    lily(){g+=leaf(36,99,-14,62,15)+leaf(66,99,16,56,13);g+=`<path d="M52 99 Q48 52 58 28 Q66 20 74 24" stroke="#4d8a38" stroke-width="1.6" fill="none"/>`;
      [[57,32],[62,27],[68,25],[73,28],[54,42],[52,52],[51,62]].forEach(([x,y],k)=>g+=`<path d="M${x} ${y-3} q2 1 2 4" stroke="#4d8a38" stroke-width=".8" fill="none"/>`+`<g transform="translate(${x+2} ${y+1})"><path d="M-4 0 C-4 -4 4 -4 4 0 C4 3 2.5 5 3.2 6 Q0 5 -3.2 6 C-2.5 5 -4 3 -4 0Z" fill="${PF}" stroke="#c9d1bd" stroke-width=".5"/></g>`)},
    snowdrop(){[[32,40],[54,30],[72,44]].forEach(([x,y])=>{g+=`<path d="M${x} 99 Q${x+2} ${y+6} ${x-4} ${y-4} Q${x-6} ${y-6} ${x-8} ${y-2}" stroke="#4d8a38" stroke-width="1.6" fill="none"/>`+leaf(x,99,-8,30,3)+leaf(x+2,99,10,26,3);
      g+=`<g transform="translate(${x-8} ${y+1})"><path d="M0 0 C-6 4 -6 12 -2 15 C0 11 0 6 0 0Z M0 0 C6 4 6 12 2 15 C0 11 0 6 0 0Z" fill="${PF}" stroke="#c9d1bd" stroke-width=".5"/><path d="M0 0 C-2 5 -2 10 0 13 C2 10 2 5 0 0Z" fill="#ffffff" stroke="#b9cfa4" stroke-width=".5"/><path d="M-1.2 11 h2.4" stroke="#7fb05a" stroke-width="1"/><circle cx="0" cy="-1" r="1.6" fill="#6d9a4c"/></g>`})},
    honeysuckle(){g+=`<path d="M0 40 Q30 66 52 52 T100 40" stroke="#4d8a38" stroke-width="2" fill="none"/>`+leaf(20,52,-30,16,7)+leaf(62,52,200,16,7)+leaf(86,44,-20,14,6);
      [[34,50],[50,48],[74,44]].forEach(([x,y])=>{for(let k=0;k<6;k++){const a=-150+k*24;g+=`<g transform="rotate(${a} ${x} ${y})"><path d="M${x} ${y} L${x+16} ${y-1.4} q4 -1 5 -4 M${x+16} ${y-1.4} q3 2 5 4" stroke="${k%2?Q:P}" stroke-width="2.2" fill="none" stroke-linecap="round"/></g>`}g+=`<circle cx="${x}" cy="${y}" r="2.2" fill="${mix(Q,"#000000",.2)}"/>`})},
    linden(){g+=`<path d="M0 22 Q40 30 100 16" stroke="#6b4a2c" stroke-width="2.6" fill="none"/>`;
      [[18,26],[44,28],[72,22]].forEach(([x,y])=>{g+=leaf(x,y,160,26,15);g+=`<path d="M${x+6} ${y+2} q-2 12 4 22" stroke="#9ab066" stroke-width="1.2" fill="none"/><path d="M${x+6} ${y+6} q10 6 6 24 q-8 -10 -6 -24z" fill="#cfdc95" opacity=".85"/>`;
        [[0,0],[-4,4],[4,4],[-2,9],[3,9]].forEach(([dx,dy])=>g+=floret(x+10+dx,y+26+dy,3.4,5,PF,"#d9c64a"))})},
    heather(){for(let k=0;k<6;k++){const x=16+k*14,y=26+R()*16;g+=`<path d="M${n1(x)} ${n1(y)} Q${n1(x+6)} ${n1((y+99)/2)} 50 99" stroke="#6a7d3a" stroke-width="1.2" fill="none"/>`;for(let t=0;t<9;t++){const tt=t/16,xx=x+(50-x)*tt*tt,yy=y+(99-y)*tt;g+=`<circle cx="${n1(xx-1.5)}" cy="${n1(yy)}" r="1.8" fill="${t%2?QF:PF}" ${OUT}/><circle cx="${n1(xx+1.6)}" cy="${n1(yy+1.5)}" r="1.6" fill="${PF}" ${OUT}/>`}}},
    lilac(){g+=stem(36,58,48,99,0,2.4)+stem(64,50,52,99,0,2.4)+leaf(40,78,-70,22,13)+leaf(60,74,70,22,13)+leaf(50,90,0,18,10);
      [[36,58,.9],[64,50,1]].forEach(([x,y,s])=>{for(let t=0;t<34;t++){const tt=R(),yy=y-tt*36*s,wid=(1-tt)*12*s+2;g+=floret(x+(R()*2-1)*wid,yy+R()*4,2.6*s,4,R()<.5?PF:QF,"#f4e3f6")}})},
    rhodo(){g+=leaf(20,74,-70,28,11)+leaf(80,74,70,28,11)+leaf(34,88,-35,26,10)+leaf(66,88,35,26,10)+leaf(50,90,0,22,9);
      [[36,46,1],[64,40,1.05]].forEach(([x,y,s])=>{const pts=[];for(let t=0;t<11;t++){const a=Math.PI*(1.05+t/10*.9),r=t%2?9:14;pts.push([x+Math.cos(a)*r*s,y+Math.sin(a)*r*s*.8+8])}pts.push([x,y],[x-5,y+5],[x+5,y+5]);
        pts.forEach(([px,py])=>g+=`<g transform="translate(${n1(px)} ${n1(py)})">${ring(5,6.5*s,4*s,R()*70,R()<.5?PF:QF,"round")}<circle r="${n1(1.3*s)}" fill="${mix(P,"#000000",.35)}"/></g>`)})},
    mint(){[[36,20],[60,26]].forEach(([x,y])=>{g+=stem(x,y,50,99,0,2);for(let t=0;t<3;t++){const yy=y+t*12,xx=x+(50-x)*t*12/80;g+=dots(xx,yy,4,3,14,1.2,["#ffffff","#f1eefa"]);g+=`<g opacity=".9">${leaf(xx,yy+5,-75,14,8)}${leaf(xx,yy+5,75,14,8)}</g>`}});
      g+=leaf(42,92,-55,22,13)+leaf(58,92,55,22,13)},
    thyme(){g+=`<ellipse cx="50" cy="84" rx="44" ry="18" fill="#6f9a4e" opacity=".55"/>`;for(let k=0;k<80;k++){const x=8+R()*84,y=70+R()*26;g+=`<ellipse cx="${n1(x)}" cy="${n1(y)}" rx="1.4" ry=".8" fill="#4f7d3a" transform="rotate(${n1(R()*180)} ${n1(x)} ${n1(y)})"/>`}
      for(let k=0;k<18;k++){const x=10+R()*80,y=58+R()*24;g+=`<path d="M${n1(x)} ${n1(y+8)} v-6" stroke="#5a7d3a" stroke-width=".8"/>`+floret(x,y,3.4,4,R()<.6?PF:QF,"#fbeefc")}},
    chives(){[[28,30],[46,22],[62,32],[76,40]].forEach(([x,y])=>{g+=`<path d="M${x} ${y+6} Q${x+1} 70 ${48+x*.05} 99" stroke="#4d8a38" stroke-width="1.8" fill="none"/>`;let h="";for(let k=0;k<30;k++){const a=R()*Math.PI*2,r=R()*6.5;h+=`<path d="M${x} ${y} l${n1(Math.cos(a)*r)} ${n1(Math.sin(a)*r)}" stroke="${k%2?QF:P}" stroke-width="2.4" stroke-linecap="round"/>`}g+=`<circle cx="${x}" cy="${y}" r="7" fill="${QF}"/>`+h});
      for(let k=0;k<5;k++)g+=`<path d="M${40+k*5} 99 Q${38+k*6} 66 ${34+k*8} ${46+R()*10}" stroke="#5c9a40" stroke-width="1.4" fill="none"/>`},
    mustard(){for(let k=0;k<7;k++){const x=14+k*12,y=24+R()*22;g+=stem(x,y,50,99,0,1.1);for(let j=0;j<5;j++)g+=floret(x+(R()*10-5),y+(R()*10-4),3.4,4,j%2?QF:PF)}g+=leaf(40,92,-60,18,7)+leaf(60,92,60,18,7)},
    yarrow(){[[30,40,.9],[60,30,1],[72,52,.75]].forEach(([x,y,s])=>{g+=stem(x,y+4,50,99,0,1.6);for(let k=0;k<6;k++)g+=`<path d="M${x} ${y+8*s} L${n1(x+(k-2.5)*4*s)} ${y}" stroke="#7a9a3a" stroke-width=".7"/>`;
        for(let k=0;k<16;k++)g+=floret(x+(R()*2-1)*12*s,y+(R()*2-1)*3*s,3*s,5,PF,"#efe6b8")});
      for(let k=0;k<6;k++)g+=`<path d="M${44+k*3} 99 q${-6+k*2} -14 ${-10+k*4} -24" stroke="#5c8a3a" stroke-width="2.4" stroke-dasharray="1 1.2" fill="none"/>`},
    forgetmenot(){for(let k=0;k<5;k++){const x=18+k*16,y=34+R()*20;g+=stem(x,y,50,99,0,1.1);for(let j=0;j<5;j++){const fx=x+(R()*14-7),fy=y+(R()*12-6);g+=`<g transform="translate(${n1(fx)} ${n1(fy)})">${ring(5,4.6,3.4,R()*60,j%2?QF:PF,"round")}<circle r="1.3" fill="${CC}"/><circle r=".5" fill="#ffffff"/></g>`}}g+=leaf(42,92,-55,18,7)+leaf(58,92,55,18,7)},
    clover(){g+=`<ellipse cx="50" cy="90" rx="42" ry="12" fill="#6f9a4e" opacity=".35"/>`;
      [[22,86],[78,84],[50,92],[36,94],[64,94]].forEach(([x,y])=>{for(let k=0;k<3;k++)g+=`<g transform="translate(${x} ${y}) rotate(${k*120})"><path d="M0 0 C-4 -2 -5 -8 0 -8 C5 -8 4 -2 0 0Z" fill="${LF}"/><path d="M-2 -6 q2 -1 4 0" stroke="#e8f4dc" stroke-width=".6" fill="none" opacity=".8"/></g>`});
      [[32,46,1],[60,38,1.1],[72,60,.8]].forEach(([x,y,s])=>{g+=stem(x,y+6,50,99,0,1.4);for(let k=0;k<40;k++){const a=R()*Math.PI*2,r=Math.sqrt(R())*8*s;const xx=x+Math.cos(a)*r,yy=y+Math.sin(a)*r*.9;g+=`<ellipse cx="${n1(xx)}" cy="${n1(yy)}" rx="${n1(1.1*s)}" ry="${n1(2.4*s)}" fill="${yy>y+2*s?QF:PF}" transform="rotate(${n1(Math.atan2(yy-y,xx-x)*180/Math.PI+90)} ${n1(xx)} ${n1(yy)})"/>`}})},
  };
  (D[kind]||D.daisy)();
  // a bee visiting
  const bx=14+R()*62, by=8+R()*16;
  g+=`<g transform="translate(${n1(bx)} ${n1(by)}) scale(.55)">${I.bee(24).replace(/<\/?svg[^>]*>/g,"")}</g>`;
  return `<svg viewBox="0 0 100 100" preserveAspectRatio="xMidYMid slice" aria-hidden="true"><defs>${defs}</defs>${g}</svg>`;
}

// ---------- award medal ----------
const MEDAL=`<svg class="medal" viewBox="0 0 40 44" aria-hidden="true"><path d="M13 2h6l3 10h-6zM27 2h-6l-3 10h6z" fill="#3f86c4"/><path d="M20 12l13 7.5v15L20 42 7 34.5v-15z" fill="#f2b81c" stroke="#a6740e" stroke-width="1.6"/><path d="M20 18l8.5 5v10L20 38l-8.5-5V23z" fill="none" stroke="#a6740e" stroke-width="1.2" opacity=".7"/></svg>`;

// ---------- hive mat: one woven honeycomb ----------
// Level LVL (1-6), Nectar and Pollen 0-7, HOME bees resting at the hive. Returns {vb, g} for an <svg>.
const strip=s=>s.replace(/<\/?svg[^>]*>/g,"");
function hiveBoard(LVL,NEC,POL,HOME){
  const LAD=BeeCards.LEVELS.map(l=>[l.name,l.cost,l.dice,l.bees,l.points]);
  // pointy-top hexes on axial coordinates (q,r); the hive is at (0,0)
  const S=26, W=Math.sqrt(3)*S, px=(q,r)=>[W*(q+r/2),1.5*S*r];
  const hexPts=(x,y,s)=>[0,1,2,3,4,5].map(k=>{const a=Math.PI/3*k+Math.PI/6;return (x+s*Math.cos(a)).toFixed(1)+","+(y+s*Math.sin(a)).toFixed(1)}).join(" ");
  const dist=(q,r)=>Math.max(Math.abs(q),Math.abs(r),Math.abs(q+r));
  const cells=[]; // {q,r,kind,...}
  // ring of 2 around the hive: 12 cells, sorted by screen angle
  const ring2=[];for(let q=-2;q<=2;q++)for(let r=-2;r<=2;r++)if(dist(q,r)===2){const [x,y]=px(q,r);ring2.push({q,r,a:(Math.atan2(y,x)*180/Math.PI+360)%360});}
  ring2.forEach(c=>{
    const a=Math.round(c.a);
    if(a>=150&&a<=330){c.kind="res";c.v=(a-150)/30+1;}      // 1 at lower left, over the top, 7 at upper right
    else if(a===120){c.kind="keyN";} else if(a===90){c.kind="keyP";}
    else if(a===60){c.kind="makes";} else c.kind="cap";
    cells.push(c);});
  // inner hive cells
  for(let q=-1;q<=1;q++)for(let r=-1;r<=1;r++)if(dist(q,r)<=1)cells.push({q,r,kind:"hive"});
  // level rows curve along the right side: points, dice, bees, cost (inside to outside)
  LAD.forEach(([n,c,d,b,p],i)=>{const lv=i+1, r=3-lv, q0=Math.min(2,2-r)+1;
    const st=lv<LVL?"done":lv===LVL?"cur":lv===LVL+1?"next":"later";
    ["pts","dice","bees","cost"].forEach((k,j)=>cells.push({q:q0+j,r,kind:k,lv,st,val:[p,d,b,c][j],name:n}));});

  // bounds
  let x0=1e9,x1=-1e9,y0=1e9,y1=-1e9;cells.forEach(c=>{const [x,y]=px(c.q,c.r);x0=Math.min(x0,x-W/2);x1=Math.max(x1,x+W/2);y0=Math.min(y0,y-S);y1=Math.max(y1,y+S);});
  const pad=8; let g="";
  const T=(x,y,t,sz,fill,wt=800)=>`<text x="${x.toFixed(1)}" y="${y.toFixed(1)}" text-anchor="middle" dominant-baseline="central" font-family="'Bricolage Grotesque',sans-serif" font-weight="${wt}" font-size="${sz}" fill="${fill}">${t}</text>`;
  const icon=(svg,x,y,s,vb)=>`<g transform="translate(${(x-s/2).toFixed(1)} ${(y-s/2).toFixed(1)}) scale(${(s/vb).toFixed(3)})">${strip(svg)}</g>`;
  const pip=(x,y)=>`<rect x="${x-4.5}" y="${y-4.5}" width="9" height="9" rx="2" fill="#fff" stroke="#6b4a10" stroke-width="1.4"/>`;
  const WAX="#f3dfa6", HONEY="#f2b81c", CREAM="#fff6dc", DARK="#2a1804";

  cells.forEach(c=>{const [x,y]=px(c.q,c.r); let fill=WAX, stroke="none", extra="", dash="";
    switch(c.kind){
      case "hive": fill="#d9962a"; break;
      case "cap": fill="#e7b34a"; extra=`<polygon points="${hexPts(x,y,S*.55)}" fill="#f2c45e" opacity=".8"/>`; break;
      case "res": {const n=c.v===NEC,p=c.v===POL; fill=n||p?CREAM:"#f7c95a"; stroke="#7d4c06";
        extra=`<text x="${x.toFixed(1)}" y="${(y+(n||p?-7:1)).toFixed(1)}" text-anchor="middle" dominant-baseline="central" font-family="'Bricolage Grotesque',sans-serif" font-weight="800" font-style="italic" font-size="${n||p?18:24}" fill="${n||p?"#3a2306":"#8a560a"}" transform="skewX(-8)" style="transform-box:fill-box;transform-origin:center">${c.v}</text>`;
        if(n&&p)extra+=icon(I.nectar(),x-8,y+9,14,16)+icon(I.pollen(),x+8,y+9,14,16);
        else if(n)extra+=icon(I.nectar(),x,y+9,16,16); else if(p)extra+=icon(I.pollen(),x,y+9,16,16);
        break;}
      case "keyN": fill=CREAM; extra=icon(I.nectar(),x,y-8,15,16)+T(x,y+9,"reroll",9,"#3a2306",600); break;
      case "keyP": fill=CREAM; extra=icon(I.pollen(),x,y-8,15,16)+T(x,y+9,"follow",9,"#3a2306",600); break;
      case "makes": fill="#3f86c4"; extra=icon(I.nectar(18,"#fff"),x,y-7,16,16)+T(x,y+10,"home",9,"#fff",600); break;
      default: { // level rows
        const done=c.st==="done"||c.st==="cur", cur=c.st==="cur";
        if(c.kind==="pts"){fill=done?DARK:"#5a3a10";extra=`<circle cx="${x}" cy="${y}" r="${S*.6}" fill="none" stroke="${done?"#ffd968":"#a0782c"}" stroke-width="1.5"/>`+T(x,y,c.val,16,done?"#ffd968":"#d8b46a");}
        else if(c.kind==="dice"){fill=done?CREAM:WAX;extra=pip(x,y-9)+T(x,y+8,c.val,15,done?"#3a2306":"#a07a32");}
        else if(c.kind==="bees"){fill=done?CREAM:WAX;extra=icon(I.bee(),x,y-8,17,24)+T(x,y+9,c.val,15,done?"#3a2306":"#a07a32");}
        else {fill=done?HONEY:"#ead7a4";extra=T(x,y,c.val??"★",c.val==null?17:18,done?"#3a2306":"#8a6a2c");}
        if(cur)stroke="#fff";
        if(c.st==="next")dash=`stroke="#fff6dc" stroke-width="2" stroke-dasharray="4 3"`;
      }}
    g+=`<g>${c.kind==="cost"||c.kind==="pts"?`<title>${c.name}: ${c.kind==="cost"?(c.val?`costs ${c.val}`:"start"):`${c.val} points`}</title>`:""}<polygon points="${hexPts(x,y,S*.93)}" fill="${fill}" ${dash||(stroke!=="none"?`stroke="${stroke}" stroke-width="2.5"`:"")}/>${extra}</g>`;
  });
  // the skep drawn over the 7 hive cells, with bees resting on it
  const hb=[[22,54],[34,48],[40,36],[38,22],[30,8]];
  let sk=`<ellipse cx="0" cy="${S*1.95}" rx="${W*1.2}" ry="6" fill="#5a3606" opacity=".35"/>`;
  hb.forEach(([yy,w],k)=>{const y=S*1.75-k*S*.62;sk+=`<rect x="${-w*1.05}" y="${y-S*.5}" width="${w*2.1}" height="${S*.62}" rx="${S*.31}" fill="${k%2?"#e8b64a":"#f0c45a"}" stroke="#9a6410" stroke-width="2"/>`});
  sk+=`<path d="M-11 ${S*1.9} v-8 a11 10 0 0 1 22 0 v8z" fill="#3a2306"/>`;
  [[-24,-2],[24,-2],[0,-22],[-18,18]].slice(0,HOME).forEach(([bx,by])=>{sk+=icon(I.bee(),bx,by,30,24)});
  g+=`<g transform="translate(0 -10) scale(1.14)">${sk}</g>`;
  // queen crown on the current level's cost cell
  const cur=cells.find(c=>c.kind==="cost"&&c.st==="cur"); if(cur){const [x,y]=px(cur.q,cur.r);g+=icon(I.crown(),x+W*.38,y-S*.7,22,24);}
  return {vb:`${(x0-pad).toFixed(1)} ${(y0-pad).toFixed(1)} ${(x1-x0+2*pad).toFixed(1)} ${(y1-y0+2*pad).toFixed(1)}`, g};
}

root.BeeArt = { I, comb, flower, MEDAL, hiveBoard, strip, mix };
})(window);
