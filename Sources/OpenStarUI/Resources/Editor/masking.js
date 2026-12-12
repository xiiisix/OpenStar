'use strict';

const maskModes = ['Shape','Color','Erase','None'];
const shapeNames = ['Diamond','Circle','Rectangle','Rounded Rectangle'];
const legacyMasks = ['circle(48%)','inset(8% round 15%)'];
let maskSession;
const alphaCache = new WeakMap();

function maskDefaults() {
    return {mode:'Shape',shape:'Diamond',x:.5,y:.5,scale:1,stretchX:1,stretchY:1,feather:0,angle:0,key:'#00ff00',tolerance:.15,strokes:[]};
}
function readMask(value) {
    const m=maskDefaults();
    if (typeof value==='object' && value) return {...m,...copy(value)};
    if (legacyMasks.includes(value)) {
        m.shape=value===legacyMasks[0]?'Circle':'Rounded Rectangle';
        m.scale=value===legacyMasks[0] ? .96 : .84;
    }
    return m;
}
function validMask(m) {
    if (!m || legacyMasks.includes(m)) return true;
    const inRange=(v,a,b)=>Number.isFinite(v)&&v>=a&&v<=b;
    return maskModes.includes(m.mode) && shapeNames.includes(m.shape) &&
        inRange(m.x,-2,3) && inRange(m.y,-2,3) && inRange(m.scale,.05,5) &&
        ['stretchX','stretchY'].every(k=>m[k]===undefined||inRange(m[k],.05,2)) &&
        (m.feather===undefined||inRange(m.feather,0,1)) && Number.isFinite(m.angle) && /^#[0-9a-f]{6}$/i.test(m.key) && inRange(m.tolerance,0,1) &&
        [m.silhouette,m.shapeImage].every(validSilhouette) &&
        Array.isArray(m.strokes) && m.strokes.every(s=>s && ['erase','draw'].includes(s.tool) &&
            (s.frame===undefined||(Number.isInteger(s.frame)&&inRange(s.frame,0,108000))) && inRange(s.size,.005,.5) && inRange(s.hardness,0,1) && Array.isArray(s.points) &&
            s.points.every(p=>Array.isArray(p)&&p.length===2&&p.every(n=>inRange(n,0,1))));
}
function validSilhouette(data) {
    if(!data)return true;
    return [data.width,data.height].every(v=>Number.isInteger(v)&&v>0&&v<=2048) &&
        typeof data.bytes==='string' && data.bytes.length===4*Math.ceil(data.width*data.height/3) &&
        /^[A-Za-z0-9+/]*={0,2}$/.test(data.bytes);
}
function maskCanvas(w,h) {
    const c=document.createElement('canvas');
    c.width=w; c.height=h;
    return c;
}
function paintStroke(ctx,s,w,h) {
    const radius=Math.max(.5,Math.min(w,h)*s.size/2);
    ctx.globalCompositeOperation=s.tool==='erase'?'destination-out':'source-over';
    // Stamp at a fraction of the brush radius to keep fast drags continuous.
    function stamp(x,y) {
        ctx.fillStyle='#fff';
        if (s.hardness<1) {
            const fade=ctx.createRadialGradient(x,y,radius*s.hardness,x,y,radius);
            fade.addColorStop(0,'white'); fade.addColorStop(1,'transparent'); ctx.fillStyle=fade;
        }
        ctx.beginPath(); ctx.arc(x,y,radius,0,2*Math.PI); ctx.fill();
    }
    let prev;
    for (const p of s.points) {
        const x=p[0]*w,y=p[1]*h;
        if (!prev) stamp(x,y);
        else {
            const dx=x-prev[0],dy=y-prev[1],steps=Math.ceil(Math.hypot(dx,dy)/Math.max(1,radius*.3));
            for(let i=1;i<=steps;i++) stamp(prev[0]+dx*i/steps,prev[1]+dy*i/steps);
        }
        prev=[x,y];
    }
}
function maskAlpha(m,w,h,time) {
    const cached=alphaCache.get(m);
    if (cached?.canvas.width===w && cached.canvas.height===h && (!m.moving||cached.time===time)) return cached.canvas;
    const c=maskCanvas(w,h),ctx=c.getContext('2d');
    ctx.fillStyle='#fff';
    if(m.mode==='Shape') {
        ctx.translate(w*m.x,h*m.y); ctx.rotate(m.angle);ctx.scale(m.stretchX||1,m.stretchY||1);
        const a=w*m.scale/2,b=h*m.scale/2;
        ctx.beginPath();
        if(m.shapeImage)ctx.drawImage(silhouetteCanvas(m.shapeImage),-a,-b,2*a,2*b);
        else if(m.shape==='Circle') ctx.arc(0,0,Math.min(a,b),0,Math.PI*2);
        else if(m.shape==='Rectangle') ctx.rect(-a,-b,2*a,2*b);
        else if(m.shape==='Rounded Rectangle') ctx.roundRect(-a,-b,2*a,2*b,Math.min(a,b)*.3);
        else {ctx.moveTo(0,-b);ctx.lineTo(a,0);ctx.lineTo(0,b);ctx.lineTo(-a,0);ctx.closePath();}
        ctx.fill();
        if(m.feather)featherShape(ctx,w,h,Math.max(1,Math.round(m.feather*Math.min(w,h)*.05)));
        if(m.inverted){
            ctx.setTransform(1,0,0,1,0,0);ctx.globalCompositeOperation='xor';ctx.fillRect(0,0,w,h);
        }
    } else {
        if(m.mode==='Erase' && m.silhouette) ctx.drawImage(silhouetteCanvas(m.silhouette),0,0,w,h);
        else ctx.fillRect(0,0,w,h);
        if(m.mode==='Erase') for(const s of m.strokes) {
            if(!m.moving||s.frame===undefined||s.frame===time)paintStroke(ctx,s,w,h);
        }
    }
    alphaCache.set(m,{canvas:c,time}); return c;
}
// A separable alpha blur also works on iOS versions without CanvasRenderingContext2D.filter.
function featherShape(ctx,w,h,radius){
    const pixels=ctx.getImageData(0,0,w,h),data=pixels.data,temp=new Uint8ClampedArray(w*h),span=2*radius+1;
    for(let y=0;y<h;y++){
        const base=y*w;let sum=0;
        for(let x=0;x<=Math.min(radius,w-1);x++)sum+=data[(base+x)*4+3];
        for(let x=0;x<w;x++){
            temp[base+x]=sum/span;
            if(x>=radius)sum-=data[(base+x-radius)*4+3];
            if(x+radius+1<w)sum+=data[(base+x+radius+1)*4+3];
        }
    }
    for(let x=0;x<w;x++){
        let sum=0;
        for(let y=0;y<=Math.min(radius,h-1);y++)sum+=temp[y*w+x];
        for(let y=0;y<h;y++){
            data[(y*w+x)*4+3]=sum/span;
            if(y>=radius)sum-=temp[(y-radius)*w+x];
            if(y+radius+1<h)sum+=temp[(y+radius+1)*w+x];
        }
    }
    ctx.putImageData(pixels,0,0);
}
function applyLayerMask(canvas,value,time=0) {
    if (!value) return;
    const m=typeof value==='string'?readMask(value):value;
    const {width:w,height:h}=canvas,ctx=canvas.getContext('2d');
    if(m.mode==='Color') {
        const pixels=ctx.getImageData(0,0,w,h),d=pixels.data;
        const key=parseInt(m.key.slice(1),16),r=key>>16,g=key>>8&255,b=key&255;
        const threshold=m.tolerance*255;
        for(let i=0;i<d.length;i+=4) {
            const delta=Math.max(Math.abs(d[i]-r),Math.abs(d[i+1]-g),Math.abs(d[i+2]-b));
            d[i+3]=Math.round(d[i+3]*clamp((delta-threshold)/8,0,1));
        }
        ctx.putImageData(pixels,0,0);
    } else if(m.mode!=='None') {
        ctx.save(); ctx.globalCompositeOperation='destination-in';
        ctx.drawImage(maskAlpha(m,w,h,time),0,0); ctx.restore();
    }
}
function paintMaskContent(canvas,l,source,tile=true) {
    const {width:w,height:h}=canvas,ctx=canvas.getContext('2d');
    ctx.clearRect(0,0,w,h);
    if(tile && l.tilePattern && l.kind!=='color'){
        const cell=maskCanvas(Math.max(1,Math.round(w/3)),Math.max(1,Math.round(h/3)));
        paintMaskContent(cell,l,source,false);
        for(let row=0;row<3;row++)for(let col=0;col<3;col++){
            const flipX=[2,4].includes(l.tilePattern)&&col===1,flipY=[3,4].includes(l.tilePattern)&&row===1;
            ctx.save();ctx.translate((col+Number(flipX))*w/3,(row+Number(flipY))*h/3);
            ctx.scale(flipX?-1:1,flipY?-1:1);ctx.drawImage(cell,0,0,w/3,h/3);ctx.restore();
        }
        return;
    }
    if(l.kind==='color') {ctx.fillStyle=l.color;ctx.fillRect(0,0,w,h);}
    else if(l.kind==='text') {
        ctx.font='650 '+Math.round(w*32/320)+'px -apple-system,Arial';
        ctx.textBaseline='middle';ctx.textAlign='center';ctx.fillStyle=l.color;ctx.fillText(l.text,w/2,h/2,w);
    } else if(source) {
        const sw=source.naturalWidth||source.videoWidth,sh=source.naturalHeight||source.videoHeight;
        if(!sw||!sh||(source.tagName==='VIDEO'&&source.readyState<2)) return;
        const scale=Math.max(w/sw,h/sh),cw=w/scale,ch=h/scale;
        ctx.drawImage(source,(sw-cw)/2,(sh-ch)/2,cw,ch,0,0,w,h);
    }
}
function paintMaskedPreview(box,l,value,time=0) {
    const canvas=box.querySelector('canvas'),source=box.querySelector('img,video');
    const ratio=Math.min(2,window.devicePixelRatio||1);
    const w=Math.max(1,Math.round(box.clientWidth*ratio)),h=Math.max(1,Math.round(box.clientHeight*ratio));
    if(canvas.width!==w||canvas.height!==h){canvas.width=w;canvas.height=h;}
    box.maskTime=time;paintMaskContent(canvas,l,source); applyLayerMask(canvas,value,time);
    if(source && !source.dataset.maskBound) {
        source.dataset.maskBound='1';
        const refresh=()=>{if(box.isConnected)paintMaskedPreview(box,l,value,box.maskTime);};
        for(const event of ['load','loadeddata','seeked']) source.addEventListener(event,refresh);
    }
}
function maskPixels(l) {
    return '<canvas class="mask-pixels"></canvas><div class="mask-source">'+mediaHTML(l,true)+'</div>';
}
function updateMaskedLayers(root,s,time=0) {
    for(const el of root.querySelectorAll('.masked-flat')) {
        const l=s.layers[+el.dataset.material];
        if(l?.mask) paintMaskedPreview(el,l,l.mask,time);
    }
}
function openMask() {
    if(!layer())return;
    maskSession={value:readMask(layer().mask),checker:true,grid:false,scaleAxis:'scale',edgeAxis:'angle',size:.11,hardness:.85,tool:'erase',redo:[],zoom:1,pointers:new Map(),contacts:new Map()};
    clearPanel();screen='mask';render();
}
function maskButton(action,label,content,extra='') {
    return btn('maskTool:'+action,label,content,'mask-button',extra);
}
function maskEditorView() {
    const session=maskSession,m=session.value,detail=screen==='maskDetail';
    const top='<header class="bar screen-head mask-head">'+btn('maskTool:cancel','Cancel')+
        (detail?'':btn('maskTool:share','Mask options','☰','icon'))+'<strong>'+(detail?'Mask Detail':'Edit Mask')+'</strong>'+
        icon('maskTool:info','Mask help','info')+btn('maskTool:done','Done')+'</header>';
    const tabs=maskModes.map(mode=>btn('maskMode:'+mode,mode,mode,'','aria-pressed="'+(m.mode===mode)+'"')).join('');
    const checker=maskButton('checker','Toggle transparency grid','<i class="mask-check-icon"></i>','aria-pressed="'+session.checker+'"');
    const context=session.context;
    const before=context?'<div class="mask-context below">'+materials({...draft,layers:draft.layers.map((l,i)=>i!==li&&(context==='others'||i<li)?l:null)},frame)+'</div>':'';
    const after=context==='all'?'<div class="mask-context above">'+materials({...draft,layers:draft.layers.map((l,i)=>i>li?l:null)},frame)+'</div>':'';
    const stage='<div class="mask-stage '+(session.checker?'checker':'')+(session.grid?' ruled':'')+'">'+before+'<div class="mask-subject">'+maskPixels(layer())+'</div>'+after+'</div>';
    if(detail) {
        const controls=maskButton('brush','Brush tool',vectorIcon('brush'))+
            maskButton('undo','Undo stroke','↶',m.strokes.length?'':'disabled')+
            maskButton('size','Brush size','<i class="brush-dot"></i>')+
            maskButton('hardness','Brush hardness','<i class="brush-dot soft"></i>')+
            maskButton('redo','Redo stroke','↷',session.redo.length?'':'disabled')+maskButton('resetZoom','Reset detail zoom','1×');
        const video=layer().kind==='video';
        const person=maskButton('person','Mask person','<svg viewBox="0 0 24 24" fill="currentColor"><circle cx="12" cy="7" r="4"/><path d="M3 21v-3c0-6 4-9 9-9s9 3 9 9v3z"/></svg>',canMaskPerson() && !session.busy?'':'disabled');
        const moving=video?maskButton('moving','Moving mask mode','▧','aria-pressed="'+!!m.moving+'"'):'';
        const timeline=video?'<div class="mask-frames">'+icon('maskTool:previous','Previous mask frame','left')+
            '<input type="range" aria-label="Mask frame" data-mask-frame min="0" max="'+draft.frames+'" value="'+frame+'">'+
            icon('maskTool:next','Next mask frame','right')+'</div>':'';
        return top+'<section class="mask-work detail '+(video?'video-mask':'')+'"><div class="detail-options">'+person+moving+checker+'</div><div class="mask-area">'+stage+'</div>'+timeline+'<div class="detail-tools">'+controls+'</div></section>';
    }
    let rail='',hint='';
    if(m.mode==='Shape'){
        hint='One finger to drag, two fingers to resize and rotate, double tap to reset.';
        rail=maskButton('shapes','Choose mask shape','☰')+maskButton('invert','Invert shape mask','◐','aria-pressed="'+!!m.inverted+'"')+
            ['up','left','right','down'].map(dir=>maskButton('nudge-'+dir,'Move mask '+dir,vectorIcon(dir))).join('');
    } else if(m.mode==='Erase'){
        rail=maskButton('detail','Mask Detail','<span class="mask-zoom">'+vectorIcon('search')+'<b>+</b></span>');
    } else if(m.mode==='Color'){
        rail=maskButton('sample','Pick a color from the layer','<i class="key-chip" style="background:'+m.key+'"></i>','aria-pressed="'+!!session.sampling+'"');
        if(session.sampling)hint='Tap a color in the preview.';
    }
    const slider=maskAdjustments(session);
    return top+'<section class="mask-work"><div class="mask-tabs">'+tabs+'</div><div class="mask-hint">'+hint+'</div><div class="mask-main"><div class="mask-area">'+stage+'</div><aside class="mask-rail '+(m.mode==='Shape'?'shape-rail':'')+'"><div class="mask-rail-buttons">'+rail+'</div>'+slider+'</aside></div><div class="mask-display">'+checker+maskButton('grid','Toggle alignment grid',vectorIcon('grid'),'aria-pressed="'+session.grid+'"')+'</div></section>';
}
function maskAdjustments(s){
    const m=s.value;
    if(m.mode!=='Shape'&&m.mode!=='Color')return '';
    function control(key,label,value,min,max,button){
        return '<div class="mask-adjust"><output>'+value+(key==='angle'?'°':'%')+'</output><div class="mask-slider-space"><input type="range" class="mask-level" data-mask-level="'+key+'" aria-label="'+label+'" min="'+min+'" max="'+max+'" value="'+value+'"></div>'+button+'</div>';
    }
    if(m.mode==='Color')return control('tolerance','Color tolerance',Math.round(m.tolerance*100),0,100,'');
    const names={scale:'Mask size',stretchX:'Horizontal stretch',stretchY:'Vertical stretch'};
    const axis=s.scaleAxis,edge=s.edgeAxis;
    const primary=control(axis,names[axis],Math.round(m[axis]*100),5,200,maskButton('axis','Change scale axis',{scale:'⊕',stretchX:'↔',stretchY:'↕'}[axis]));
    const secondary=control(edge,edge==='angle'?'Mask rotation':'Edge feathering',Math.round(edge==='angle'?m.angle*180/Math.PI:m.feather*100),edge==='angle'?-180:0,edge==='angle'?180:100,maskButton('edge','Switch rotation and feathering',edge==='angle'?'⟳':'◌'));
    return '<div class="mask-adjust-pair">'+primary+secondary+'</div>';
}
function refreshMaskEditor() {
    const box=surface.querySelector('.mask-stage');
    if(box && maskSession) {
        if(screen==='maskDetail')box.style.transform='scale('+maskSession.zoom+')';
        paintMaskedPreview(box.querySelector('.mask-subject'),layer(),maskSession.value,frame);
        for(const sibling of box.querySelectorAll('.mask-context')){
            updateMaskedLayers(sibling,draft,frame);updateVolumes(draft,frame,sibling);
        }
    }
}
function changeMaskMode(mode) {
    if(!maskModes.includes(mode))return;
    maskSession.value.mode=mode; maskSession.sampling=false; alphaCache.delete(maskSession.value); render();
}
function maskTool(cmd) {
    const s=maskSession,m=s.value,detail=screen==='maskDetail';
    switch(cmd){
        case 'done':case 'cancel':
            if(detail){
                if(cmd==='cancel'){s.value=s.beforeDetail;s.redo=[];}
                screen='mask';
            }else{
                if(cmd==='done')layer().mask=m.mode==='None'?'':copy(m);
                screen='layers';maskSession=null;
            }
            clearPanel();render();return;
        case 'previous':case 'next':setMaskFrame(frame+(cmd==='next'?1:-1));return;
        case 'moving':m.moving=!m.moving;break;
        case 'resetZoom':s.zoom=1;break;
        case 'person':return maskPerson();
        case 'detail':s.beforeDetail=copy(m);s.zoom=1;s.redo=[];screen='maskDetail';render();return;
        case 'brush':menu([['maskTool:erase','Erase'],['maskTool:draw','Draw']],'','Brush');return;
        case 'erase':case 'draw':s.tool=cmd;break;
        case 'axis':{const axes=['scale','stretchX','stretchY'];s.scaleAxis=axes[(axes.indexOf(s.scaleAxis)+1)%axes.length];break;}
        case 'edge':s.edgeAxis=s.edgeAxis==='angle'?'feather':'angle';break;
        case 'invert':m.inverted=!m.inverted;break;
        case 'nudge-up':case 'nudge-down':case 'nudge-left':case 'nudge-right':{
            const canvas=surface.querySelector('.mask-subject canvas');
            const horizontal=cmd.endsWith('left')||cmd.endsWith('right'),key=horizontal?'x':'y';
            const step=(cmd.endsWith('left')||cmd.endsWith('up')?-1:1)/(horizontal?canvas.width:canvas.height);
            m[key]=clamp(m[key]+step,-2,3);break;
        }
        case 'others':case 'all':s.context=s.context===cmd?'':cmd;break;
        case 'importShape':case 'importErase':pickFile('photo',cmd);return;
        case 'checker':s.checker=!s.checker;break;
        case 'grid':s.grid=!s.grid;break;
        case 'shapes':menu(shapeNames.map(n=>['maskShape:'+n,n]),'','Shape');return;
        case 'size':case 'hardness':{
            const label=cmd==='size'?'Brush Size':'Brush Hardness';
            modal('<h2>'+label+'</h2><input class="brush-slider" data-brush="'+cmd+'" type="range" min="'+(cmd==='size'?1:0)+'" max="'+(cmd==='size'?50:100)+'" value="'+Math.round(s[cmd]*100)+'" aria-label="'+label+'"><div class="choices">'+btn('closePanel','Done')+'</div>','center');return;
        }
        case 'undo':if(m.strokes.length)s.redo.push(m.strokes.pop());break;
        case 'redo':if(s.redo.length)m.strokes.push(s.redo.pop());break;
        case 'sample':s.sampling=!s.sampling;break;
        case 'share':menu([['maskTool:export','Export Mask'],['maskTool:importShape','Import as Shape Mask'],['maskTool:importErase','Import as Erase Mask'],['maskTool:others',s.context==='others'?'Hide Other Layers':'Show Other Layers'],['maskTool:all',s.context==='all'?'Hide All Layers':'Show All Layers']],'','');return;
        case 'export':{
            const source=surface.querySelector('.mask-subject canvas'),c=maskCanvas(source.width,source.height),ctx=c.getContext('2d');
            ctx.drawImage(source,0,0);ctx.globalCompositeOperation='source-in';ctx.fillStyle='#fff';ctx.fillRect(0,0,c.width,c.height);
            ctx.globalCompositeOperation='destination-over';ctx.fillStyle='#000';ctx.fillRect(0,0,c.width,c.height);
            clearPanel();return new Promise(ok=>c.toBlob(ok,'image/png')).then(blob=>deliver(blob,'Mask.png'));
        }
        case 'info':message(detail?'Mask Detail':'Edit Mask',detail?'Use Erase to hide part of the layer and Draw to bring it back. Adjust brush size and hardness below the preview.':'Shape clips the layer. Color removes a sampled color. Erase opens Mask Detail for brush edits. Choose None to remove the mask.');return;
    }
    clearPanel();alphaCache.delete(m);render();
}
function maskPointer(e) {
    const box=e.target.closest('.mask-stage'),s=maskSession;
    if(!s||!box||!surface.contains(box)||panel)return;
    const m=s.value,r=box.getBoundingClientRect(),x=clamp((e.clientX-r.x)/r.width,0,1),y=clamp((e.clientY-r.y)/r.height,0,1),p=[x,y];
    if(e.type==='pointerdown') {
        if(m.mode==='Color'&&s.sampling){
            const c=box.querySelector('.mask-subject canvas');paintMaskContent(c,layer(),box.querySelector('.mask-subject img,.mask-subject video'));
            const rgb=c.getContext('2d').getImageData(Math.min(c.width-1,Math.floor(x*c.width)),Math.min(c.height-1,Math.floor(y*c.height)),1,1).data;
            m.key='#'+[...rgb.slice(0,3)].map(v=>v.toString(16).padStart(2,'0')).join('');s.sampling=false;render();return;
        }
        if(screen!=='maskDetail'&&m.mode!=='Shape')return;
        if(s.pointers.size>=2)return;
        box.setPointerCapture(e.pointerId);s.pointers.set(e.pointerId,p);s.contacts.set(e.pointerId,[e.clientX,e.clientY]);
        if(screen==='maskDetail'){
            if(s.pointers.size===2){
                if(s.stroke){m.strokes.pop();s.stroke=null;}
                const [a,b]=s.contacts.values();
                s.pinch={initial:s.zoom,distance:Math.max(1,Math.hypot(b[0]-a[0],b[1]-a[1]))};
            }else{
                s.stroke={tool:s.tool,size:s.size,hardness:s.hardness,points:[p]};
                if(m.moving)s.stroke.frame=frame;
                m.strokes.push(s.stroke);s.redo=[];
            }
        }else {
            const pts=[...s.pointers.values()];s.origin={pts,x:m.x,y:m.y,scale:m.scale,angle:m.angle};s.dragged=false;
        }
    }else{
        if(!s.pointers.has(e.pointerId))return;
        if(e.type==='pointerup'||e.type==='pointercancel'){
            s.pointers.delete(e.pointerId);s.contacts.delete(e.pointerId);
            if(s.pinch){if(!s.pointers.size)s.pinch=null;return;}
            if(s.stroke){s.stroke=null;render();return;}
            if(s.pointers.size){s.origin={pts:[...s.pointers.values()],x:m.x,y:m.y,scale:m.scale,angle:m.angle};s.dragged=true;}
            else if(!s.dragged&&e.type==='pointerup'){
                const now=performance.now();
                if(s.tap && now-s.tap.time<320&&Math.hypot((x-s.tap.x)*r.width,(y-s.tap.y)*r.height)<20){
                    Object.assign(m,{x:.5,y:.5,scale:1,stretchX:1,stretchY:1,angle:0});s.tap=null;alphaCache.delete(m);render();
                }else s.tap={time:now,x,y};
            }
            return;
        }
        s.pointers.set(e.pointerId,p);s.contacts.set(e.pointerId,[e.clientX,e.clientY]);
        if(s.pinch){
            const [a,b]=s.contacts.values();
            if(b){
                // Use physical contact coordinates so changing the preview scale does not feed back into the pinch.
                s.zoom=clamp(s.pinch.initial*Math.hypot(b[0]-a[0],b[1]-a[1])/s.pinch.distance,1,5);
                box.style.transform='scale('+s.zoom+')';
            }
            return;
        }
        if(s.stroke) s.stroke.points.push(p);
        else{
            const [a,b]=s.pointers.values(),[aa,bb]=s.origin.pts;
            const center=(a,b,i)=>b?(a[i]+b[i])/2:a[i];
            const dx=center(a,b,0)-center(aa,bb,0),dy=center(a,b,1)-center(aa,bb,1);
            s.dragged ||= Math.abs(dx)*r.width+Math.abs(dy)*r.height>3||!!b;
            m.x=clamp(s.origin.x+dx,-2,3);m.y=clamp(s.origin.y+dy,-2,3);
            if(b&&bb){
                const vx=(b[0]-a[0])*r.width,vy=(b[1]-a[1])*r.height,ox=(bb[0]-aa[0])*r.width,oy=(bb[1]-aa[1])*r.height;
                m.scale=clamp(s.origin.scale*Math.hypot(vx,vy)/Math.max(1,Math.hypot(ox,oy)),.05,2);
                m.angle=s.origin.angle+Math.atan2(vy,vx)-Math.atan2(oy,ox);
                const level=surface.querySelector('[data-mask-level="scale"]');
                if(level){level.value=Math.round(m.scale*100);level.closest('.mask-adjust').querySelector('output').value=level.value+'%';}
                const dial=surface.querySelector('[data-mask-level="angle"]');
                if(dial){dial.value=Math.round(m.angle*180/Math.PI);dial.closest('.mask-adjust').querySelector('output').value=dial.value+'°';}
            }
        }
    }
    alphaCache.delete(m);refreshMaskEditor();
}
for(const event of ['pointerdown','pointermove','pointerup','pointercancel'])document.addEventListener(event,maskPointer);
document.addEventListener('input',e=>{
    if(!maskSession)return;
    if(e.target.hasAttribute('data-mask-frame'))setMaskFrame(Number(e.target.value));
    else if(e.target.hasAttribute('data-mask-level')){
        const m=maskSession.value,key=e.target.dataset.maskLevel;
        m[key]=key==='angle'?Number(e.target.value)*Math.PI/180:Number(e.target.value)/100;
        e.target.closest('.mask-adjust').querySelector('output').value=e.target.value+(key==='angle'?'°':'%');
        alphaCache.delete(m);refreshMaskEditor();
    }else if(e.target.dataset.brush)maskSession[e.target.dataset.brush]=Number(e.target.value)/100;
});

