'use strict';
let currentView = '', lastTray = '', lastControl = null, coverGesture, blockCardClick = 0;
let previewRate = 1, bubbleTimer, lastLayerScroll=0;
const reduceMotion = matchMedia('(prefers-reduced-motion: reduce)');
function animateElement(el, frames, duration = 240) {
    if (!el || reduceMotion.matches) return null;
    return el.animate(frames, {duration, easing:'cubic-bezier(.22,.75,.18,1)'});
}

function drawInterface() {
    const changed = currentView && currentView !== screen;
    const oldView = currentView;
    const previousRail=$('.rail',surface);
    if(previousRail)lastLayerScroll=previousRail.scrollTop;
    let departing;
    if (changed && !reduceMotion.matches) {
        device.querySelectorAll('.departing').forEach(n => n.remove());
        departing = document.createElement('div');
        departing.className = 'departing';
        departing.inert = true;
        departing.setAttribute('aria-hidden', 'true');
        while (surface.firstChild) departing.appendChild(surface.firstChild);
        departing.querySelectorAll('video').forEach(v => v.pause());
        departing.querySelectorAll('[id],[data-a],[data-r]').forEach(el => {
            for (const attr of ['id','data-a','data-r']) el.removeAttribute(attr);
        });
        device.insertBefore(departing, overlay);
    }
    const returning=['keys','mask'].includes(oldView) && screen==='layers';
    const railScroll=changed&&!returning ? 0 : lastLayerScroll;
    const fxScroll = !changed && lastTray === fxGroup ? ($('.fxlist',surface)?.scrollLeft || 0) : 0;
    const views = {home,scene:sceneView,layers,keys,mask:maskEditorView,maskDetail:maskEditorView,reEffect:reEffectView};
    surface.innerHTML = (views[screen] || sceneToolView)();
    if(screen==='record')attachCameraPreview();
    if(screen==='mask'||screen==='maskDetail')refreshMaskEditor();
    measureArt();
    if (screen === 'home') {
        positionCovers(pi);
        surface.querySelectorAll('.deck-item').forEach(el=>{
            const s=projects[Number(el.dataset.project)]?.scenes[0];if(s){updateVolumes(s,0,el);updateMaskedLayers(el,s);}
        });
    }
    if ($('.rail',surface)) $('.rail',surface).scrollTop = railScroll;
    if ($('.fxlist',surface)) $('.fxlist',surface).scrollLeft = fxScroll;
    syncFrame(false);
    if(screen==='scene'&&mode==='split')drawWaveform(scene(),surface.querySelector('.audio-peaks'));
    if (screen === 'keys') setDial();
    if (screen === 'home') surface.querySelectorAll('.deck-item').forEach(el=>{
        const s=projects[Number(el.dataset.project)]?.scenes[0];if(s)applySourceStyle(el.querySelector('.coverbox > .cover'),s,0);
    });
    if (departing) {
        const ranks = {home:0,scene:1,reEffect:2,layers:2,keys:3,mask:3,maskDetail:4};
        const forward = (ranks[screen] ?? 2) > (ranks[oldView] ?? 2);
        const horizontal = ['keys','mask','maskDetail'].some(view=>screen===view||oldView===view);
        const offscreen = horizontal ? 'translateX(100%)' : 'translateY(100%)';
        const moving = forward ? surface : departing;
        moving.style.zIndex = forward ? '2' : '3';
        const animation = animateElement(moving,forward ?
            [{transform:offscreen},{transform:'none'}] : [{transform:'none'},{transform:offscreen}],horizontal?270:310);
        const cleanup = () => {departing.remove();surface.style.zIndex='';};
        if(animation) animation.finished.then(cleanup,cleanup); else cleanup();
    } else if (lastTray !== fxGroup && screen === 'layers') {
        animateElement($('.fxbar,.layer-tools',surface),[{transform:'translateY(46px)'},{transform:'translateY(0)'}],210);
    }
    currentView = screen;
    lastTray = fxGroup;
}

