'use strict';
const $ = (selector, root = document) => root.querySelector(selector);
const device = $('#device'), surface = $('#surface'), overlay = $('#overlay');
const esc = value => String(value ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
const clamp = (v, lo, hi) => Math.max(lo, Math.min(v, hi));
const uid = () => Math.random().toString(36).slice(2) + Date.now().toString(36);
const asset = name => window.ED_ASSETS?.[name] || 'assets/' + name;
const symbols = {
 plus:'<path d="M12 3v18M3 12h18" stroke-width="4"/>',
 bolt:'<path d="m12 1 9 4v6c0 6-5 10-9 12-4-2-9-6-9-12V5z"/><path fill="currentColor" stroke="none" d="m14 3-7 10h5l-2 7 8-12h-6z"/>',
 bag:'<path d="M4 8h16l1.5 14h-19z" fill="currentColor"/><path d="M8 9V6a4 4 0 0 1 8 0v3"/><path fill="white" stroke="none" d="m12 11 1 2.7 3 .2-2.4 1.8.8 2.8-2.4-1.7-2.4 1.7.9-2.8-2.4-1.8 3-.2z"/>',
 music:'<path fill="currentColor" d="M8 6v12c-3-2-7 0-6 3s8 2 8-2V9l10-3v9c-3-1-7 1-6 4s8 2 8-2V2z"/>',
 folder:'<path fill="currentColor" d="M2 6h7l2 2h11v13H2z"/><path d="M2 6V4h7l2 2"/><circle cx="19" cy="7" r="4" fill="white"/><circle cx="19" cy="7" r="1.3"/>',
 phone:'<rect x="7" y="2" width="10" height="20" rx="1.5" fill="#ecc3da"/><path d="m4 9-3 3 3 3m16-6 3 3-3 3"/>',
 scissors:'<circle cx="5.4" cy="6" r="3.6"/><circle cx="5.4" cy="18" r="3.6"/><path d="m8 8 14 12-6-1-8-7m0 4L22 3l-6 1-6 5" fill="currentColor"/>',
 trash:'<path d="M4 5h16M9 3h6"/><path fill="currentColor" d="M6 8h12l-1 13H7z"/><path d="M12 9v7m-2-2 2 2 2-2" stroke="white" stroke-width="1.4"/>',
 share:'<path d="M8 11H4v10h16V11h-4M12 15V2m-4 4 4-4 4 4"/>',search:'<circle cx="10" cy="10" r="7"/><path d="m15 15 7 7"/>',
 gear:'<path fill="currentColor" d="m10 2-.6 2.8-2 .8L5 4.2 2.5 7l1.6 2.4-.7 2-2.4.7.5 3.3 2.7.4 1.3 2-1 2.5 3.1 1.6 1.9-2 2.5.1 1.7 2 3.1-1.5-.6-2.8 1.6-1.8 2.6-.2.9-3.3-2.5-1.3-.5-2.1 1.7-2.1-2.2-2.7-2.7 1.1-2.2-.9L13.8 2z"/><circle cx="11.8" cy="12.4" r="3.8" fill="white" stroke="none"/>',
 cloud:'<path d="M7 20H6a5 5 0 0 1-1-10 7 7 0 0 1 14-1 5.5 5.5 0 0 1-1 11h-2M12 11v10m-4-4 4 4 4-4"/>',
 help:'<path d="M7 7c0-6 11-6 11 0 0 4-6 5-6 9" stroke-width="3"/><circle cx="12" cy="21" r="1.4" fill="currentColor"/>',
 info:'<circle cx="12" cy="12" r="10"/><path d="M12 11v7m-2 0h4"/><circle cx="12" cy="7" r="1" fill="currentColor"/>',
 copy:'<path d="M7 7V3h9l4 4v13H7z"/><path d="M16 3v5h4M4 8v14h12"/>',
 play:'<path stroke="none" fill="currentColor" d="M5 1.5 21 12 5 22.5z"/>', pause:'<path fill="currentColor" stroke="none" d="M5 3h5v18H5zm9 0h5v18h-5z"/>',
 x:'<path d="m5 5 14 14M19 5 5 19" stroke-width="3"/>', left:'<path d="m15 4-8 8 8 8" stroke-width="3.8"/>',right:'<path d="m9 4 8 8-8 8" stroke-width="3.8"/>',down:'<path d="m4 8 8 8 8-8" stroke-width="3"/>',up:'<path d="m4 16 8-8 8 8" stroke-width="3"/>',
 camera:'<path d="M2 7h5l2-3h6l2 3h5v14H2z"/><circle cx="12" cy="13" r="4.5"/>',
 qr:'<path d="M2 2h7v7H2zm13 0h7v7h-7zM2 15h7v7H2z"/><path d="M5 5h1m12 0h1M5 18h1m6-16v5m0 3v4h4v3h-4v5m6-11v3h4v3h-3v5m-4-4v3m6-1h2M2 12h4m2 0h2" stroke-width="2"/>',
 bulb:'<path d="M9 18c0-3-4-4-4-9a7 7 0 0 1 14 0c0 5-4 6-4 9zm1 2h4l-1 2h-2z"/>',
 grid:'<path fill="currentColor" stroke="none" d="M2 2h5v5H2zm7.5 0h5v5h-5zM17 2h5v5h-5zM2 9.5h5v5H2zm7.5 0h5v5h-5zm7.5 0h5v5h-5zM2 17h5v5H2zm7.5 0h5v5h-5zm7.5 0h5v5h-5z"/>',
 brush:'<path fill="currentColor" d="M9 13 20 2c2-1 2 1 1 3l-9 11zM8 15c-4 0-4 4-6 6 5 2 10-2 8-5z"/>',type:'<path d="m2 18 7-14 6 14M5 13h8m3 9 3-9 4 9m-6-3h5"/>',
 mirror:'<path d="M12 3v18m-3-2H3L9 7zm6 0h6L15 7z" fill="currentColor"/>',heart:'<path d="M12 21S1 14 1.5 7.5c.4-5.7 7.5-6.6 10.5-1.4 3-5.2 10.1-4.3 10.5 1.4C23 14 12 21 12 21Z"/>',
 mute:'<path d="M3 9h4l4-4v8m0 4v2l-4-4H3zm12-7 5 6m0-6-5 6M2 2l20 20"/>',sound:'<path d="M2 9h4l5-5v16l-5-5H2zm13-2q6 5 0 10m3-14q9 9 0 18"/>',
 check:'<path d="m3 12 6 6L21 5"/>',move:'<path d="M12 1v22M1 12h22M9 4l3-3 3 3m-6 16 3 3 3-3M4 9l-3 3 3 3m16-6 3 3-3 3"/>',anchor:'<circle cx="12" cy="4" r="2"/><path d="M12 6v15M4 14c0 8 16 8 16 0M2 16l2-3 3 2m10 0 3-2 2 3"/>',
 rotate:'<path d="M4 8a9 9 0 1 1-1 7m1-13v6h6"/>',sun:'<circle cx="12" cy="12" r="5"/><path d="M12 0v4m0 16v4M0 12h4m16 0h4M3 3l3 3m12 12 3 3M3 21l3-3M18 6l3-3"/>'
};
const atlasIcons={"bolt": [0, 0, 80, 88], "bag": [128, 0, 50, 62], "music": [256, 0, 56, 56], "plus": [384, 0, 46, 44], "folder": [512, 0, 60, 43], "phone": [640, 0, 78, 50], "search": [768, 0, 45, 43], "gear": [896, 0, 40, 44], "cloud": [0, 128, 64, 44], "help": [128, 128, 28, 48], "trash": [256, 128, 38, 42], "scissors": [384, 128, 64, 52], "share": [512, 128, 42, 42], "qr": [640, 128, 48, 44], "info": [768, 128, 44, 48], "camera": [896, 128, 48, 40], "grid": [0, 256, 56, 55], "brush": [128, 256, 46, 53], "mirror": [256, 256, 38, 53], "bulb": [384, 256, 32, 45], "mute": [512, 256, 48, 44], "anchor": [640, 256, 46, 40]};
const vectorIcon = name => '<svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round" stroke-linecap="round">'+(symbols[name] || '')+'</svg>';
function ic(name) {
 const rect=atlasIcons[name];
 if(!rect)return vectorIcon(name);
 const [x,y,w,h]=rect,scale=390/720;
 return '<span class="recorded-icon glyph-'+name+'" aria-hidden="true" style="width:'+w*scale+'px;height:'+h*scale+'px;background-size:'+1024*scale+'px '+384*scale+'px;background-position:'+(-x*scale)+'px '+(-y*scale)+'px"></span>';
}
const btn = (action, label, content=esc(label), cls='btn', extra='') => '<button type="button" class="'+cls+'" data-a="'+esc(action)+'" aria-label="'+esc(label)+'" '+extra+'>'+content+'</button>';
const icon = (action,label,symbol,cls='') => btn(action,label,ic(symbol),'icon '+cls);
const range = (name,label,value,min,max,step=1,extra='') => '<input type="range" data-r="'+name+'" aria-label="'+esc(label)+'" min="'+min+'" max="'+max+'" step="'+step+'" value="'+value+'" style="--fill:'+((value-min)/(max-min)*100)+'%" '+extra+'>';
const frameTime = frame => Math.floor(frame/projectFPS())+'.'+String(Math.round(frame)%projectFPS()).padStart(2,'0');
const freshScene = (type='black',data={}) => ({id:uid(),type,frames:89,offset:0,color:'#000000',layers:[],light:{on:false,x:43,y:20,ambient:65,power:75},...data});
const makeProject = (title,scene=freshScene()) => ({id:uid(),title,scenes:[scene]});
const defaults = () => ({x:0,y:0,size:100,opacity:100,turn:0,depth:0,roll:0,pitch:0});
const makeLayer = (kind,opts={}) => ({kind,color:'#ffffff',text:'Text',active:true,mirror:0,fx:'',pose:defaults(),keys:[],...opts});
const storageKey='videostar.ui.projects.v1';
let projects;try{projects=JSON.parse(localStorage.getItem(storageKey));}catch{}
function removeSampleMedia(p){
    for(const s of p.scenes){
        if(s.type==='demo')s.type='black';
        for(const layer of s.layers){
            if(layer?.kind==='demo'){layer.kind='color';layer.color='#000000';}
        }
    }
}
function isUntouchedSample(p,index){
    if(index>1||p.title!==['New Project','New Project 2'][index]||p.scenes?.length!==1)return false;
    const scene=p.scenes[0];
    if(scene.type!=='demo')return false;
    const original=freshScene('demo',{id:scene.id});
    return Object.keys(p).every(key=>['id','title','scenes'].includes(key))&&JSON.stringify(scene)===JSON.stringify(original);
}
if(!Array.isArray(projects))projects=[];
if(projects.some(p=>p.scenes?.some(s=>s.type==='demo'||s.layers?.some(l=>l?.kind==='demo')))){
    projects=projects.filter((p,index)=>!isUntouchedSample(p,index));
    projects.forEach(removeSampleMedia);
    try{localStorage.setItem(storageKey,JSON.stringify(projects));}catch{}
}
let pi=0,si=0,li=0,screen='home',mode='',panel='',fxGroup='',playing=false,frame=0,muted=true,clipboard=null,mark=null;
let draft=null,grid=true,favoritesOnly=false,favorites=new Set(),axis='turn',pendingFile=null,playID=0,noticeID,viewScale=1;
try{favorites=new Set(JSON.parse(localStorage.getItem('videostar.ui.favorites')||'[]'));}catch{}
const project=()=>projects[pi],scene=()=>project()?.scenes[si],layer=()=>draft?.layers[li];
const copy = obj => JSON.parse(JSON.stringify(obj));
function persist(){try{localStorage.setItem(storageKey,JSON.stringify(projects));localStorage.setItem('videostar.ui.favorites',JSON.stringify([...favorites]));}catch{notice('Device storage is full.');}}
function notice(message){$('#status').textContent=message;clearTimeout(noticeID);noticeID=setTimeout(()=>$('#status').textContent='',2200);}
function fit(){
 const w=window.innerWidth,h=window.innerHeight;
 viewScale=w>=600?Math.min(h/844,w/390,1.18):Math.min(w/390,h/740);
 const width=w>=600?390:w/viewScale,height=h/viewScale;
 device.style.setProperty('--height',height+'px');device.style.width=width+'px';device.style.height=height+'px';
 device.style.transform='translate(-50%,-50%) scale('+viewScale+')';
 const safe=getComputedStyle($('#safe'));
 device.style.setProperty('--top',Math.max(40,parseFloat(safe.paddingTop)/viewScale||47)+'px');
 device.style.setProperty('--bottom',Math.max(18,parseFloat(safe.paddingBottom)/viewScale||34)+'px');
 measureArt();
}
function measureArt(){const area=$('.work-area');if(area)area.style.setProperty('--artH',area.offsetHeight+'px');}
const mediaURLs=new Map();
function dbOpen(){return new Promise((resolve,reject)=>{const r=indexedDB.open('VideoEditorMedia',1);r.onupgradeneeded=()=>r.result.createObjectStore('files');r.onsuccess=()=>resolve(r.result);r.onerror=()=>reject(r.error);});}
async function storeMedia(id,file){const db=await dbOpen();await new Promise((resolve,reject)=>{const tx=db.transaction('files','readwrite');tx.objectStore('files').put(file,id);tx.oncomplete=resolve;tx.onerror=()=>reject(tx.error);tx.onabort=()=>reject(tx.error);});db.close();mediaURLs.set(id,URL.createObjectURL(file));}
async function loadMedia(){try{const db=await dbOpen();await new Promise((resolve,reject)=>{const tx=db.transaction('files');const cur=tx.objectStore('files').openCursor();cur.onsuccess=()=>{const item=cur.result;if(item){mediaURLs.set(item.key,URL.createObjectURL(item.value));item.continue();}};tx.oncomplete=resolve;tx.onerror=reject;});db.close();render();}catch{}}
const effects=[
 ['3D Cube','cube_3d','3d:cube','layout'],
 ['3D Sphere','sphere_3d','3d:sphere','layout'],
 ['3D Heart','heart_3d','3d:heart3D','layout'],
 ['3D Shatter','shatter_3d','3d:shatterGrid','layout'],
 ['Swirl','swirl','swirlTwirl','layout'],
 ['Kaleidoscope','kaleidoscope','kaleidoscope','layout'],
 ['Wave Warp','wave_warp','waveWarp','layout'],
 ['Bulge','bulge','bulgePinch','layout'],
 ['Pinch','pinch','bulgePinch','layout'],
 ['Mirror Tile','mirror_tile','mirrorTiles','layout'],
 ['Zoom Blur','zoom_blur','zoomRadialBlur','layout'],
 ['Spin Blur','spin_blur','spinRotationalBlur','layout'],
 ['VHS Tape','vhs','vhsAnalogTape','layout'],
 ['CRT Monitor','crt','crtMonitor','layout'],
 ['Glitch','glitch','digitalGlitchDatamosh','layout'],
 ['Pixelate','pixelate','pixelateMosaicHex','layout'],
 ['Halftone','halftone','halftoneComicCrosshatch','layout'],
 ['Neon Edge','neon_edge','neonEdgeDetect','layout'],
 ['Comic Cel','comic','cartoonCelShader','layout'],
 ['Oil Paint','oil_paint','kuwaharaOilPaint','layout'],
 ['Glow','glow','dualKawaseGlow','color'],
 ['RGB Split','rgb_split','rgbSplitChromatic','color'],
 ['Teal & Orange','teal_orange','lut:lut.01.teal_and_orange','color'],
 ['Cyberpunk','cyberpunk','lut:lut.25.cyberpunk_pinkcyan','color'],
 ['Golden Hour','golden_hour','lut:lut.36.golden_hour','color'],
 ['Ice Blue','ice_blue','lut:lut.14.ice_blue_chill','color'],
 ['Duotone','duotone','colorizeDuotoneTritone','color'],
 ['Thermal','thermal','thermalInfrared','color'],
 ['Noir B&W','noir','lut:lut.06.noir_bandw_high','color'],
 ['Sepia','sepia','lut:lut.20.sepia_classic','color'],
 ['Hue Shift','hue_shift','colorGradingSuite','color'],
 ['Color Boost','color_boost','lut:lut.10.anime_pop','color'],
 ['Invert','invert','invertSolarizePosterize','color'],
 ['Violet','violet','lut:lut.28.ultraviolet','color'],
 ['Vignette','vignette','vignetteBorder','color'],
 ['Fade','fade','lut:lut.19.polaroid_fade','color'],
 ['High Contrast','contrast','lut:lut.11.hyper_contrast','color'],
 ['Original','original','','color']
];
const fxStyle = {'3D Cube':'rotateX(18deg) rotateY(-18deg) scale(.84)','3D Sphere':'scale(.9)','3D Heart':'scale(.9)','3D Shatter':'scale(.94)','Swirl':'rotate(10deg) scale(1.04)','Bulge':'scale(1.14)','Pinch':'scale(.82)','Zoom Blur':'scale(1.06)','Spin Blur':'rotate(6deg)'};
const fxFilter={'Glow':'brightness(1.16) contrast(1.08) saturate(1.25)','RGB Split':'contrast(1.18) saturate(1.35)','Teal & Orange':'contrast(1.14) saturate(1.25) sepia(.18) hue-rotate(-10deg)','Cyberpunk':'contrast(1.22) saturate(1.55) hue-rotate(280deg)','Golden Hour':'sepia(.32) saturate(1.35) brightness(1.06)','Ice Blue':'hue-rotate(185deg) saturate(1.15) brightness(1.04)','Duotone':'grayscale(1) sepia(1) hue-rotate(155deg) saturate(2.8)','Thermal':'invert(1) hue-rotate(180deg) saturate(2.4)','Noir B&W':'grayscale(1) contrast(1.45)','Sepia':'sepia(.88) contrast(1.06)','Hue Shift':'hue-rotate(110deg) saturate(1.2)','Color Boost':'saturate(2.0) contrast(1.12)','Invert':'invert(1)','Violet':'sepia(.75) hue-rotate(240deg) saturate(2.6)','Vignette':'contrast(1.18) brightness(.92)','Fade':'contrast(.84) brightness(1.1) saturate(.72)','High Contrast':'contrast(1.55) saturate(1.15)','VHS Tape':'contrast(1.12) saturate(.88) sepia(.16)','CRT Monitor':'contrast(1.2) saturate(1.15)','Glitch':'contrast(1.3) hue-rotate(25deg)','Neon Edge':'invert(1) contrast(2) saturate(2)','Comic Cel':'contrast(1.45) saturate(1.4)','Zoom Blur':'blur(2.5px)','Spin Blur':'blur(2px)'};
function mediaHTML(item,mini=false){
 const type=item?.type||item?.kind;
 if(type==='photo'||type==='video'){const url=mediaURLs.get(item.media);if(!url)return '';return type==='photo'?'<img class="cover" src="'+url+'" alt="Imported photo" draggable="false">':'<video class="cover" src="'+url+'" playsinline preload="auto" '+(mini||muted?'muted':'')+'></video>';}
 return '';
}
function poseAt(l,t){if(!l.keys.length)return {...defaults(),...l.pose};const keys=l.keys;let a=keys[0],b=keys[keys.length-1];if(t<=a.frame)return {...defaults(),...a.pose};if(t>=b.frame)return {...defaults(),...b.pose};for(let i=1;i<keys.length;i++){if(keys[i].frame>=t){a=keys[i-1];b=keys[i];break;}}let f=(t-a.frame)/(b.frame-a.frame);
 if(a.curve==='smooth')f=f*f*(3-2*f);
 if(a.curve==='in')f=f*f;
 if(a.curve==='out')f=1-(1-f)*(1-f);
 if(a.curve==='hold')f=0;
 return Object.fromEntries(Object.entries(defaults()).map(([k,d])=>[k,(a.pose[k]??d)+((b.pose[k]??d)-(a.pose[k]??d))*f]));}
function updatePose(values){let l=layer();if(!l)return;const before={...poseAt(l,frame)};const pose={...before,...values};l.pose=pose;if(l.keys.length||frame>0){if(!l.keys.length && frame>0)l.keys.push({frame:0,pose:before});const key=l.keys.find(k=>k.frame===frame);if(key)key.pose={...pose};else {l.keys.push({frame,pose:{...pose}});refreshMarkers(l);}l.keys.sort((a,b)=>a.frame-b.frame);}}

function effectivePoseAt(s,l,t,visited=new Set()){
 const local=poseAt(l,t);
 const pIdx=l.parentIndex;
 if(pIdx===undefined||pIdx===null||!s?.layers?.[pIdx]||visited.has(pIdx))return local;
 const parent=s.layers[pIdx];
 if(!parent||parent===l)return local;
 visited.add(pIdx);
 const pp=effectivePoseAt(s,parent,t,visited);
 const rad=(pp.roll||0)*Math.PI/180, c=Math.cos(rad), sn=Math.sin(rad), sc=pp.size/100;
 return {
  x:pp.x+(local.x*c-local.y*sn)*sc,
  y:pp.y+(local.x*sn+local.y*c)*sc,
  size:local.size*sc,
  opacity:clamp(local.opacity*(pp.opacity/100),0,100),
  turn:local.turn+pp.turn,
  depth:local.depth+pp.depth,
  roll:(local.roll||0)+(pp.roll||0),
  pitch:(local.pitch||0)+(pp.pitch||0)
 };
}
function layerStyle(l,p,s){const mir=l.mirror,light=s.light;const filters=[l.osRenderedDataURL?'':(fxFilter[l.fx]||'')];if(light.on)filters.push('brightness('+(0.25+light.ambient/140+light.power/210)+')');return 'transform:translate('+p.x+'%,'+p.y+'%) perspective(530px) scale('+p.size/100*(1+p.depth/180)+') rotateZ('+p.roll+'deg) rotateX('+p.pitch+'deg) rotateY('+p.turn+'deg) scaleX('+(mir===1||mir===3?-1:1)+') scaleY('+(mir===2||mir===3?-1:1)+') '+(l.osRenderedDataURL?'':(fxStyle[l.fx]||''))+';opacity:'+p.opacity/100+';filter:'+filters.filter(Boolean).join(' ')+';background:'+(l.kind==='color'&&!l.osRenderedDataURL?l.color:'transparent')+';'+(l.fx==='3D Sphere'&&!l.osRenderedDataURL?'border-radius:50%;overflow:hidden;':'')+(light.on&&l.kind==='color'&&!l.osRenderedDataURL?'background-image:radial-gradient(ellipse at '+light.x+'% '+light.y+'%,transparent 15%,rgba(0,0,0,'+((110-light.ambient)/190)+') 100%);':'');}
function materials(s,t){return s.layers.map((l,i)=>l&&l.active?isVolume(l)?volumeMarkup(i,l):'<div class="material '+(l.mask?'masked-flat':'')+'" data-material="'+i+'" style="'+layerStyle(l,effectivePoseAt(s,l,t),s)+'">'+(l.mask?maskPixels(l):layerContent(l))+'</div>':'').join('');}
function composition(s,t,mini=false){if(!s)return '';return '<div class="coverbox" style="background:'+s.color+';filter:'+quickFilter(s.quickEffect)+'">'+(s.layerCanvas?'':mediaHTML(s,mini))+materials(s,t)+'</div>';}
function home(){
 const p=project();
 return '<header class="home-head bar"><img class="wordmark" src="'+asset('wordmark.png')+'" alt="Video Star"><div class="actions">'+icon('insiderInfo','Video Star Insider','heart')+icon('libraryInfo','Effect library','bag')+'<i class="spacer"></i>'+icon('audio','Audio','music')+icon('newProject','New project','plus')+'</div></header>'+
 '<div class="collection">'+icon('projects','Project folders','folder')+btn('projects','Choose project folder','Default','folder-name')+icon('cycle','Next project','phone')+'</div>'+
 (p?'<section class="project-group">'+projectDeck()+
 btn('rename',p.title,esc(p.title),'project-title')+'<div class="project-links">'+icon('deleteProject','Delete project','trash')+icon('open','Edit project','scissors')+icon('shareProject','Share project','share')+'</div></section>':'')+
 icon('projects','Search projects','search','search-home')+'<footer class="home-foot">'+icon('settings','Settings','gear')+'<i class="spacer"></i>'+icon('restoreProject','Import project','cloud')+icon('help','Help','help')+'</footer>';
}
function track(s){return '<div class="track"><span class="stamp elapsed">'+frameTime(frame)+'</span>'+range('time','Scene playhead',frame,0,s?.frames||1)+'<span class="stamp remaining">'+frameTime((s?.frames||0)-frame)+'</span></div>';}
function sceneView(){const s=scene();return icon('home','Close editor','x','scene-close')+
 '<div class="scene-stage"><div class="media">'+composition(s,frame)+'</div>'+(s?btn('play',playing?'Pause':'Play',playing?'':ic('play'),'play-disc','style="'+(playing?'background:transparent;width:100%;height:100%':'')+'"')+icon('snapshot','Save current frame','camera','shot'):'')+'</div>'+
 (mode==='split'?splitTools(s):'<footer class="scene-bottom"><div class="arrows">'+icon('prevScene','Previous scene','left','step')+icon('nextScene','Next scene','right','step')+'</div>'+track(s)+
 '<div class="scene-nav">'+btn('editMenu','Edit')+btn('sceneList','Select','Select','btn',project().scenes.length<2?'disabled':'')+btn('newMenu','New')+'</div><div class="scene-tools">'+btn('audio','Audio')+icon('sceneInfo','Scene information','info')+btn('addMenu','Add')+'</div></footer>');}
function splitTools(s){
 const waveform='<svg viewBox="0 0 180 40" preserveAspectRatio="none" aria-hidden="true"><path class="audio-peaks"/></svg>';
 return '<footer class="split-tools"><div class="split-head"><output class="elapsed" style="left:'+clamp(frame/s.frames*100,8,92)+'%">'+frameTime(frame)+'</output>'+icon('exitSplit','Close split tools','down')+'</div><div class="split-track">'+icon('frameBack','Previous frame','left')+'<div class="wave">'+waveform+range('time','Scene playhead',frame,0,s.frames)+'</div>'+icon('frameAhead','Next frame','right')+'</div><div class="split-row">'+icon('mute','Toggle audio',muted?'mute':'music')+btn('mark','Set split position',mark===null?'Set':'Remove')+btn('play','Preview scene','1x')+btn('confirmSplit','Split scene','Split')+'</div></footer>';
}
function splitPreview(){
 const point=mark??frame;if(point<=0||point>=scene().frames){notice('Choose a point inside the scene.');return;}
 modal('<div class="preview-head">'+btn('closePanel','Back')+'<strong>Preview</strong>'+ic('check')+btn('applySplit','Done')+'</div><div class="preview-art">'+composition(scene(),frame)+range('preview','Preview playhead',frame,0,scene().frames)+'</div>','scene-preview');
}
function header(key){return '<header class="screen-head bar">'+btn(key?'backLayers':'cancelLayers',key?'Back':'Cancel',key?'‹ Back':'Cancel')+icon('presets','Layer presets','qr')+'<strong>'+(layer()?'Layer '+(li+1):'Layers')+'</strong>'+icon('layerInfo','Layer information','info')+(key?'':icon('snapshot','Save current frame','camera'))+btn(key?'keyOptions':'createLayers',key?'Options':'Create')+'</header>';}
function rail(){return '<div class="rail">'+btn('background','Canvas color','<span class="swatch"></span>','tile selected','style="background:'+draft.color+'"')+Array.from({length:12},(_,i)=>{const lyr=draft.layers[i];const tag=lyr?.kind==='null'?'N':String(i+1);const linkDot=(lyr&&lyr.parentIndex!=null)?'<sub style="font-size:9px;opacity:.85">→'+(lyr.parentIndex+1)+'</sub>':'';return btn('layer:'+i,'Layer '+(i+1),tag+linkDot,'tile '+(lyr?'occupied ':'')+(li===i&&layer()?'selected':''));}).join('')+'</div><div class="modes">'+btn('threeD','3D mode','3D','mode-btn '+(draft.threeD?'active':''))+icon('lighting','Lighting controls','bulb','mode-btn '+(draft.light.on?'active':''))+'</div>';}
function transport(key){return '<div class="transport '+(key?'key-transport':'')+'">'+icon('play',playing?'Pause':'Play',playing?'pause':'play')+'<div class="layer-scrub">'+range('time','Layer playhead',frame,0,draft.frames)+'<div class="markers">'+(layer()?.keys||[]).map(k=>'<i style="left:'+100*k.frame/draft.frames+'%"></i>').join('')+'</div></div>'+icon('mute',muted?'Unmute':'Mute',muted?'mute':'sound')+'</div>';}
function depthRail(key){return draft.threeD?'<div class="depth-rail '+(key?'depth-right':'')+'">'+range('viewAngle','3D viewing angle',draft.viewAngle||0,-60,60,1,'class="depth-range"')+'</div>':'';}
function art(key){const isNull=key&&layer()?.kind==='null';const showAxes=isNull&&draft.showNullAxes!==false;return '<div class="work-area '+(key?'key-area':'')+(key&&draft.threeD?' has-depth':'')+'"><div class="art-wrap"><div class="art '+(key&&grid?'checker':'')+'" aria-label="Layer canvas" style="'+(key&&grid?'':'background:'+draft.color)+'">'+(!key&&!draft.layerCanvas?mediaHTML(draft):'')+materials(draft,frame)+(showAxes?'<div class="null-axes"><i></i></div>':(key?'<span class="anchor"></span>':''))+'</div>'+(key?'':'<div class="caption">One finger to drag, two fingers to resize and rotate, double tap to reset.</div>')+'</div></div>';}
function tool(action,label,symbol){return btn(action,label,ic(symbol)+'<span>'+label+'</span>','');}
function effectBar(){
 let list=effects.filter(x=>x[3]===fxGroup&&(!favoritesOnly||favorites.has(x[0])));
 const mix=layer()?.fxMix??100;
 return (layer()?.fx?'<div class="left-fx-slider">'+range('fxMix','Effect intensity',mix,0,100)+'</div>':'')+
  '<footer class="fxbar"><div class="fxnav">'+
  (layer()?.fx?btn('osParamLab','Effect Parameters','^','icon slim'):'')+
  icon('effectSearch','Search effects','search')+icon('closeFx','Close effect browser','down')+'</div>'+
  '<div class="fxrow">'+icon('favorites','Favorite effects','heart')+
  '<div class="fxlist">'+list.map(([name,slug])=>btn('fx:'+name,name,'<img alt="" src="'+asset('fx-girl-'+slug+'.jpg')+'"><span>'+name+'</span>','effect '+(layer()?.fx===name?'chosen':''))).join('')+'</div></div></footer>';
}
function layers(){return header(false)+rail()+depthRail(false)+art(false)+transport(false)+(fxGroup?effectBar():'<footer class="layer-tools">'+btn('layerMenu','Layer effects','Layer<br>Effects','fx-label')+tool('layout','Layout','grid')+tool('colorFx','Color','brush')+tool('textLayer','Text','type')+tool('mirror','Mirror','mirror')+'</footer>');}
function param(name,label,value,min,max,symbol){
 const resetArt=ic(symbol);
 return '<div class="param"><label>'+label+' <span id="val-'+name+'">'+Math.round(value)+'%</span><i class="spacer"></i>'+btn('curve','Transition curve','<i class="curve-icon"></i>')+btn('keyToggle','Toggle keyframe','<i class="pin-icon">↓</i>')+'</label><div>'+btn('reset:'+name,'Reset '+label,resetArt,'icon slim')+range(name,label,value,min,max)+'</div></div>';
}
function keys(){
 const l=layer(),p=poseAt(l,frame),dim=draft.threeD?'depth':'size';
 const isNull=l?.kind==='null';
 const nullControls=isNull?'<div class="null-tools">'+btn('nullChildren','Control layers','⊞')+btn('toggleNullAxes','Toggle 3D axes','✛')+'</div>':'';
 const axisSeg='<div class="axis-seg" role="group" aria-label="Rotation axis">'+[['roll','↷'],['pitch','↑↓'],['turn','←→']].map(([id,lbl])=>btn('axisMode:'+id,id+' rotation',lbl,axis===id?'active':'')).join('')+'</div>';
 return header(true)+'<div class="keyrail">'+[['mode3','3D mode','3D'],['grid','Transparency grid','⊞'],['nudgeUp','Move up',ic('up')],['nudgeLeft','Move left',ic('left')],['center','Center layer',ic('anchor')],['nudgeRight','Move right',ic('right')],['nudgeDown','Move down',ic('down')]].map(([a,b,c])=>btn(a,b,c,'key-btn '+((a==='mode3'&&draft.threeD)||(a==='grid'&&grid)?'active':''))).join('')+'</div>'+nullControls+'<div class="path-line">Path '+btn('curve','Keyframe transition','<i class="curve-icon"></i>')+btn('keyToggle','Toggle position keyframe','⊙')+'</div>'+art(true)+depthRail(true)+'<div class="keybtns-bottom">'+icon('prevKey','Previous keyframe','left','step')+icon('nextKey','Next keyframe','right','step')+'</div>'+transport(true)+'<div class="params">'+param('opacity','Opacity',p.opacity,0,100,'sun')+param(dim,draft.threeD?'Depth':'Size',p[dim],draft.threeD?-90:1,draft.threeD?100:200,'move')+'<div class="turn">'+range('turn','Rotation',p[axis]||0,-180,180,1,'class="rot-ruler"')+axisSeg+'<output id="angle">'+Math.round(p[axis]||0)+'°</output>'+btn('keyToggle','Set rotation keyframe','↓')+'</div></div>';
}
function render(){device.style.setProperty('--project-ratio',projectRatio());drawInterface();}
function clearPanel(){dismissOverlay();}
function modal(html,cls='center',dim=true,style=''){panel=cls;overlay.innerHTML='<div class="scrim '+(dim?'':'clear')+'" data-a="closePanel"></div><section role="dialog" aria-modal="true" class="panel '+cls+'" style="'+style+'">'+html+'</section>';positionPopover(cls);const input=$('.inputbox',overlay);if(input)setTimeout(()=>{if(input.isConnected)input.focus()},20);}
function message(title,body){modal('<h2>'+esc(title)+'</h2><div class="body">'+esc(body)+'</div><div class="choices" style="grid-template-columns:1fr">'+btn('closePanel','OK')+'</div>');}
function confirmBox(title,action,yes){modal('<h2>'+esc(title)+'</h2><div class="choices">'+btn('closePanel','Cancel')+btn(action,yes)+'</div>');}
function form(title,value,action){modal('<h2>'+esc(title)+'</h2><input class="inputbox" id="entry" maxlength="80" aria-label="'+esc(title)+'" value="'+esc(value)+'"><div class="choices">'+btn('closePanel','Cancel')+btn(action,'Done')+'</div>');}
function menu(items,pos,title=''){modal((title?'<h2>'+esc(title)+'</h2>':'')+items.map(([a,label,disabled])=>btn(a,label,esc(label),'',disabled?'disabled':'')).join(''),'menu',true,pos);}
function sourceMenu(){modal(['Cancel','Copy','Null Layer','Color','Photo','GIF','Draw','Text','Animated Text','3D Object','Zaps!','Particles','Overlay'].map(label=>btn('source:'+label,label,esc(label),'',label==='Copy'&&!clipboard?'disabled':'')).join(''),'source');const el=$('.source');el.insertAdjacentHTML('afterend','<div class="importstrip" style="top:'+el.offsetHeight+'px">'+btn('source:Scene','Use scene','<div class="coverbox" style="background:'+(scene().sourceColor||scene().color)+'">'+mediaHTML(scene(),true)+'</div>','black')+btn('source:Photo','Import photo','+')+'</div>');seekComposition(overlay.querySelector('.importstrip .coverbox'),scene(),frame);}
function layerMenu(){if(!layer())return sourceMenu();const pIdx=layer().parentIndex;const linkLabel=pIdx!=null?'Linked → Layer '+(pIdx+1):'Link to Null / Layer';menu([['keyframes','Edit Keyframes'],['linkLayerMenu',linkLabel],['mask',layer().mask?'Edit Mask':'Add Mask'],['editTitle','Edit Title'],['replace','Replace Content'],['deactivate',layer().active?'Deactivate':'Activate'],['clearLayer','Clear']],'left:57px;top:calc(var(--top) + 83px)',(layer().title||layer().kind[0].toUpperCase()+layer().kind.slice(1))+' Layer');}
function linkLayerMenu(){
 const items=[['setParent:none','None (Unlink)',layer()?.parentIndex==null]];
 draft.layers.forEach((lyr,idx)=>{
  if(!lyr||idx===li)return;
  const tag=lyr.kind==='null'?' [Null]':' ('+lyr.kind+')';
  items.push(['setParent:'+idx,'Layer '+(idx+1)+tag+(layer()?.parentIndex===idx?' ✓':'')]);
 });
 menu(items,'left:57px;top:calc(var(--top) + 83px)','Link Layer '+(li+1)+' To');
}
function searchList(type){
    const isFx=type==='fx';
    const field='<input class="inputbox" id="query" type="search" placeholder="Search" aria-label="Search '+(isFx?'effects':'projects')+'">';
    modal((isFx?'<label class="fx-query">'+vectorIcon('search')+field+'</label>':field)+'<div class="search-results"></div>',isFx?'search-panel fx-search':'search-panel');
    const entries=isFx?effects.map(([name,,,category])=>({action:'fx:'+name,name,category})).sort((a,b)=>a.name.localeCompare(b.name)):
        projects.map((p,i)=>({action:'project:'+i,name:p.title}));
    const input=$('#query',overlay),results=$('.search-results',overlay);
    function filter(){
        const q=input.value.trim().toLowerCase();
        results.innerHTML=entries.filter(e=>e.name.toLowerCase().includes(q)).map(e=>{
            const symbol=isFx?ic(e.category==='layout'?'grid':'brush'):'';
            return btn(e.action,e.name,symbol+esc(e.name),'');
        }).join('');
    }
    input.oninput=filter;filter();
}
function lightPanel(){const l=draft.light;modal('<small>Use one finger to adjust directional light angle</small><div class="light-main"><div class="light-level">'+range('ambient','Ambient light',l.ambient,0,100,1,'class="vertical"')+ic('sun')+'</div><div class="orb-wrap checker"><div class="orb" aria-label="Drag to aim light"></div></div><div class="light-level">'+range('power','Directional light',l.power,0,100,1,'class="vertical"')+ic('bulb')+'</div></div><div class="light-review">'+btn('lightLeft','Rotate light left','↶')+'<button class="review-hold" aria-label="Hold to review lighting">Hold to<br>Review</button>'+btn('lightRight','Rotate light right','↷')+'</div><div class="light-foot">'+btn('lightTone','Light color','<span class="swatch"></span>','tile')+icon('lightInfo','Lighting help','info','slim')+'<label><input id="lightOn" type="checkbox" '+(l.on?'checked':'')+'>Custom Lighting</label>'+icon('lightReset','Reset light','rotate','slim')+btn('lightTone','Light color','<span class="swatch"></span>','tile')+'</div>','light',false);paintLight();}
function paintLight(){const l=draft.light,orb=$('.orb');if(orb)orb.style.background='radial-gradient(circle at '+l.x+'% '+l.y+'%, '+(l.tint||'#ffffff')+' 0%, rgb('+[1,1,1].map(()=>Math.round(45+l.power*1.8)).join(',')+') 30%, rgb('+[1,1,1].map(()=>Math.round(l.ambient*1.4)).join(',')+') 69%, #222 100%)';}
function colorPanel(title,value,kind){showColorWheel(title,value,kind);}
function pause(){playing=false;soundTrack.pause();cancelAnimationFrame(playID);surface.querySelectorAll('video').forEach(v=>v.pause());}
function total(){return (draft||scene())?.frames||0;}
function syncFrame(seek=true){
 const s=draft||scene();if(!s||screen==='home')return;
 const input=$('[data-r="time"]');if(input)input.value=frame;
 if($('.elapsed')){$('.elapsed').textContent=frameTime(frame);if($('.remaining'))$('.remaining').textContent=frameTime(s.frames-frame);else $('.elapsed').style.left=clamp(frame/s.frames*100,8,92)+'%';}
 surface.querySelectorAll('[data-material]').forEach(el=>{const l=s.layers[+el.dataset.material];if(l&&!el.classList.contains('volume-layer'))el.style.cssText=layerStyle(l,effectivePoseAt(s,l,frame),s);});
 applySourceStyle(surface.querySelector('.coverbox > .cover,.art > .cover'),s,frame);
 const playhead=surface.querySelector('.map-playhead');if(playhead)playhead.style.left=frame/s.frames*100+'%';
 const position=surface.querySelector('[data-r="sourcePosition"]');if(position){position.value=(s.offset||0)+frame;surface.querySelector('[data-source-clock]').textContent=frameTime(Number(position.value));}
 const clock=surface.querySelector('[data-clock]');if(clock)clock.textContent=frameTime(frame);
 if(screen==='keys'){surface.querySelectorAll('[data-a="keyToggle"]').forEach(b=>b.classList.toggle('key-here',layer().keys.some(k=>k.frame===frame)));const p=poseAt(layer(),frame);for(const k of ['opacity','size','depth','turn']){const r=$('[data-r="'+k+'"]');if(r){r.value=p[k];r.style.setProperty('--fill',((p[k]-r.min)/(r.max-r.min)*100)+'%');}const val=$('#val-'+k);if(val)val.textContent=Math.round(p[k])+'%';}setDial();}
 if(draft?.threeD && (screen==='keys'||screen==='layers')){
  const angle=draft.viewAngle||0;
  $('.art',surface)?.classList.toggle('inspection',screen==='keys'&&Math.abs(angle)>4);
  if(angle)surface.querySelectorAll('.art .material:not(.volume-layer)').forEach(el=>{
    el.style.transform='perspective(520px) rotateX('+angle+'deg) '+el.style.transform;
  });
 }
 updateVolumes(s,frame); updateMaskedLayers(surface,s,frame);
 surface.querySelectorAll('video').forEach(v=>{
    const layerNode=v.closest('[data-material]'), mapped=!layerNode && !!s.timeMap;
    const t=v.closest('.mask-stage')?(frame+(layer()?.offset||0))/projectFPS():layerNode?(frame+(s.layers[+layerNode.dataset.material]?.offset||0))/projectFPS():sourceAt(s,frame)/projectFPS();
    v.muted=muted;
    const setTime=()=>{if(Number.isFinite(v.duration)&&Math.abs(v.currentTime-t)>.045)v.currentTime=clamp(t,0,v.duration);};
    if(!playing||seek||mapped){if(v.readyState)setTime();else v.onloadedmetadata=setTime;}
    if(playing&&!mapped){v.playbackRate=screen==='reEffect'?previewRate:1;if(v.paused)v.play().catch(()=>{});}
 });

}
function togglePlay(){if(playing){pause();render();return;}if(!total())return;if(frame<0||frame>=total())frame=0;playing=true;render();syncFrame(true);const rate=screen==='reEffect'?previewRate:1;const start=performance.now()-frame*1000/(projectFPS()*rate);const tick=now=>{frame=Math.min(total(),Math.floor((now-start)*projectFPS()*rate/1000));syncFrame(false);if(frame>=total()){pause();render();}else playID=requestAnimationFrame(tick);};playID=requestAnimationFrame(tick);}
function openScene(index=0){if(!project())return;pause();stopCameraPreview(sessionTool);releaseStagedMedia(sessionTool);sessionTool=null;si=clamp(index,0,Math.max(0,project().scenes.length-1));screen='scene';mode='';draft=null;frame=0;clearPanel();render();}
function openLayers(){
 pause();draft=scene()?copy(scene()):freshScene('black');
 if(!draft.layerCanvas && !draft.layers.some(Boolean)){
     draft.sourceColor=draft.color;
     draft.layerCanvas=true;
     draft.color='#ffffff';
 }
 screen='layers';fxGroup='';li=Math.max(0,draft.layers.findIndex(Boolean));frame=0;clearPanel();render();}
function ensureLayer(){if(!layer())draft.layers[li]=makeLayer('color');}
function chooseFx(name){ensureLayer();layer().fx=layer().fx===name?'':name;const fx=effects.find(e=>e[0]===name);fxGroup=fx?.[3]||fxGroup;const pos=$('.fxlist')?.scrollLeft||0;clearPanel();render();const list=$('.fxlist');if(list){list.scrollLeft=pos;const chosen=$('.chosen',list);if(chosen&&(chosen.offsetLeft<list.scrollLeft||chosen.offsetLeft+chosen.offsetWidth>list.scrollLeft+list.clientWidth))chosen.scrollIntoView({block:'nearest',inline:'nearest'});}}


function pickFile(kind,target){pendingFile={kind,target};const file=$('#file');file.value='';file.accept=({photo:'image/*',video:'video/*',audio:'audio/*',project:'.json,application/json'})[kind];clearPanel();if(target==='record'||(target==='tool'&&screen==='record'))file.setAttribute('capture',target==='tool'?sessionTool?.facing||'environment':'environment');else file.removeAttribute('capture');file.click();}
function addScene(s){project().scenes.push(s);persist();openScene(project().scenes.length-1);}
function colorLayer(kind='color',options={}){
 const previous=layer();
 if(previous){
     const {kind:oldKind,color,text,media,offset,...settings}=previous;
     draft.layers[li]=makeLayer(kind,{...settings,...options});
 }else draft.layers[li]=makeLayer(kind,options);
 clearPanel();render();
}
function sceneMenu(isAdd){const empty=!scene();const items=isAdd||empty?[['black','Fill with Black'],['record','Record Video'],['importVideo','Import Video'],['importPhoto','Import Photo'],['paste','Paste Clip',!clipboard]]:[['newSource:record','Record Video'],['reEffect','Re-Effect'],['newSource:importVideo','Import Video'],['transform','Transform'],['newSource:importPhoto','Import Photo'],['mix','Mix'],['motion','Motion'],['multi','Multi-Layer'],['velocity','Velocity'],['timing','Timing']];if(isAdd||empty)menu(items,'right:8px;bottom:calc(var(--bottom) + 47px)','Add to End');else modal('<div class="choices original-new">'+items.map(([a,l])=>btn(a,l,esc(l))).join('')+'</div>','menu',true,'width:270.8px');}
function applySplit(){const p=mark??frame,s=scene();if(p<=0||p>=s.frames){notice('Choose a point inside the scene.');return;}const next=copy(s);next.id=uid();next.frames=s.frames-p;next.offset+=p;if(next.timeMap)next.timeMap.shift=(next.timeMap.shift||0)+p;if(next.motion)next.motion.shift=(next.motion.shift||0)+p;
 s.layers.forEach((l,i)=>{if(!l)return;next.layers[i].offset=(l.offset||0)+p;if(!l.keys.length)return;const pose={...poseAt(l,p)};next.layers[i].keys=[{frame:0,pose},...l.keys.filter(k=>k.frame>p).map(k=>({frame:k.frame-p,pose:k.pose}))];l.keys=[...l.keys.filter(k=>k.frame<p),{frame:p,pose}];});
 s.frames=p;project().scenes.splice(si+1,0,next);persist();openScene(si);notice('Scene split');}
function toggleKey(){const l=layer(),i=l.keys.findIndex(k=>k.frame===frame);if(i>=0){l.pose={...l.keys[i].pose};l.keys.splice(i,1);}else{l.keys.push({frame,pose:{...poseAt(l,frame)}});l.keys.sort((a,b)=>a.frame-b.frame);}clearPanel();render();notice(i>=0?'Keyframe removed':'Keyframe set at '+frameTime(frame));}
function blobData(blob){return new Promise((resolve,reject)=>{const r=new FileReader();r.onload=()=>resolve(r.result);r.onerror=reject;r.readAsDataURL(blob);});}
async function deliver(blob,name){clearPanel();const bridge=window.webkit?.messageHandlers?.editorExport;if(bridge){bridge.postMessage({name,data:await blobData(blob)});return;}const f=new File([blob],name,{type:blob.type});if(navigator.canShare?.({files:[f]})){try{await navigator.share({files:[f],title:name});return;}catch(e){if(e.name==='AbortError')return;}}const url=URL.createObjectURL(blob),a=document.createElement('a');a.href=url;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(url),20000);}
async function exportProject(){const p=project(),files={};const ids=new Set(p.scenes.flatMap(s=>[s.media,s.audio,...s.layers.map(l=>l?.media)]).filter(Boolean));for(const id of ids){const url=mediaURLs.get(id);if(url)files[id]=await blobData(await (await fetch(url)).blob());}await deliver(new Blob([JSON.stringify({version:1,project:p,files})],{type:'application/json'}),p.title+'.json');}
function validScene(s){const num=n=>typeof n==='number'&&Number.isFinite(n);const color=c=>/^#[0-9a-f]{6}$/i.test(c);const pose=p=>p&&['x','y','size','opacity','turn','depth'].every(k=>num(p[k]))&&['roll','pitch'].every(k=>p[k]===undefined||num(p[k]));return s&&['demo','black','photo','video'].includes(s.type)&&num(s.frames)&&s.frames>=1&&s.frames<=108000&&num(s.offset)&&color(s.color)&&(!s.sourceColor||color(s.sourceColor))&&s.light&&['ambient','power','x','y'].every(k=>num(s.light[k]))&&(!s.light.tint||color(s.light.tint))&&Array.isArray(s.layers)&&s.layers.length<=12&&s.layers.every(l=>!l||(['color','photo','video','demo','text','null'].includes(l.kind)&&color(l.color)&&typeof l.fx==='string'&&validMask(l.mask)&&pose(l.pose)&&Array.isArray(l.keys)&&l.keys.every(k=>num(k.frame)&&pose(k.pose))));}
async function importProject(file){const data=JSON.parse(await file.text()),p=data.project;if(data.version!==1||typeof p?.title!=='string'||!Array.isArray(p.scenes)||!p.scenes.every(validScene))throw Error('Choose a project exported by this editor.');removeSampleMedia(p);const remap=new Map();for(const [old,url] of Object.entries(data.files||{})){if(typeof url!=='string'||!/^data:(image|video|audio)\/[\w.+-]+;base64,/.test(url))throw Error('The project contains an unsupported asset.');const id=uid();await storeMedia(id,await (await fetch(url)).blob());remap.set(old,id);}for(const s of p.scenes){s.media=remap.get(s.media);s.audio=remap.get(s.audio);for(const l of s.layers)if(l)l.media=remap.get(l.media);}p.id=uid();projects.push(p);pi=projects.length-1;persist();render();}
$('#file').addEventListener('change',async e=>{const file=e.target.files[0],job=pendingFile;if(!file||!job)return;pendingFile=null;try{if(job.target==='importShape'||job.target==='importErase'){await importMaskImage(file,job.target);return;}if(job.target==='newSong'){await createSongProject(file,job.settings);return;}if(job.target==='tool'){await receiveToolFile(job,file);return;}if(job.kind==='project'){await importProject(file);return;}const id=uid();await storeMedia(id,file);if(job.kind==='audio'){scene().audio=id;persist();muted=false;notice('Audio added');return;}
 if(job.target==='layer'){colorLayer(job.kind,{media:id});return;}let frames=89;if(job.kind==='video'){const v=document.createElement('video');v.preload='metadata';v.src=mediaURLs.get(id);await new Promise((ok,no)=>{v.onloadedmetadata=ok;v.onerror=no;});if(Number.isFinite(v.duration))frames=Math.max(1,Math.round(v.duration*projectFPS()));v.removeAttribute('src');v.load();}addScene(freshScene(job.kind,{media:id,frames}));}catch(error){message('Import',error.message||'This file could not be opened.');}});
function saveColor(input){const kind=input.dataset.color;if(kind==='bg')draft.color=input.value;else if(kind==='lamp'){draft.light.tint=input.value;draft.light.on=true;}else if(layer())layer().color=input.value;render();}
const soundTrack=new Audio();let currentAudio='';
function updateAudio(){const s=draft||scene(),url=mediaURLs.get(s?.audio);if(!url||!playing||muted){soundTrack.pause();return;}if(currentAudio!==url){soundTrack.src=url;currentAudio=url;}soundTrack.currentTime=(frame+(s.offset||0))/projectFPS();soundTrack.play().catch(()=>{});}
async function paintFrame(s,t){
 const canvas=outputCanvas();const {width,height}=canvas;const ctx=canvas.getContext('2d');ctx.fillStyle=s.color;ctx.fillRect(0,0,width,height);
 async function draw(item,w,h){const type=item.type||item.kind;if(item.osRenderedDataURL){const el=await volumeTexture(item,item.osRenderedDataURL,t);const W=el.naturalWidth||w,H=el.naturalHeight||h,sc=Math.min(w/W,h/H);ctx.drawImage(el,-W*sc/2,-H*sc/2,W*sc,H*sc);return;}if(type==='color'){ctx.fillStyle=item.color;ctx.fillRect(-w/2,-h/2,w,h);return;}if(type==='text'){ctx.font='700 58px '+(item.fontFamily||'-apple-system, Arial');ctx.fillStyle=item.color;ctx.textAlign='center';ctx.textBaseline='middle';ctx.fillText(item.text,0,0,w);return;}const src=mediaURLs.get(item.media);if(!src)return;const el=await volumeTexture(item,src,item===s?sourceAt(s,t)-(s.offset||0):t);const W=el.videoWidth||el.naturalWidth,H=el.videoHeight||el.naturalHeight,scale=Math.max(w/W,h/H);if(item===s&&item.fit==='contain'){const fit=Math.min(w/W,h/H);ctx.drawImage(el,-W*fit/2,-H*fit/2,W*fit,H*fit);return;}ctx.drawImage(el,(W-w/scale)/2,(H-h/scale)/2,w/scale,h/scale,-w/2,-h/2,w,h);}
 ctx.filter=quickFilter(s.quickEffect);ctx.save();const style=sourceStyle(s,t);
 ctx.translate(width*(.5+style.pan/100),height*(.5+style.vertical/100));ctx.rotate(style.angle*Math.PI/180);ctx.scale(style.zoom*style.flip,style.zoom);
 ctx.filter=(quickFilter(s.quickEffect)==='none'?'':quickFilter(s.quickEffect)+' ')+baseFilter(style);
 if(!s.layerCanvas)await draw(s,width,height);ctx.restore();
 for(const l of s.layers){if(!l||!l.active||l.kind==='null')continue;const p=effectivePoseAt(s,l,t),scale=p.size/100*(1+p.depth/180);if(isVolume(l)){let texture;const src=mediaURLs.get(l.media);if(src){texture=await volumeTexture(l,src,t);}if(l.mask){const clipped=maskCanvas(width,height);drawVolume(clipped.getContext('2d'),l,p,s,width,height,texture);applyLayerMask(clipped,l.mask,t);ctx.drawImage(clipped,0,0);}
 else drawVolume(ctx,l,p,s,width,height,texture);continue;}ctx.save();ctx.translate(width*(.5+p.x/100),height*(.5+p.y/100));ctx.rotate((p.roll||0)*Math.PI/180);ctx.scale(scale*Math.cos(p.turn*Math.PI/180)*(l.mirror%2?-1:1),scale*(l.mirror>=2?-1:1));ctx.globalAlpha=p.opacity/100;if(l.mask || l.tilePattern){
     const clipped=maskCanvas(width,height),src=mediaURLs.get(l.media);
     paintMaskContent(clipped,l,src?await volumeTexture(l,src,t):null);
     applyLayerMask(clipped,l.mask,t);ctx.drawImage(clipped,-width/2,-height/2);
 }else await draw(l,width,height);ctx.restore();}return canvas;
}
async function snapshot(){const s=draft||scene();if(!s||screen==='home')return;const c=await paintFrame(s,frame);await deliver(await new Promise(ok=>c.toBlob(ok,'image/png')),'Frame-'+frameTime(frame)+'.png');}
function previewClip(){clearPanel();modal('<h2>Share Video Clip</h2><div class="choices">'+btn('clipSilent','Without Audio')+btn('clipSound','With Audio')+'</div>','menu',true,'left:8px;bottom:calc(var(--bottom) + 105px)');}
async function exportClip(withAudio){const s=scene();if(!s)return;
 if(typeof MediaRecorder==='undefined'||!HTMLCanvasElement.prototype.captureStream){message('Share Video Clip','Video export is unavailable in this viewer. Use the camera button to share a frame.');return;}
 const canvas=outputCanvas();const {width,height}=canvas;const ctx=canvas.getContext('2d'),stream=canvas.captureStream(projectFPS());let audioContext,mediaElement,recorder;
 try{const audioURL=mediaURLs.get(s.audio)||(s.type==='video'?mediaURLs.get(s.media):'');if(withAudio&&audioURL){audioContext=new AudioContext();await audioContext.resume();mediaElement=new Audio(audioURL);mediaElement.currentTime=(s.offset||0)/projectFPS();const dest=audioContext.createMediaStreamDestination();audioContext.createMediaElementSource(mediaElement).connect(dest);dest.stream.getAudioTracks().forEach(track=>stream.addTrack(track));}
 const mime=['video/mp4','video/webm;codecs=vp9','video/webm'].find(t=>MediaRecorder.isTypeSupported(t));recorder=new MediaRecorder(stream,mime?{mimeType:mime}:{});const parts=[];const done=new Promise((resolve,reject)=>{recorder.ondataavailable=e=>{if(e.data.size)parts.push(e.data);};recorder.onstop=()=>resolve(new Blob(parts,{type:recorder.mimeType}));recorder.onerror=e=>reject(e.error);});
 modal('<h2>Preparing clip…</h2><div class="body" id="progress">0%</div>','center');const old=frame;let cancelled=false;
 const first=await paintFrame(s,0);ctx.drawImage(first,0,0);recorder.start();if(mediaElement)await mediaElement.play().catch(()=>{});const start=performance.now();
 while(true){if(!$('#progress')){cancelled=true;break;}const t=Math.min(s.frames,Math.floor((performance.now()-start)*projectFPS()/1000));const image=await paintFrame(s,t);ctx.drawImage(image,0,0);if(!$('#progress')){cancelled=true;break;}$('#progress').textContent=Math.round(t*100/s.frames)+'%';if(t===s.frames)break;await new Promise(r=>setTimeout(r,16));}
 recorder.stop();const result=await done;frame=old;clearPanel();if(!cancelled)await deliver(result,project().title+(recorder.mimeType.includes('mp4')?'.mp4':'.webm'));
 }finally{if(recorder?.state==='recording')recorder.stop();stream.getTracks().forEach(track=>track.stop());mediaElement?.pause();if(audioContext)await audioContext.close();}}
function action(a){
 const [cmd,...rest]=a.split(':'),arg=rest.join(':'),p=project(),s=scene();
 if(cmd==='play'){togglePlay();updateAudio();return;}
 if(playing){pause();updateAudio();render();}
 switch(cmd){
 case 'closePanel':clearPanel();break;
 case 'home':draft=null;clearPanel();screen='home';frame=0;render();break;
 case 'open':openScene();break;
 case 'cycle':if(!p)break;selectCover((pi+1)%projects.length);break;
 case 'selectCover':selectCover(+arg);break;
 case 'coverInfo':modal('<div style="padding:16px 14px;text-align:center;line-height:1.7;font-size:14px"><div>Version: 4</div><div>Supports Project Undo: Yes</div><div>Resolution: '+(p.resolution||'1080p')+'</div><div>Format: '+(p.format||'4x5')+'</div><div>Frame Rate: '+projectFPS()+'fps</div><div>Scenes: '+p.scenes.length+' · '+frameTime(p.scenes.reduce((n,sc)=>n+sc.frames,0))+'</div></div><div style="border-top:1px solid #d9d9de">'+btn('clearUndoData','Delete Undo Data','Delete Undo Data','btn','style="width:100%;height:42px;color:var(--ink);border-bottom:1px solid #e2e2e7"')+btn('closePanel','Close','OK','btn','style="width:100%;height:42px;font-weight:650"')+'</div>');break;
 case 'clearUndoData':undoState=null;clearPanel();notice('Undo data cleared');break;
 case 'insiderInfo':message('OpenStar','100% open-source iOS video editor powered by Metal GPU, 50 atomic shaders (2,738 FX), 3D Engine, 380 bundled assets, and FFmpeg 9.0.3.');break;
 case 'duplicateProject':{const cloned=copy(p);cloned.id=uid();cloned.title=p.title+' Copy';p.scenes.forEach((_,i)=>cloned.scenes[i].id=uid());projects.splice(pi+1,0,cloned);persist();selectCover(pi+1);break;}
 case 'project':pi=+arg;clearPanel();render();break;
 case 'projects':searchList('project');break;
 case 'newProject':projectSetup();break;
 case 'setupOption':changeSetupOption(arg);break;
 case 'setupVideo':openSceneTool('importVideo',setup);break;
 case 'setupSong':pickFile('audio','newSong');pendingFile.settings=setup;break;

 case 'rename':form('Project Name',p.title,'saveName');break;
 case 'saveName':p.title=$('#entry').value.trim()||p.title;persist();clearPanel();render();break;
 case 'deleteProject':modal('<h2>Move to Trash?</h2><div class="body">Would you like to move "'+esc(p.title)+'" to the trash?</div><div class="choices">'+btn('closePanel','Cancel')+btn('doDeleteProject','Move')+'</div>');break;
 case 'doDeleteProject':projects.splice(pi,1);pi=0;persist();clearPanel();render();break;
 case 'quick':menu([['open','Open Project',!p],['newProject','New Project'],['projects','Browse Projects']],'left:8px;top:calc(var(--top) + 105px)');break;
 case 'libraryInfo':message('Effect Library','Open a project and choose New › Multi-Layer. Layout and Color open the effect strips.');break;
 case 'settings':menu([['mute','Preview Audio '+(muted?'Off':'On')],['rename','Rename Project',!p],['restoreProject','Import Project']],'left:8px;bottom:calc(var(--bottom) + 50px)','Settings');break;
 case 'help':message('Projects','Tap the project cover or scissors to edit. Choose New › Multi-Layer to add color, photo, and text layers.');break;
 case 'shareProject':return exportProject();
 case 'restoreProject':pickFile('project','project');break;
 case 'prevScene':case 'nextScene':openScene(si+(cmd==='prevScene'?-1:1));break;
 case 'sceneInfo':message(p.title,p.scenes.length+' scene'+(p.scenes.length===1?'':'s')+' · '+frameTime(s?.frames||0)+' · '+projectFPS()+' fps');break;
 case 'sceneList':menu(p.scenes.map((_,i)=>['selectScene:'+i,'Scene '+(i+1)]),'left:50%;transform:translateX(-50%);bottom:calc(var(--bottom) + 100px)');break;
 case 'selectScene':openScene(+arg);break;
 case 'audio':if(screen==='home')openScene();if(!scene()){message('Audio','Add a scene first.');break;}menu([['importAudio','Import Audio'],['mute',muted?'Unmute Preview':'Mute Preview'],['removeAudio','Remove Audio',!scene().audio]],'left:8px;bottom:calc(var(--bottom) + 50px)','Audio');break;
 case 'importAudio':pickFile('audio','scene');break;
 case 'removeAudio':delete s.audio;persist();clearPanel();break;
 case 'mute':muted=!muted;clearPanel();render();break;
 case 'snapshot':return snapshot();
 case 'editMenu':menu([['copy','Copy',!s],['paste','Paste',!clipboard],['undo','Undo / Redo',!undoState],['merge','Merge Scenes',p.scenes.length<2],['split','Split Scene',!s],['shareDelete','Delete Scene',!s],['shareClip','Share Video Clip',!s]],'left:8px;bottom:calc(var(--bottom) + 103px)');break;
 case 'copy':clipboard=copy(s);clearPanel();notice('Scene copied');break;
 case 'paste':if(clipboard){const c=copy(clipboard);c.id=uid();addScene(c);}break;
 case 'undo':if(undoState&&undoState.id===p.id){const prev=copy(p.scenes);p.scenes=undoState.scenes;undoState.scenes=prev;persist();openScene();}else clearPanel();break;
 case 'merge':if(p.scenes.length>=2){const nextIdx=si<p.scenes.length-1?si+1:si-1;const a=p.scenes[Math.min(si,nextIdx)],b=p.scenes[Math.max(si,nextIdx)];undoState={id:p.id,scenes:copy(p.scenes)};a.frames+=b.frames;p.scenes.splice(Math.max(si,nextIdx),1);persist();openScene(Math.min(si,nextIdx));notice('Merged scenes');}else clearPanel();break;
 case 'split':mode='split';mark=null;clearPanel();render();break;
 case 'exitSplit':mode='';render();break;
 case 'mark':mark=mark===null?frame:null;render();break;
 case 'frameBack':case 'frameAhead':frame=clamp(frame+(cmd==='frameBack'?-1:1),0,total());syncFrame();break;
 case 'confirmSplit':splitPreview();break;
 case 'applySplit':undoState={id:p.id,scenes:copy(p.scenes)};applySplit();break;
 case 'shareDelete':{
    const title=p.scenes.length===1?'Delete Last Scene?':'Delete Scene?';
    modal('<h2>'+title+'</h2><div class="delete-thumb">'+composition(s,frame,true)+'</div><div class="setup-actions">'+btn('deleteScene','Delete')+btn('closePanel','Cancel')+'</div>','delete-confirm');
    seekComposition($('.delete-thumb .coverbox'),s,frame);break;
 }
 case 'deleteScene':undoState={id:p.id,scenes:copy(p.scenes)};p.scenes.splice(si,1);persist();openScene(si);break;
 case 'shareClip':previewClip();break;
 case 'clipSilent':case 'clipSound':return exportClip(cmd==='clipSound');
 case 'addMenu':case 'newMenu':sceneMenu(cmd==='addMenu');break;
 case 'black':addScene(freshScene('black'));break;
 case 'importPhoto':pickFile('photo','scene');break;
 case 'importVideo':case 'record':pickFile('video',cmd==='record'?'record':'scene');break;
 case 'multi':openLayers();break;
 case 'reEffect':openReEffect();break;
 case 'motion':case 'transform':case 'mix':case 'velocity':case 'timing':openSceneTool(cmd);break;
 case 'newSource':openSceneTool(arg);break;
 case 'tool':case 'cancelTool':case 'applyTool':case 'toolPick':case 'toolOption':case 'mixPick':case 'mixFile':case 'mixScene':return toolAction(cmd,arg);
 case 'cancelLayers':openScene(si);break;
 case 'createLayers':undoState={id:p.id,scenes:copy(p.scenes)};p.scenes[si]=draft;persist();openScene(si);break;
 case 'backLayers':screen='layers';clearPanel();render();break;
 case 'layer':{const index=+arg,was=index===li;li=index;render();lastControl=surface.querySelector('[data-a="layer:'+index+'"]');if(!layer())sourceMenu();else if(was)layerMenu();break;}
 case 'layerMenu':layerMenu();break;
 case 'toggleNullAxes':draft.showNullAxes=draft.showNullAxes===false;render();break;
 case 'nullChildren':{
  const tiles=draft.layers.map((lyr,idx)=>{
   if(!lyr||idx===li)return '';
   const linked=lyr.parentIndex===li;
   return btn('toggleChild:'+idx,'Layer '+(idx+1),String(idx+1)+(linked?'°':''),'tile '+(linked?'selected':''));
  }).filter(Boolean).join('');
  modal('<div style="padding:14px;text-align:center;font-size:14px">Choose which layers you want to control with this layer.<br>Tap again to remove a layer.</div><div style="display:flex;flex-wrap:wrap;justify-content:center;gap:8px;padding:0 14px 16px">'+(tiles||'<span style="color:#888">Add another layer first</span>')+'</div><div class="choices" style="grid-template-columns:1fr">'+btn('closePanel','Done')+'</div>');
  break;
 }
 case 'toggleChild':{
  const cIdx=Number(arg);
  if(draft.layers[cIdx]&&cIdx!==li){
   if(draft.layers[cIdx].parentIndex===li)delete draft.layers[cIdx].parentIndex;
   else draft.layers[cIdx].parentIndex=li;
   render();action('nullChildren');
  }
  break;
 }
 case 'linkLayerMenu':linkLayerMenu();break;
 case 'setParent':{
  if(!layer())break;
  if(arg==='none'){delete layer().parentIndex;clearPanel();render();notice('Layer unlinked');break;}
  const pIdx=Number(arg);
  if(Number.isInteger(pIdx)&&pIdx!==li&&draft.layers[pIdx]){
   layer().parentIndex=pIdx;clearPanel();render();notice('Linked to Layer '+(pIdx+1));
  }
  break;
 }
 case 'background':colorPanel('Canvas Color',draft.color,'bg');break;
 case 'layerInfo':message('Layer '+(li+1),'Drag the layer to move it. Pinch to resize, rotate with two fingers, or double tap to reset. Tap the selected layer number for keyframes.');break;
 case 'presets':menu([['resetPose','Reset Transform',!layer()],['clearFx','Clear Effect',!layer()],['mirror','Mirror',!layer()]],'left:60px;top:calc(var(--top) + 43px)','Layer Settings');break;
 case 'replace':sourceMenu();break;
 case 'source':if(arg==='Cancel'){clearPanel();break;}if(arg==='Color'){colorLayer();break;}if(arg==='Text'||arg==='Animated Text'){form('Text','Text','saveText');break;}if(arg==='Photo'||arg==='GIF'||arg==='Overlay'){pickFile('photo','layer');break;}if(arg==='Null Layer'){colorLayer('null');break;}if(arg==='Copy'||arg==='Scene'){const src=arg==='Copy'?clipboard:s;colorLayer(src.type==='black'?'color':src.type,{media:src.media,color:src.sourceColor||src.color,offset:src.offset||0});break;}
 if(arg==='3D Object'){colorLayer('color',{fx:'3D Cube'});draft.threeD=true;render();break;}break;
 case 'layerColor':colorPanel('Layer Color',layer()?.color||'#ffffff','layer');break;
 case 'colorDone':clearPanel();render();break;
 case 'textLayer':form('Text',layer()?.kind==='text'?layer().text:'Text','saveText');break;
 case 'saveText':{const text=$('#entry').value;if(layer()?.kind==='text'){layer().text=text;clearPanel();render();}else colorLayer('text',{text,color:'#252525'});break;}
 case 'editTitle':form('Layer Title',layer()?.title||'','saveTitle');break;
 case 'saveTitle':layer().title=$('#entry').value.trim();clearPanel();break;
 case 'deactivate':layer().active=!layer().active;clearPanel();render();break;
 case 'clearLayer':draft.layers[li]=null;clearPanel();render();break;
 case 'mask':openMask();break;
 case 'maskMode':changeMaskMode(arg);break;
 case 'maskShape':if(shapeNames.includes(arg)){maskSession.value.shape=arg;delete maskSession.value.shapeImage;alphaCache.delete(maskSession.value);clearPanel();render();}break;
 case 'maskTool':return maskTool(arg);
 case 'keyframes':ensureLayer();screen='keys';clearPanel();render();break;
 case 'layout':case 'colorFx':ensureLayer();fxGroup=cmd==='layout'?'layout':'color';favoritesOnly=false;render();break;
 case 'closeFx':fxGroup='';render();break;
 case 'fx':chooseFx(arg);break;
 case 'effectSearch':searchList('fx');break;
 case 'favoriteCurrent':if(layer()?.fx){if(favorites.has(layer().fx))favorites.delete(layer().fx);else favorites.add(layer().fx);persist();}clearPanel();render();break;
 case 'favorites':menu([['favoriteCurrent',favorites.has(layer()?.fx)?'Remove Favorite':'Favorite Current Effect',!layer()?.fx],['filterFav',favoritesOnly?'Show All':'Show Favorites']],'left:5px;bottom:calc(var(--bottom) + 53px)');break;
 case 'filterFav':favoritesOnly=!favoritesOnly;clearPanel();render();break;
 case 'mirror':ensureLayer();modal('<div class="mirror-options">'+['None','Tile','Mirror Horizontal','Mirror Vertical','Mirror Both'].map((label,i)=>btn('setMirror:'+i,label,'<img src="'+asset('mirror-'+i+'.png')+'" alt="">',(layer().tilePattern||0)===i?'on':'')).join('')+'</div>','mirror');break;
 case 'setMirror':{
    layer().tilePattern=Number(arg);layer().mirror=0;render();
    for(const b of overlay.querySelectorAll('.mirror-options button')){
        const selected=b.dataset.a===a;
        b.classList.toggle('on',selected);b.setAttribute('aria-pressed',String(selected));
    }
    break;
 }
 case 'threeD':case 'mode3':draft.threeD=!draft.threeD;render();break;
 case 'lighting':lightPanel();break;
 case 'lightInfo':message('Custom Lighting','Drag the sphere to aim the light. The sliders adjust ambient and directional intensity.');break;
 case 'lightTone':colorPanel('Light Color',draft.light.tint||'#ffffff','lamp');break;
 case 'lightReset':draft.light={on:true,x:43,y:20,ambient:65,power:75};lightPanel();render();break;
 case 'lightLeft':case 'lightRight':draft.light.x=clamp(draft.light.x+(cmd==='lightLeft'?-12:12),0,100);draft.light.on=true;lightPanel();render();break;
 case 'grid':grid=!grid;render();break;
 case 'keyOptions':menu([['keyToggle','Set / Remove Keyframe'],['resetPose','Reset Transform'],['layerColor','Layer Color'],['clearKeys','Clear Keyframes']],'right:7px;top:calc(var(--top) + 45px)');break;
 case 'keyToggle':toggleKey();break;
 case 'curve':curvePanel();break;
 case 'curveSet':setCurve(arg);break;
 case 'quickFx':quickFxPanel();break;
 case 'selectQuick':draft.quickEffect=Number(arg);clearPanel();render();break;
 case 'applyQuick':undoState={id:p.id,scenes:copy(p.scenes)};p.scenes[si]=draft;persist();openScene(si);break;
 case 'speedQuick':previewRate=previewRate===1?.5:previewRate===.5?2:1;render();break;
 case 'colorHistory':showSwatches();break;
 case 'chooseSwatch':applySwatch(arg);break;
 case 'saveSwatch':rememberColor();break;
 case 'colorSettings':showHexEntry();break;
 case 'clearKeys':layer().pose={...poseAt(layer(),frame)};layer().keys=[];clearPanel();render();break;
 case 'resetPose':updatePose(defaults());clearPanel();render();break;
 case 'reset':updatePose({[arg]:defaults()[arg]});render();break;
 case 'clearFx':layer().fx='';clearPanel();render();break;
 case 'prevKey':case 'nextKey':{const k=layer().keys.map(k=>k.frame);frame=cmd==='prevKey'?(k.filter(t=>t<frame).pop()??0):(k.find(t=>t>frame)??total());syncFrame();break;}
 case 'nudgeUp':case 'nudgeDown':case 'nudgeLeft':case 'nudgeRight':case 'center':{const {x,y}=poseAt(layer(),frame);updatePose({x:cmd==='center'?0:x+(cmd==='nudgeLeft'?-1:cmd==='nudgeRight'?1:0),y:cmd==='center'?0:y+(cmd==='nudgeUp'?-1:cmd==='nudgeDown'?1:0)});syncFrame();break;}
 case 'axis':menu([['axisMode:roll','Z Rotation'],['axisMode:pitch','X Rotation'],['axisMode:turn','Y Rotation']],'right:8px;bottom:calc(var(--bottom) + 46px)');break;
 case 'axisMode':axis=arg;clearPanel();render();break;
 }
}
let undoState=null;
function setDial(){
 const d=$('.turn input');if(!d)return;
 d.dataset.r=axis;d.setAttribute('aria-label',({turn:'Y Rotation',roll:'Z Rotation',pitch:'X Rotation'})[axis]);
 d.min=-180;d.max=180;d.value=poseAt(layer(),frame)[axis];
 $('#angle').textContent=Math.round(d.value)+'°';
}
document.addEventListener('click',e=>{const b=e.target.closest('[data-a]');if(b&&surface.contains(b))lastControl=b;if(b&&!b.disabled)Promise.resolve().then(()=>action(b.dataset.a)).catch(err=>message('Editor',err.message||'The operation could not be completed.'));});
document.addEventListener('input',e=>{const r=e.target;if(r.dataset.color){saveColor(r);return;}if(r.id==='lightOn'){draft.light.on=r.checked;render();return;}const name=r.dataset.r,v=Number(r.value);if(!name)return;if(playing){pause();updateAudio();const play=$('[data-a="play"]',surface);if(play){play.innerHTML=ic('play');play.setAttribute('aria-label','Play');if(play.classList.contains('play-disc'))play.removeAttribute('style');}}if(name==='sourcePosition'){frame=v-(draft.offset||0);syncFrame();return;}if(name==='preview'){seekComposition($('.preview-art .coverbox'),scene(),v);return;}if(name==='viewAngle'){draft.viewAngle=v;syncFrame(false);return;}if(name==='fxMix'&&layer()){layer().fxMix=v;const el=$('#val-fxMix');if(el)el.textContent=Math.round(v)+'%';window.dispatchEvent(new CustomEvent('openstar:fxMix',{detail:{mix:v}}));return;}if(name==='quickMix'&&draft){draft.quickMix=v;const el=$('#val-quickMix');if(el)el.textContent=Math.round(v)+'%';const box=$('.re-stage .coverbox');if(box)box.style.filter=quickFilter(draft.quickEffect,v/100);return;}if(name==='time'){frame=v;syncFrame();showTimeBubble();return;}if(['ambient','power'].includes(name)){draft.light[name]=v;draft.light.on=true;$('#lightOn').checked=true;paintLight();render();return;}updatePose({[name]:v});syncFrame(false);if(r.closest('.turn'))setDial();});
document.addEventListener('keydown',e=>{if(e.key==='Escape'){if(panel)clearPanel();else if(screen==='mask'||screen==='maskDetail')maskTool('cancel');else if(Object.hasOwn(toolTitles,screen))action('cancelTool');else if(screen==='reEffect')action('cancelLayers');else if(screen==='keys')action('backLayers');else if(screen==='layers')action('cancelLayers');else if(screen==='scene')action('home');}if(e.target.id==='entry'&&e.key==='Enter')$('.choices button:last-child',overlay)?.click();if(e.key===' '&&!panel&&screen!=='home'&&!maskSession&&e.target===document.body){e.preventDefault();action('play');}
 if(e.key==='Tab'&&panel){const focusable=[...overlay.querySelectorAll('button:not([disabled]),input')];if(!focusable.length)return;const first=focusable[0],last=focusable[focusable.length-1];if(e.shiftKey&&document.activeElement===first){e.preventDefault();last.focus();}else if(!e.shiftKey&&(document.activeElement===last||!overlay.contains(document.activeElement))){e.preventDefault();first.focus();}}});
const touches=new Map();let gesture=null,lastTap=0;
function startGesture(){const points=[...touches.values()],a=points[0],b=points[1];if(!a||!layer())return;const rect=$('.art').getBoundingClientRect();gesture={pose:{...poseAt(layer(),frame)},x:b?(a.x+b.x)/2:a.x,y:b?(a.y+b.y)/2:a.y,dist:b?Math.hypot(b.x-a.x,b.y-a.y):0,angle:b?Math.atan2(b.y-a.y,b.x-a.x):0,width:rect.width,height:rect.height,moved:false};}
let aiming=false;
document.addEventListener('pointerdown',e=>{if(e.target.closest('.orb')){aiming=e.pointerId;e.target.setPointerCapture(e.pointerId);aim(e);return;}const art=e.target.closest('.art');if(!art||!layer()||panel)return;art.setPointerCapture(e.pointerId);touches.set(e.pointerId,{x:e.clientX,y:e.clientY});startGesture();});
function aim(e){const r=$('.orb').getBoundingClientRect(),l=draft.light;l.x=clamp((e.clientX-r.left)*100/r.width,0,100);l.y=clamp((e.clientY-r.top)*100/r.height,0,100);l.on=true;$('#lightOn').checked=true;paintLight();syncFrame(false);}
document.addEventListener('pointermove',e=>{if(aiming===e.pointerId){aim(e);return;}if(!touches.has(e.pointerId)||!gesture)return;touches.set(e.pointerId,{x:e.clientX,y:e.clientY});const [a,b]=touches.values(),g=gesture,dx=(b?(a.x+b.x)/2:a.x)-g.x,dy=(b?(a.y+b.y)/2:a.y)-g.y;
 if(Math.abs(dx)+Math.abs(dy)>2||b)g.moved=true;const pose={x:g.pose.x+dx*100/g.width,y:g.pose.y+dy*100/g.height};if(b&&g.dist){pose.size=clamp(g.pose.size*Math.hypot(b.x-a.x,b.y-a.y)/g.dist,1,200);pose.roll=g.pose.roll+(Math.atan2(b.y-a.y,b.x-a.x)-g.angle)*180/Math.PI;}updatePose(pose);syncFrame(false);});
function release(e){if(aiming===e.pointerId)aiming=false;if(!touches.delete(e.pointerId))return;if(touches.size){startGesture();return;}if(e.type==='pointerup'&&!gesture?.moved){const now=performance.now();if(now-lastTap<310)action('resetPose');lastTap=now;}gesture=null;}
document.addEventListener('pointerup',release);document.addEventListener('pointercancel',release);
window.addEventListener('resize',fit);document.addEventListener('visibilitychange',()=>{if(document.hidden){pause();soundTrack.pause();render();}});
initializeInterface();fit();render();loadMedia();