function setMaskFrame(value) {
    frame=clamp(value,0,draft.frames);
    surface.querySelector('[data-mask-frame]').value=frame;
    syncFrame();refreshMaskEditor();
}
const silhouettes=new WeakMap();
function silhouetteCanvas(data) {
    if(silhouettes.has(data))return silhouettes.get(data);
    const c=maskCanvas(data.width,data.height),ctx=c.getContext('2d'),img=ctx.createImageData(c.width,c.height);
    const bytes=atob(data.bytes);
    for(let i=0;i<bytes.length;i++){
        img.data[4*i]=img.data[4*i+1]=img.data[4*i+2]=255;
        img.data[4*i+3]=bytes.charCodeAt(i);
    }
    ctx.putImageData(img,0,0);silhouettes.set(data,c);return c;
}
function canMaskPerson(){
    return !!window.webkit?.messageHandlers?.personMask && ['photo','video'].includes(layer()?.kind);
}
async function maskPerson(){
    if(!canMaskPerson() || maskSession.busy)return;
    const session=maskSession,detail=session.beforeDetail,box=surface.querySelector('.mask-subject'),input=box.querySelector('img,video');
    if(!(input?.naturalWidth||input?.videoWidth)){notice('The layer is still loading.');return;}
    session.busy=true;
    surface.querySelector('[data-a="maskTool:person"]').disabled=true;
    try{
        const c=box.querySelector('canvas'),sample=maskCanvas(c.width,c.height);
        paintMaskContent(sample,layer(),input);
        const result=await window.webkit.messageHandlers.personMask.postMessage(sample.toDataURL('image/jpeg',.9).split(',')[1]);
        if(session!==maskSession||detail!==session.beforeDetail||screen!=='maskDetail')return;
        session.value.silhouette=result;alphaCache.delete(session.value);refreshMaskEditor();
    }catch{
        if(session===maskSession && screen==='maskDetail')notice('A person could not be isolated in this frame.');
    }finally{
        session.busy=false;
        const button=surface.querySelector('[data-a="maskTool:person"]');
        if(button && session===maskSession)button.disabled=!canMaskPerson();
    }
}