function projectDeck() {
    return '<div class="cover-deck">'+projects.map((p,index)=>{
        const selected=index===pi;
        const badges=selected?'<div class="cover-badges">'+icon('coverInfo','Project information','info')+icon('duplicateProject','Duplicate project','copy')+'</div>':'';
        const action=selected?'open':'selectCover:'+index;
        return '<article class="deck-item" data-project="'+index+'">'+
            btn(action,selected?'Open '+p.title:'Select '+p.title,composition(p.scenes[0],0,true)+(selected?'<span class="play-disc">'+ic('play')+'</span>':''),'card '+(selected?'current':''))+badges+'</article>';
    }).join('')+'</div>';
}

function positionCovers(position) {
    surface.querySelectorAll('.deck-item').forEach(el=>{
        const offset=Number(el.dataset.project)-position, distance=Math.abs(offset);
        const scale=1-Math.min(1,distance)*.39;
        el.style.transform='translate(-50%,-50%) translateX('+(offset*116)+'px) scale('+scale+')';
        el.style.zIndex=String(100-Math.round(distance*10));
        el.style.opacity=String(clamp(2.65-distance,0,1));
        el.style.pointerEvents=distance>2?'none':'';
        el.style.setProperty('--selected',String(1-Math.min(1,distance)));
    });
}
function selectCover(index) {
    const before=[...surface.querySelectorAll('.deck-item')].map(el=>el.style.transform);
    pi=clamp(index,0,projects.length-1);si=0;clearPanel();render();
    surface.querySelectorAll('.deck-item').forEach((el,i)=>{
        if(before[i])animateElement(el,[{transform:before[i]},{transform:el.style.transform}],330);
    });
    animateElement($('.project-title'),[{opacity:.3},{opacity:1}],180);
}
function cardDown(e) {
    const deck=e.target.closest('.cover-deck');
    if(deck&&!e.target.closest('.cover-badges'))coverGesture={deck,id:e.pointerId,start:e.clientX,position:pi,moved:false};
}
function cardMove(e) {
    const g=coverGesture;if(!g||e.pointerId!==g.id)return;
    const dx=(e.clientX-g.start)/viewScale;
    if(!g.moved&&Math.abs(dx)<5)return;
    if(!g.moved)g.deck.setPointerCapture(e.pointerId);
    g.moved=true;g.position=clamp(pi-dx/135,-.22,projects.length-.78);positionCovers(g.position);
}
function cardUp(e) {
    const g=coverGesture;if(!g||e.pointerId!==g.id)return;
    coverGesture=null;
    if(g.moved){blockCardClick=performance.now()+320;selectCover(e.type==='pointercancel'?pi:Math.round(g.position));}
}
function dismissOverlay(){
    const old=$('.panel',overlay);
    if(old&&!reduceMotion.matches){
        const box=old.getBoundingClientRect(),base=device.getBoundingClientRect();
        const ghost=document.createElement('div');ghost.className='closing-popover';
        Object.assign(ghost.style,{left:(box.left-base.left)/viewScale+'px',top:(box.top-base.top)/viewScale+'px',width:box.width/viewScale+'px',height:box.height/viewScale+'px'});
        ghost.inert=true;ghost.setAttribute('aria-hidden','true');
        old.querySelectorAll('[id],[data-a],[data-r]').forEach(e=>{e.removeAttribute('id');e.removeAttribute('data-a');e.removeAttribute('data-r');});
        ghost.append(old);device.insertBefore(ghost,overlay);
        const animation=animateElement(ghost,[{opacity:1,scale:'1'},{opacity:0,scale:'.94'}],105);
        animation?.finished.then(()=>ghost.remove(),()=>ghost.remove());
    }
    panel='';overlay.replaceChildren();
}
function positionPopover(cls) {
    const el=$('.panel',overlay);if(!el)return;
    let origin='50% 50%';
    if(cls==='menu'&&lastControl?.isConnected&&surface.contains(lastControl)){
        const base=device.getBoundingClientRect(),anchor=lastControl.getBoundingClientRect();
        const cx=(anchor.left+anchor.width/2-base.left)/viewScale, cy=(anchor.top+anchor.height/2-base.top)/viewScale;
        const side=!!lastControl.closest('.rail'),w=el.offsetWidth,h=el.offsetHeight;
        let x,y,edge;
        const topSafe=parseFloat(getComputedStyle(device).getPropertyValue('--top'))||44;
        const botSafe=parseFloat(getComputedStyle(device).getPropertyValue('--bottom'))||24;
        if(side){x=(anchor.right-base.left)/viewScale+12;y=clamp(cy-122,topSafe,device.clientHeight-h-botSafe);edge='left';}
        else{
            x=clamp(cx-w/2,8,device.clientWidth-w-8);
            const above=cy>device.clientHeight*.45;
            y=above?(anchor.top-base.top)/viewScale-h-(el.querySelector('.original-new,[data-a="shareDelete"],[data-a="black"]')?10:7):(anchor.bottom-base.top)/viewScale+7;
            y=clamp(y,topSafe,device.clientHeight-h-botSafe);edge=above?'bottom':'top';
        }
        Object.assign(el.style,{inset:'auto',left:x+'px',top:y+'px',transform:'none'});
        const tip=document.createElement('i');tip.className='popover-pointer '+edge;
        const tipX=side?x:clamp(cx,x+12,x+w-12),tipY=side?clamp(cy,y+13,y+h-13):edge==='bottom'?y+h:y;
        tip.style.left=tipX+'px';tip.style.top=tipY+'px';overlay.append(tip);
        origin=(tipX-x)+'px '+(tipY-y)+'px';
    }else if(cls==='mirror')origin='88% 100%';
    else if(cls==='light')origin='94% 22%';
    else if(cls==='picker-panel')origin='6% 18%';
    el.style.transformOrigin=origin;
    animateElement(el,[{opacity:.15,scale:'.78'},{opacity:1,scale:'1'}],185);
    animateElement($('.scrim',overlay),[{opacity:0},{opacity:1}],150);
}
function showTimeBubble(){
    if(screen!=='keys'&&screen!=='layers')return;
    const rail=$('.layer-scrub',surface);if(!rail)return;
    let label=$('.scrub-bubble',rail);
    if(!label){label=document.createElement('output');label.className='scrub-bubble';rail.append(label);}
    label.style.left=(14+(rail.clientWidth-28)*frame/Math.max(1,total()))+'px';
    label.textContent=frameTime(frame);
    clearTimeout(bubbleTimer);bubbleTimer=setTimeout(()=>label.remove(),850);
}
function curvePanel(){
    const paths={linear:'M3 26 47 3',smooth:'M3 26C32 26 18 3 47 3',in:'M3 26Q34 26 47 3',out:'M3 26Q12 3 47 3',hold:'M3 26H46V3'};
    const labels={linear:'Linear',smooth:'Smooth',in:'Ease In',out:'Ease Out',hold:'Hold'};
    modal('<div class="curve-grid">'+Object.entries(paths).map(([id,path])=>btn('curveSet:'+id,labels[id],'<svg viewBox="0 0 50 30"><path d="'+path+'" fill="none" stroke="currentColor" stroke-width="2"/></svg>'+labels[id])).join('')+'</div>','menu');
}
function setCurve(curve){
    const l=layer();let key=[...l.keys].reverse().find(k=>k.frame<=frame);
    if(!key){key={frame:0,pose:{...poseAt(l,0)}};l.keys.unshift(key);}
    key.curve=curve;clearPanel();render();
}
const quickNames=['Original','Glow','RGB Split','VHS Tape','CRT','Glitch','Noir B&W','Violet','Negative','Contrast','Fade','Teal & Orange','Cyberpunk','Golden Hour','Duotone','Thermal'];
const quickSlugs=['original','glow','rgb_split','vhs','crt','glitch','noir','violet','invert','contrast','fade','teal_orange','cyberpunk','golden_hour','duotone','thermal'];
const quickFilters=['none','brightness(1.16) contrast(1.08) saturate(1.25)','contrast(1.18) saturate(1.35)','contrast(1.12) saturate(.88) sepia(.16)','contrast(1.2) saturate(1.15)','contrast(1.3) hue-rotate(25deg)','grayscale(1) contrast(1.45)','sepia(.8) hue-rotate(235deg) saturate(2.8)','invert(1)','contrast(1.55) saturate(1.15)','saturate(.65) contrast(.84) brightness(1.12)','contrast(1.14) saturate(1.25) sepia(.18) hue-rotate(-10deg)','contrast(1.22) saturate(1.55) hue-rotate(280deg)','sepia(.32) saturate(1.35) brightness(1.06)','grayscale(1) sepia(1) hue-rotate(155deg) saturate(2.8)','invert(1) hue-rotate(180deg) saturate(2.4)'];
function quickFilter(i,mix=1){const f=quickFilters[i]||'none';return mix<=0?'none':f;}
function openReEffect(){if(!scene())return;pause();draft=copy(scene());screen='reEffect';previewRate=1;frame=0;clearPanel();render();}
function quickFxPanel(){menu(quickNames.map((name,i)=>['selectQuick:'+i,name]),'right:7px;bottom:calc(var(--bottom) + 102px)','Quick FX');}
function reEffectView(){
    const qMix=draft.quickMix??100;
    const chips=quickNames.map((n,i)=>btn('selectQuick:'+i,n,'<img src="'+asset('fx-girl-'+quickSlugs[i]+'.jpg')+'" alt="">','quick-chip '+((draft.quickEffect||0)===i?'selected':''))).join('');
    return '<div class="re-head">'+icon('quickFx','Choose effect','grid')+btn('speedQuick','Playback speed',previewRate+'x','quick-speed')+'<i class="spacer"></i>'+icon('cancelLayers','Close Re-Effect','x')+'</div>'+
        '<div class="scene-stage re-stage"><div class="media">'+composition(draft,frame)+'</div>'+btn('play',playing?'Pause preview':'Play preview',playing?'':ic('play'),'quick-play')+'</div>'+
        '<footer class="re-foot"><div class="re-scrub">'+range('time','Effect playhead',frame,0,draft.frames)+'</div>'+
        ((draft.quickEffect||0)>0?'<div class="fx-intensity-row"><span>'+esc(quickNames[draft.quickEffect]||'Effect')+'</span>'+range('quickMix','Quick FX intensity',qMix,0,100)+'<output id="val-quickMix">'+Math.round(qMix)+'%</output></div>':'')+
        '<div class="re-options">'+btn('applyQuick','Apply Re-Effect','Re-Effect','red-action')+icon('quickFx','Effect information','info','slim')+'<i class="spacer"></i>'+btn('quickFx','Quick FX','Quick FX','red-action')+icon('quickFx','Effect menu','grid')+'</div>'+
        '<div class="quick-strip">'+btn('selectQuick:0','Clear effect','⊘','clear-quick')+'<div class="quick-scroller">'+chips+'</div>'+icon('quickFx','More effects','plus')+'</div></footer>';
}
function seekComposition(box,s,t){
    if(!box)return;
    applySourceStyle(box.querySelector(':scope > .cover'),s,t);
    box.querySelectorAll('video').forEach(v=>{
        const material=v.closest('[data-material]');
        const sourceFrame=material?t+(s.layers[+material.dataset.material]?.offset||0):sourceAt(s,t);
        const seek=()=>{if(Number.isFinite(v.duration))v.currentTime=clamp(sourceFrame/projectFPS(),0,v.duration);};
        if(v.readyState)seek();else v.onloadedmetadata=seek;
    });
    box.querySelectorAll('[data-material]').forEach(el=>{const l=s.layers[+el.dataset.material];if(l&&!isVolume(l))el.style.cssText=layerStyle(l,effectivePoseAt(s,l,t),s);});
    updateVolumes(s,t,box); updateMaskedLayers(box,s,t);
}
function initializeInterface(){
    for (let i=0;i<5;i++) device.style.setProperty('--layer-tool-'+i,'url("'+asset('layer-tool-'+i+'.png')+'")');
    for (const name of ['apply','info','quick','menu','clear']) device.style.setProperty('--re-'+name,'url("'+asset('reeffect-'+name+'.png')+'")');
    device.style.setProperty('--controls','url("'+asset('controls.png')+'")');
    device.style.setProperty('--menu-lettering','url("'+asset('menu-lettering.png')+'")');
    device.style.setProperty('--triangle-field','url("'+asset('triangles.png')+'")');
    document.addEventListener('pointerdown',cardDown);
    document.addEventListener('pointermove',cardMove);
    document.addEventListener('pointerup',cardUp);
    document.addEventListener('pointercancel',cardUp);
    document.addEventListener('click',e=>{
        if(performance.now()<blockCardClick&&e.target.closest('.cover-deck')){e.preventDefault();e.stopImmediatePropagation();}
    },true);
    document.addEventListener('pointerdown',e=>{
        if(e.target.closest('.review-hold')){e.target.setPointerCapture(e.pointerId);overlay.classList.add('reviewing');}
    });
    const end=()=>overlay.classList.remove('reviewing');
    document.addEventListener('pointerup',end);
    document.addEventListener('pointercancel',end);
}

