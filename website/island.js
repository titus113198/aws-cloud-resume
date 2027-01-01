(() => {
  // Small isometric lab drawn on a low-resolution pixel grid.
  const view=document.querySelector('.hero canvas')
  const screen=view.getContext('2d')
  // Keep the moving lights behind the workstation and foreground trees.
  // Both layers use the same small pixel grid as the visible canvas.
  function layer(){
   const canvas=document.createElement('canvas')
   canvas.width=view.width
   canvas.height=view.height
   return canvas.getContext('2d')
  }
  const island=layer(), foreground=layer()
  const lights=[]
  let ctx=screen
  const ink='#151c47', deep='#184e46', leaf='#7c4cf9', lime='#99c94f', mint='#9afed4'
  // Moonlit surfaces retain the original geometry and pixel edges.
  const nightPalette = {
   '#151c47':'#070d24', '#184e46':'#11655e', '#7c4cf9':'#94afff',
   '#90b8ef':'#46589a', '#e4edff':'#6270c7', '#fff':'#8398e7',
   '#438b49':'#127661', '#176151':'#0d4048', '#92c64a':'#50d5a1',
   '#a6ce5c':'#226567', '#8cba47':'#185559', '#cbe871':'#30877c',
   '#689b3c':'#136d61', '#377341':'#123f51', '#83ba3d':'#26877a', '#519542':'#1b6263',
   '#483a8d':'#2a2565', '#231b56':'#18163d', '#6951be':'#4632a1', '#382572':'#32227e',
   '#322767':'#1e194b', '#181441':'#120e38', '#8434ff':'#9b58ff', '#bc7bff':'#d5a6ff',
   '#8f9cf1':'#617de8', '#2d3c8c':'#213374', '#2d1e5c':'#21134f',
   '#984aff':'#b56cff', '#4c67a7':'#598eff', '#9afed4':'#63ffd8',
   '#f1d38b':'#8992bd', '#b98a51':'#4f5996', '#ae8747':'#3d4676', '#ac974d':'#234660',
   '#e5c38b':'#777bb6', '#ad854d':'#555480', '#866049':'#302e60',
   '#d4bc85':'#9792db', '#fff0c5':'#d1caff', '#0a4541':'#045558',
   '#2e90fa':'#265fdf', '#3573df':'#2554c4', '#56cafa':'#48daff', '#2c51d2':'#4729bb',
   '#763bed':'#c592ff', '#a5d3ff':'#758aff'
  }
  let night, seed
  function random(){seed=seed*16807%2147483647;return seed/2147483647}
  function dot(x,y,c,w=1,h=1){ctx.fillStyle=night ? nightPalette[c] || c : c;ctx.fillRect(Math.round(x),Math.round(y),w,h)}
  function line(x,y,X,Y,c){
   const n=Math.max(Math.abs(X-x),Math.abs(Y-y),1)
   for(let i=0;i<=n;i++)dot(x+(X-x)*i/n,y+(Y-y)*i/n,c)
  }
  function box(x,y,w,h,z,top,left,right,edge=ink){
   for(let i=-w;i<=w;i++){
   let d=Math.abs(i)/2,u=y-w/2+d,v=y+w/2-d
   dot(x+i,u,top,1,Math.ceil(w-2*d)+1)
   dot(x+i,v,i<0?left:right,1,h)
   dot(x+i,u,edge);dot(x+i,v,edge);dot(x+i,v+h,edge)
   }
   for(let i of [-w,0,w])dot(x+i,y+(w-Math.abs(i))/2,edge,1,h)
  }
  function cloud(x,y){
   for(let [a,b,w,h] of [[0,0,42,4],[4,-4,33,5],[9,-8,14,6],[13,-12,9,5],[22,-6,8,5],[36,-2,4,4]]){
   dot(x+a,y+b,'#90b8ef',w,h);dot(x+a+1,y+b-1,'#fff',w-2,h-1)
   }
   dot(x+6,y,'#e4edff',28,2)
  }
  function pine(x,y,s){
   dot(x-2,y-9,ink,5,10);dot(x-1,y-9,'#ad6e38',2,9)
   for(let k=0;k<3;k++){
   let w=s-2*k,b=y-5-k*Math.round(s*.77)
   for(let i=-w;i<=w;i++){
   let h=Math.round((w-Math.abs(i))*1.65)+2
   let v=b-Math.round(Math.abs(i)/3)-h
   dot(x+i,v,ink,1,h)
   if(h>3)dot(x+i,v+1,i<0?'#438b49':'#176151',1,h-3)
   if(i<0&&h>4)dot(x+i,v+1,'#92c64a',1,2+Math.floor(random()*3))
   if(h>7&&random()<.4)dot(x+i,v+5,deep,1,2)
   }
   }
  }
  function rack(x,y,w,h){
   box(x,y,w,h,0,'#8f9cf1','#2d3c8c','#2d1e5c')
   for(let j=0;j<5;j++)line(x-10+j*3,y-1+j*1.5,x-3+j*3,y-4+j*1.5,'#4b4097')
   for(let i=2;i<w-1;i++){
   let a=y+i/2
   dot(x-w+i,a+1,'#9ecaff',1,2)
   for(let j=5;j<h-3;j+=8){
   dot(x-w+i,a+j,'#0c1440',1,7)
   dot(x-w+i,a+j,'#626ada')
   if(i<7&&i%2)lights.push({x:x-w+i,y:a+j+3,phase:j+i})
   if(i>8&&i%2)dot(x-w+i,a+j+2,'#4c67a7',1,3)
   }
   if(i===w-2||i===2)dot(x+i,y+(w-i)/2+2,'#984aff',1,h-4)
   if(i%3===0)dot(x+i,y+(w-i)/2+6,'#170f39',1,h-12)
   }
  }
  // Faceted amethyst in the rock beneath the lab.
  function crystal(x,y,h){
   for(let i=-3;i<=3;i++){
    const edge=Math.abs(i)
    dot(x+i,y-h+edge,ink,1,h-2*edge)
    if(edge<3)dot(x+i,y-h+edge+1,i<0?'#bc7bff':i===0?'#e4c9ff':'#8434ff',1,h-2*edge-2)
   }
  }
  function halo(x,y,r,color){
   const glow=ctx.createRadialGradient(x,y,0,x,y,r)
   glow.addColorStop(0,color)
   glow.addColorStop(1,'transparent')
   ctx.fillStyle=glow
   ctx.fillRect(x-r,y-r,r*2,r*2)
  }
  function sky(t){
   for(let i=0;i<92;i++){
    const x=(i*83+11)%238, y=(i*43+i*i+5)%159
    const twinkle=(t+i*7)%29
    dot(x,y,twinkle<4?'#f9fcff':i%2?'#536ac0':'#8068c2')
    if(twinkle<3 && i%5===0)dot(x-1,y,'#adefff',3)
   }
   // Blend the glow directly with the moving stars before drawing the crescent.
   halo(53,29,27,'#7a98ff66')
  }
  function moon(){
   // A cutout crescent, with the transparent sky showing through.
   for(let y=-13;y<=13;y++) for(let x=-13;x<=13;x++){
    if(x*x+y*y<=169 && (x-6)**2+(y+5)**2>140)
     dot(53+x,29+y,x*x+y*y>130?'#b9d9ff':'#fff5c8')
   }
  }
  function illuminate(t){
   ctx.save()
   ctx.globalCompositeOperation='lighter'
   halo(121,18,25,'#507ffe4d')
   halo(94,94,18,'#13edbc65')
   halo(151,151,21,'#188dff55')
   for(const [x,y] of [[84,140],[180,130],[131,83],[155,90]])halo(x,y,14,'#9826ff65')
   for(const [x,y] of [[91,61],[91,86],[124,81],[124,97]])halo(x,y,6,'#35ffbb40')
   for(const [i,x,y] of [[0,60,91],[1,163,104],[2,113,129],[3,186,81],[4,73,66],[5,43,126]]){
    const dx=x+Math.sin(t/6+i*7)*3,dy=y+Math.cos(t/9+i*3)*4
    dot(dx,dy,'#fff6a5')
    halo(dx,dy,4,'#dec03d66')
   }
   ctx.restore()
  }
  // Rebuild static pixels only when the palette changes.
  function paintLayers(){
   night=document.documentElement.dataset.theme==='dark'
   seed=811
   lights.length=0
   ctx=island
   ctx.clearRect(0,0,view.width,view.height)
   if(night)moon()
   cloud(10,54);cloud(177,35)
   if(!night)cloud(46,23)
   for(let [x,y] of [[27,89],[159,18],[213,65],[84,12],[197,136],[49,149]]){
   dot(x-2,y,leaf,5);dot(x,y-2,leaf,1,5);dot(x,y,'#fff')
   }
   box(120,114,91,22,0,'#483674','#483a8d','#231b56')
   for(let i=-90;i<=90;i++){
   let a=160-Math.abs(i)/2
   dot(120+i,a,i<0?'#6951be':'#382572',1,5+Math.floor(random()*8))
   for(let k=0;k<3;k++)dot(120+i,a+random()*19,i<0?'#322767':'#181441',1,2)
   }
   box(120,107,92,7,0,'#a6ce5c','#689b3c','#377341')
   for(let i=-91;i<92;i++){
   let v=153-Math.abs(i)/2
   dot(120+i,v+1,i<0?'#83ba3d':'#519542',1,Math.floor(random()*7))
   for(let j=0;j<5;j++)dot(120+i,v-random()*(91-Math.abs(i)),random()<.5?'#cbe871':'#8cba47',2)
   }
   for(let i=0;i<22;i++){
   let x=147+i,y=153-(x-120)/2
   dot(x,y-15,'#2e90fa',1,16);dot(x,y,'#acece4',1,2)
   dot(x,y+2,['#3573df','#56cafa','#2c51d2'][i%3],1,24)
   dot(x,y+25,'#a0e4e7',1,Math.round(random()*5))
   }
   for(let i=0;i<5;i++)box(109-i*7,122+i*4,7,1,0,'#f1d38b','#b98a51','#ae8747','#ac974d')
   crystal(79,145,13);crystal(85,149,17);crystal(91,151,11)
   crystal(177,139,15);crystal(183,135,10)
   pine(153,89,14);pine(175,104,10);pine(69,101,13)
   rack(110,45,23,50);rack(140,66,19,43)
   for(let i=0;i<23;i++)if(i%4<2)dot(121,25+i,deep)
   ctx=foreground
   ctx.clearRect(0,0,view.width,view.height)
   pine(49,112,8);pine(190,112,8)
   // Workstation with a phosphor display
   box(99,102,18,14,0,'#e5c38b','#ad854d','#866049')
   dot(81,81,ink,32,24);dot(82,80,ink,30,26)
   dot(83,82,'#d4bc85',28,22);dot(83,82,'#fff0c5',27,2)
   dot(85,85,ink,23,15);dot(86,86,'#0a4541',21,13)
   line(89,89,92,92,mint);line(92,92,89,95,mint)
   dot(103,102,deep,4)
   dot(82,108,ink,23,5);dot(83,109,'#ffe6af',21,3)
   for(let i=84;i<104;i+=3)dot(i,109,'#877d61',2,2)
   // Connected cloud
   for(let [x,y,w,h] of [[99,15,44,11],[103,11,34,12],[110,6,19,10],[114,3,11,6],[136,13,5,9],[97,18,47,5]]){
   dot(x-1,y-1,ink,w+2,h+2)
   }
   for(let [x,y,w,h] of [[99,15,44,11],[103,11,34,12],[110,6,19,10],[114,3,11,6],[136,13,5,9],[97,18,47,5]])dot(x,y,night?'#dbe6ff':'#fff',w,h)
   dot(100,23,'#a5d3ff',42,3);dot(130,20,'#a5d3ff',12,3);dot(139,17,'#a5d3ff',3,4)
   pine(132,141,9);pine(66,121,7)
   for(let [x,y] of [[75,125],[117,139],[177,119],[109,134],[58,114],[141,133]]){
   dot(x,y,deep,1,4);dot(x-1,y-1,'#fff',3,3);dot(x,y,'#9861f6')
   }
   ctx=screen
  }
  function frame(t){
   ctx.clearRect(0,0,view.width,view.height)
   if(night)sky(t)
   ctx.drawImage(island.canvas,0,0)
   for(let i=0;i<22;i++){
    const x=147+i, y=153-(x-120)/2
    dot(x,y+3+(t*2+i*7)%18,'#d4fff7',1,4)
   }
   for(const light of lights)
    dot(light.x,light.y,(light.phase+t)%5?mint:'#de7dff',1,2)
   dot(120,25+t%21,'#763bed',3,3)
   ctx.drawImage(foreground.canvas,0,0)
   if(t%6<4)dot(95,95,mint,5)
   if(night)illuminate(t)
  }

  const miniature=document.querySelector('.mini-page canvas')
  const motion=matchMedia('(prefers-reduced-motion: reduce)')
  let tick=0
  function renderScene(){
   paintLayers()
   frame(tick)
   view.setAttribute('aria-label', (night?'Moonlit':'Daytime')+' pixel-art server lab on a floating island with pine trees and a waterfall')
   const small=miniature.getContext('2d')
   small.clearRect(0,0,miniature.width,miniature.height)
   small.drawImage(view,0,0)
  }
  renderScene()
  new MutationObserver(renderScene).observe(document.documentElement,{attributes:true,attributeFilter:['data-theme']})
  const control=document.querySelector('#motion')
  let timer, paused=false, visible=false
  function updateMotion(){
   clearInterval(timer)
   control.hidden=motion.matches
   if(visible && !paused && !motion.matches && !document.hidden)
    timer=setInterval(()=>frame(++tick),170)
  }
  control.onclick=()=>{
   paused=!paused
   control.title=paused?'Resume island animation':'Pause island animation'
   control.setAttribute('aria-label',control.title)
   control.querySelector('path').setAttribute('d',paused?'M3 1l11 7-11 7z':'M3 2h4v12H3zm6 0h4v12H9z')
   updateMotion()
  }
  new IntersectionObserver(entries=>{
   visible=entries[entries.length-1].isIntersecting
   updateMotion()
  }).observe(view)
  motion.addEventListener('change',updateMotion)
  document.addEventListener('visibilitychange',updateMotion)
})()