async function importMaskImage(file,target){
    const session=maskSession,img=new Image(),url=URL.createObjectURL(file);
    try{
        img.src=url;await img.decode();
        if(session!==maskSession||screen!=='mask')return;
        const scale=Math.min(1,384/Math.max(img.naturalWidth,img.naturalHeight));
        const c=maskCanvas(Math.max(1,Math.round(img.naturalWidth*scale)),Math.max(1,Math.round(img.naturalHeight*scale)));
        const ctx=c.getContext('2d');ctx.drawImage(img,0,0,c.width,c.height);
        const rgba=ctx.getImageData(0,0,c.width,c.height).data,bytes=new Uint8Array(c.width*c.height);
        for(let i=0;i<bytes.length;i++){
            const k=i*4;bytes[i]=Math.round((.2126*rgba[k]+.7152*rgba[k+1]+.0722*rgba[k+2])*rgba[k+3]/255);
        }
        let binary='';
        for(let i=0;i<bytes.length;i+=4096)binary+=String.fromCharCode(...bytes.subarray(i,i+4096));
        const asset={width:c.width,height:c.height,bytes:btoa(binary)},m=session.value;
        if(target==='importShape'){m.shapeImage=asset;changeMaskMode('Shape');}
        else {m.silhouette=asset;m.strokes=[];session.redo=[];changeMaskMode('Erase');}
    }finally{URL.revokeObjectURL(url);}
}