function layerContent(l) {
    if (l.kind === 'null') return '';
    if (l.osRenderedDataURL) return '<img class="cover" src="'+l.osRenderedDataURL+'" alt="" draggable="false" style="object-fit:contain">';
    const fontCss = l.fontFamily ? 'font-family:'+esc(l.fontFamily)+';' : '';
    const content = l.kind === 'text' ? '<span style="font-size:32px;font-weight:700;'+fontCss+'color:'+l.color+'">'+esc(l.text)+'</span>' : mediaHTML(l);
    if (!l.tilePattern || l.kind === 'color') return content;
    const cells = Array.from({length:9}, (_,i) => {
        const x = (l.tilePattern === 2 || l.tilePattern === 4) && i % 3 === 1 ? -1 : 1;
        const y = (l.tilePattern === 3 || l.tilePattern === 4) && Math.floor(i/3) === 1 ? -1 : 1;
        return '<div style="transform:scale('+x+','+y+')">'+content+'</div>';
    });
    return '<div class="tiled-layer">'+cells.join('')+'</div>';
}
function refreshMarkers(l) {
    const markers = $('.markers',surface);
    if(markers)markers.innerHTML=l.keys.map(k=>'<i style="left:'+100*k.frame/draft.frames+'%"></i>').join('');
}
const waveformCache = new Map();
async function drawWaveform(s,path) {
    const url=mediaURLs.get(s.audio || (s.type==='video' ? s.media : ''));
    if(!path || !url)return;
    if(!waveformCache.has(url)){
        const read=async()=>{
            const context=new OfflineAudioContext(1,1,12000);
            const buffer=await context.decodeAudioData(await (await fetch(url)).arrayBuffer());
            const track=buffer.getChannelData(0);
            const count=Math.min(8192,track.length),peaks=new Float32Array(count);
            for(let n=0;n<track.length;n++) {
                const bin=Math.floor(n*count/track.length);
                peaks[bin]=Math.max(peaks[bin],Math.abs(track[n]));
            }
            return {peaks,duration:buffer.duration};
        };
        waveformCache.set(url,read().catch(()=>null));
    }
    const signal=await waveformCache.get(url);
    if(!signal || !path.isConnected)return;
    const {peaks,duration}=signal;
    const timeAt=i=>s.audio?(s.offset||0)+i*s.frames/180:sourceAt(s,i*s.frames/180);
    const indexAt=i=>clamp(Math.floor(timeAt(i)*peaks.length/(duration*projectFPS())),0,peaks.length-1);
    const shape=[];
    for(let i=0;i<180;i++){
        const a=indexAt(i),b=indexAt(i+1);
        let peak=0;
        for(let j=Math.min(a,b);j<=Math.max(a,b);j++)peak=Math.max(peak,peaks[j]);
        const h=Math.round(peak*18);
        shape.push('M'+i+' '+(20-h)+'v'+(h*2));
    }
    path.setAttribute('d',shape.join(' '));
}
