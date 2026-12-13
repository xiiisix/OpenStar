'use strict';

const toolTitles = {
    record:'Record Video', importVideo:'Import Video', importPhoto:'Import Photo',
    transform:'Clip Transformer', mix:'Clip Mixer', motion:'Motion', velocity:'Velocity Mapper', timing:'Time Mapper'
};
let sessionTool;
function isSourceTool(name){return ['record','importVideo','importPhoto'].includes(name);}
function sourceAt(s,t){
    const m=s.timeMap;
    if(!m)return (s.offset||0)+t;
    const x=clamp((t+(m.shift||0))/m.span,0,1);
    if(m.points?.length>1){
        const points=m.points;
        let i=1;
        while(i<points.length-1 && points[i].x<x)i++;
        const a=points[i-1], b=points[i], h=b.x-a.x, u=clamp((x-a.x)/h,0,1);
        if(m.kind==='timing')return a.y+(b.y-a.y)*u;
        const integral=a.area+h*u*(a.y+(b.y-a.y)*u/2);
        return m.from+(m.to-m.from)*integral/points[points.length-1].area;
    }
    let fraction=(2*m.start*x+(m.end-m.start)*x*x)/(m.start+m.end);
    if(m.speed)fraction=clamp(fraction*m.speed,0,1);
    if(m.cycles>1)fraction=x>=1?1:(fraction*m.cycles)%1;
    return m.from+(m.to-m.from)*fraction;
}
function sourceStyle(s,t){
    const tr=s.adjust||{}, m=s.motion||{}, progress=clamp((t+(m.shift||0))/(m.span||s.frames||1),0,1);
    const amount=(m.amount||0)/100;
    let pan=0, zoom=1, angle=Number(tr.angle)||0;
    if(m.type==='Zoom In')zoom+=progress*amount;
    if(m.type==='Zoom Out')zoom+=(1-progress)*amount;
    if(m.type==='Pan'){zoom+=amount*.3;pan=(2*progress-1)*amount*12;}
    if(m.type==='Spin')angle+=progress*amount*360;
    return {pan:pan+(tr.x||0),vertical:tr.y||0,zoom:zoom*(tr.scale||100)/100,angle,flip:tr.flip?-1:1,saturation:tr.saturation??100,hue:tr.hue||0,contrast:tr.contrast??100,fit:s.fit==='contain'?'contain':'cover'};
}
function applySourceStyle(el,s,t){
    if(!el)return;
    const v=sourceStyle(s,t);
    el.style.objectFit=v.fit;
    el.style.transform='translate('+v.pan+'%,'+v.vertical+'%) rotate('+v.angle+'deg) scale('+v.zoom*v.flip+','+v.zoom+')';
    el.style.filter=baseFilter(v);
}
function baseFilter(v){
    return 'saturate('+v.saturation+'%) hue-rotate('+v.hue+'deg) contrast('+v.contrast+'%)';
}
function openSceneTool(name,newProject=null){
    pause();clearPanel();screen=name;frame=0;
    draft=copy(scene()||freshScene('black'));
    const from=sourceAt(draft,0),to=sourceAt(draft,draft.frames);
    sessionTool={name,newProject,loaded:!isSourceTool(name),sourceFrames:draft.assetFrames||Math.max(1,from,to),
        from,to,start:draft.timeMap?.kind==='timing'?1:draft.timeMap?.start||1,end:draft.timeMap?.kind==='timing'?1:draft.timeMap?.end||1,
        tab:'Geometry',editing:name==='transform',durationMode:'Fixed',baseFrames:draft.frames,speed:1,
        playOrder:draft.timeMap?.cycles>1?'Repeat':to<from?'Reverse':'Forward',mixMode:'Dissolve',amount:100,slot:draft.layers.length,selection:null};
    if(name==='velocity'||name==='timing'){
        const m=draft.timeMap;
        const reuse=m?.kind===name && !m.shift && m.span===draft.frames;
        sessionTool.points=reuse?copy(m.points):[{x:0,y:name==='velocity'?sessionTool.start:from},{x:1,y:name==='velocity'?sessionTool.end:to}];
        sessionTool.selected=0;
    }
    if(isSourceTool(name))draft=freshScene('black');
    if(name==='motion'&&draft.timeMap?.kind==='motion'&&!draft.timeMap.shift&&draft.timeMap.span===draft.frames){
        const m=draft.timeMap;
        Object.assign(sessionTool,{baseFrames:m.baseFrames,durationMode:m.durationMode,playOrder:m.order,speed:m.chosenSpeed,from:m.originalFrom,to:m.originalTo});
    }
    if(name==='transform')draft.adjust={x:0,y:0,angle:0,scale:100,saturation:100,contrast:100,hue:0,flip:false,...draft.adjust};
    render();
    if(name==='importPhoto'||name==='importVideo')toolAction('toolPick');
    if(name==='record')startCameraPreview(sessionTool);
}
function toolRange(key,label,value,min,max,unit='',step=1){
    return '<label class="tool-slider"><span>'+esc(label)+'</span><input type="range" data-tool-range="'+key+'" min="'+min+'" max="'+max+'" step="'+step+'" value="'+value+'"><output>'+esc(toolValue(key,value,unit))+'</output></label>';
}
function toolValue(key,v,unit){
    if(key==='length'||(key==='pointValue'&&screen==='timing'))return frameTime(Number(v));
    return Number(v).toFixed(unit==='×'?2:0)+unit;
}
function toolChoices(kind,values,current){
    return '<div class="tool-choices">'+values.map(v=>btn('toolOption:'+kind+'|'+v,v,esc(v),'btn '+(v===current?'chosen':''),kind==='duration'&&v==='Flexible'&&si!==project().scenes.length-1?'disabled':'aria-pressed="'+(v===current)+'"')).join('')+'</div>';
}
function toolTransport(){
    return '<div class="tool-transport">'+icon('play',playing?'Pause preview':'Play preview',playing?'pause':'play')+
        range('time','Preview playhead',frame,0,draft.frames)+'<output data-clock>'+frameTime(frame)+'</output>'+icon('mute',muted?'Unmute preview':'Mute preview',muted?'mute':'sound')+'</div>';
}
function mapperValue(y){
    return (2-Math.log2(y))/4;
}
function velocityGraph(){
    const points=sessionTool.points;
    const path=points.map(p=>p.x*100+','+mapperValue(p.y)*100).join(' ');
    const nodes=points.map((p,i)=>'<button class="graph-node '+(i===sessionTool.selected?'selected':'')+'" data-node="'+i+'" aria-label="Speed point '+(i+1)+', '+p.y.toFixed(2)+' times" style="left:'+p.x*100+'%;top:'+mapperValue(p.y)*100+'%"></button>').join('');
    return '<div class="speed-grid"><div class="speed-plot"><i class="map-playhead" style="left:'+frame/draft.frames*100+'%"></i><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true"><polyline points="'+path+'" vector-effect="non-scaling-stroke"/></svg>'+nodes+'</div></div>';
}
function mapperButtons(){
    const t=sessionTool, point=t.points[t.selected], interior=t.selected>0 && t.selected<t.points.length-1;
    return '<div class="map-buttons">'+icon('frameBack','Previous frame','left')+
        btn('tool:addPoint','Add point',ic('plus'),'icon')+
        btn('tool:removePoint','Remove selected point','−','icon',interior?'':'disabled')+
        btn('tool:values',screen==='velocity'?'Edit selected speed':'Edit selected source frame',screen==='velocity'?point.y.toFixed(2)+'×':frameTime(point.y),'map-value')+
        icon('frameAhead','Next frame','right')+'</div>';
}
function mapValues(){
    if(!sessionTool.editing)return '';
    const p=sessionTool.points[sessionTool.selected];
    return screen==='velocity'?toolRange('pointValue','Speed',p.y,.25,4,'×',.05):toolRange('pointValue','Source frame',p.y,0,sessionTool.sourceFrames);
}
function timingBoard(){
    const {points,sourceFrames,selected}=sessionTool;
    function markers(source){
        return points.map((p,i)=>'<button class="timing-pin '+(i===selected?'selected':'')+'" data-pin="'+i+'" data-lane="'+(source?'source':'output')+'" style="left:'+100*(source?p.y/sourceFrames:p.x)+'%" aria-label="'+(source?'Source':'Output')+' point '+(i+1)+'">↦</button>').join('');
    }
    const lines=points.map((p,i)=>'<line x1="'+100*p.y/sourceFrames+'" x2="'+100*p.x+'" y1="0" y2="100" vector-effect="non-scaling-stroke" class="'+(i===selected?'selected':'')+'"/>').join('');
    const a=points[Math.min(selected,points.length-2)],b=points[Math.min(selected+1,points.length-1)];
    const band='<polygon fill="#71717121" points="'+[a.y/sourceFrames*100+',0',b.y/sourceFrames*100+',0',b.x*100+',100',a.x*100+',100'].join(' ')+'"/>';
    return '<div class="timing-board"><div class="time-lane">'+markers(true)+'</div><svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">'+band+lines+'</svg><div class="time-lane output-lane">'+range('time','Output playhead',frame,0,draft.frames)+markers(false)+'</div></div>';
}
function mediaControls(){
    const t=sessionTool,photo=screen==='importPhoto',record=screen==='record';
    if(!t.loaded){
        if(record){
            const effects=quickNames.map((name,i)=>btn('selectQuick:'+i,name,'<img src="'+asset('fx-girl-'+quickSlugs[i]+'.jpg')+'" alt="">','quick-chip '+((draft.quickEffect||0)===i?'selected':''))).join('');
            return '<div class="record-row">'+btn('toolPick','Record video','Rec New','record-new')+icon('quickFx','Effect menu','grid')+'</div><div class="quick-strip">'+btn('selectQuick:0','Clear effect','⊘','clear-quick')+'<div class="quick-scroller">'+effects+'</div>'+icon('quickFx','More effects','plus')+'</div>';
        }
        return '<div class="source-prompt">'+btn('toolPick',photo?'Choose Photo':'Choose Video',ic('folder')+(photo?'Choose Photo':'Choose Video'),'source-pick')+'</div>';
    }
    const options=toolChoices('fit',['Fit','Fill'],draft.fit==='contain'?'Fit':'Fill');
    const selection=photo?toolRange('length','Duration',draft.frames,1,900):
        '<div class="trim-strip"><span class="trim-selection" style="left:'+100*draft.offset/t.sourceFrames+'%;width:'+100*draft.frames/t.sourceFrames+'%"></span>'+range('sourcePosition','Source position',draft.offset+frame,0,t.sourceFrames)+'</div>'+
        '<div class="section-ends">'+btn('tool:setStart','Set Start')+'<output data-source-clock>'+frameTime(draft.offset+frame)+'</output>'+btn('tool:setEnd','Set End')+'</div>';
    return photo?'<div class="source-fit">'+options+btn('toolPick','Choose Again')+'</div>'+selection:selection;
}
function transformPanel(){
    const t=sessionTool;
    const controls=t.tab==='Custom Coloring'?toolRange('hue','Hue',draft.adjust.hue||0,-180,180,'°')+toolRange('saturation','Saturation',draft.adjust.saturation,0,200,'%')+toolRange('contrast','Contrast',draft.adjust.contrast??100,0,200,'%'):
        toolRange('x','Position X',draft.adjust.x||0,-100,100,'%')+toolRange('y','Position Y',draft.adjust.y||0,-100,100,'%')+toolRange('scale','Zoom / Scale',draft.adjust.scale,25,200,'%')+toolRange('angle','Rotate',draft.adjust.angle,-180,180,'°')+toolChoices('flip',['Original','Mirror'],draft.adjust.flip?'Mirror':'Original');
    return toolTransport()+'<div class="effect-heading">'+btn('tool:effects',t.tab,esc(t.tab)+' '+ic('down'))+btn('tool:values',t.editing?'Hide Sliders':'Edit Sliders')+'</div>'+(t.editing?'<div class="adjustments">'+controls+'</div>':'');
}
function toolControls(){
    const t=sessionTool;
    switch(screen){
        case 'transform':return transformPanel();
        case 'motion':return toolTransport()+toolChoices('duration',['Fixed','Flexible'],t.durationMode)+toolChoices('playOrder',['Forward','Reverse','Repeat','Change Speed'],t.playOrder)+(t.playOrder==='Change Speed'?toolRange('speed','Speed',t.speed,.25,4,'×',.05):'');
        case 'mix':return toolTransport()+'<div class="mixer-row">'+icon('tool:effects','Choose transition','up')+btn('tool:effects',t.mixMode)+btn('mixPick',t.selection?'Change Clip 2':'Choose Clip 2',ic('plus'),'icon')+'</div>'+toolRange('blend','Amount',t.amount,0,100,'%');
        case 'velocity':return mapperButtons()+mapValues()+toolTransport();
        case 'timing':return timingBoard()+mapValues()+mapperButtons();
        default:return mediaControls();
    }
}
function sceneToolView(){
    const t=sessionTool,source=isSourceTool(screen),section=(screen==='importVideo'||screen==='record')&&t.loaded;
    const title=section?'Select Section':toolTitles[screen];
    const done=screen==='mix'?'Mix Clips':source?'Import':'Create';
    const ready=t.loaded&&(screen!=='mix'||t.selection);
    const camera=screen==='record'&&!t.loaded;
    const header=camera?'<header class="capture-head">'+icon('tool:cameraSettings','Camera settings','gear')+icon('cancelTool','Close recorder','x')+'</header>':'<header class="screen-head bar">'+btn('cancelTool',section?'Back':'Cancel',section?'‹ Back':'Cancel')+
        (screen==='transform'?'':('<strong>'+esc(title)+'</strong>'))+
        icon('tool:info','Editor information','info')+(screen==='mix'||screen==='transform'?icon('snapshot','Save current frame','camera'):'')+
        btn('applyTool',done,esc(done),'btn',ready?'':'disabled')+'</header>';
    const preview=t.loaded?composition(draft,frame):screen==='record'?'<video class="camera-preview" playsinline autoplay muted style="filter:'+quickFilter(draft.quickEffect)+'"></video>':'';
    const play=t.loaded&&!section&&(screen==='timing'||source)?icon('play',playing?'Pause preview':'Play preview',playing?'pause':'play','canvas-play'):'';
    const rail=section?'<div class="import-rail">'+icon('tool:rotate','Rotate clip','rotate')+
        btn('toolOption:fit|'+(draft.fit==='contain'?'Fill':'Fit'),draft.fit==='contain'?'Fill':'Fit','<i class="fit-icon"></i>','icon')+
        btn('background','Canvas color','<i class="swatch"></i>','icon')+'<i class="spacer"></i>'+
        icon('toolPick','Choose another clip','folder')+icon('play',playing?'Pause preview':'Play preview',playing?'pause':'play')+'</div>':'';
    return '<section class="scene-tool'+(camera?' capturing':'')+(section?' select-section':'')+'" data-screen="'+screen+'">'+header+'<div class="tool-work">'+rail+'<div class="tool-canvas">'+preview+play+(screen==='velocity'?velocityGraph():'')+'</div></div><footer class="tool-foot">'+toolControls()+'</footer></section>';
}
function mapToolTime(){
    const t=sessionTool,points=t.points;
    let area=0;
    points[0].area=0;
    for(let i=1;i<points.length;i++){
        const a=points[i-1],b=points[i];
        area+=(b.x-a.x)*(b.y+a.y)/2;b.area=area;
    }
    const span=screen==='velocity'?Math.max(1,Math.round(Math.abs(t.to-t.from)/area)):t.baseFrames;
    draft.timeMap={kind:screen,from:screen==='velocity'?t.from:points[0].y,to:screen==='velocity'?t.to:points[points.length-1].y,start:points[0].y,end:points[points.length-1].y,shift:0,span,points:copy(points)};
    draft.frames=span;frame=clamp(frame,0,span);
}
function applyMotionOrder(){
    const t=sessionTool,lo=Math.min(t.from,t.to),hi=Math.max(t.from,t.to);
    const reverse=t.playOrder==='Reverse',repeat=t.playOrder==='Repeat',speed=t.playOrder==='Change Speed'?t.speed:1;
    const flexible=t.durationMode==='Flexible';
    const span=flexible?Math.max(1,Math.round(t.baseFrames*(repeat?2:1)/speed)):t.baseFrames;
    draft.frames=span;frame=clamp(frame,0,span);
    draft.timeMap={kind:'motion',from:reverse?hi:lo,to:reverse?lo:hi,span,start:1,end:1,shift:0,cycles:repeat?2:1,speed:flexible?1:speed,order:t.playOrder,durationMode:t.durationMode,baseFrames:t.baseFrames,originalFrom:t.from,originalTo:t.to,chosenSpeed:t.speed};
}
function updateMix(){
    const t=sessionTool;if(!t.selection)return;
    const src=t.selection;
    const l=makeLayer(src.type==='black'?'color':src.type,{color:src.color||'#000000',media:src.media,offset:src.offset||0});
    const last={...defaults(),opacity:t.amount};
    l.pose={...last};
    if(t.mixMode!=='Blend'){
        const first={...last};
        if(t.mixMode==='Dissolve')first.opacity=0;else first.x=100;
        l.keys=[{frame:0,pose:first},{frame:draft.frames,pose:last}];
    }
    draft.layers[t.slot]=l;
}
function chooseMixSource(src){
    if(sessionTool.slot>=12){message('Mix','All twelve layers are occupied. Clear a layer before adding a clip.');return;}
    sessionTool.selection=src;updateMix();frame=Math.round(draft.frames/2);clearPanel();render();
}
function releaseStagedMedia(t){
    if(!t?.staged)return;
    URL.revokeObjectURL(mediaURLs.get(t.staged.id));
    mediaURLs.delete(t.staged.id);
    t.staged=null;
}
function stopCameraPreview(t){
    t?.stream?.getTracks().forEach(track=>track.stop());
    if(t)t.stream=null;
}
async function startCameraPreview(t){
    if(!navigator.mediaDevices?.getUserMedia)return;
    try{
        const facing=t.facing||'environment';
        const stream=await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:facing}},audio:false});
        if(sessionTool!==t||screen!=='record'||t.loaded||t.picking||facing!==(t.facing||'environment')){stream.getTracks().forEach(track=>track.stop());return;}
        stopCameraPreview(t);
        t.stream=stream;attachCameraPreview();
    }catch{/* Rec New can still use the system capture sheet. */}
}
function attachCameraPreview(){
    const el=$('.camera-preview',surface);
    if(el && sessionTool?.stream)el.srcObject=sessionTool.stream;
}
async function toolAction(cmd,arg){
    if(cmd==='tool'){
        const t=sessionTool;
        if(arg==='rotate'){draft.adjust={...draft.adjust,angle:((draft.adjust?.angle||0)+90)%360};render();return;}
        if(arg==='cameraSettings'){menu([['tool:switchCamera','Switch Camera']],'left:8px;top:calc(var(--top) + 44px)');return;}
        if(arg==='switchCamera'){clearPanel();stopCameraPreview(t);t.facing=t.facing==='user'?'environment':'user';startCameraPreview(t);return;}
        if(arg==='effects'){
            const mix=screen==='mix',items=mix?['Amazing Multi-Panel Mixer','Totally Terrific Transitions','Trippy Transitions','Shape Shifting Transitions','Color Morph Transitions','Wild Warp Transitions','Motion Blur Transitions','Fabulous 3D Transitions','Boogie Boxes','Boogie Box Transitions','More Boogie Boxes','Blends and Light Leaks','Light Leak Transitions']:['Custom Coloring','Geometry'];
            menu(items.map(v=>['toolOption:'+(mix?'mix':'tab')+'|'+v,v]),'left:8px;bottom:calc(var(--bottom) + 86px)',mix?'':toolTitles[screen]);return;
        }
        if(arg==='info'){
            const help={velocity:'Drag a point up or down to change playback speed. Scrub to another frame and tap + to add a point.',timing:'Drag the upper markers to choose source frames. Drag a lower marker to move its position in the edited clip.',mix:'Tap + to choose the second clip. Use the lower-left arrow to select a transition.',transform:'Choose an effect and tap Edit to adjust it.',motion:'Choose Fixed to keep the scene length, or Flexible on the final scene to change its length.',importPhoto:'Choose a photo, then set its framing and duration.',importVideo:'Scrub the video and tap Set Start or Set End to select the section to import.',record:'Tap Rec New to open the camera. After recording, select the section to import.'};
            message(toolTitles[screen],help[screen]);return;
        }
        if(arg==='values')t.editing=!t.editing;
        if(arg==='addPoint'){
            const x=frame/draft.frames,existing=t.points.findIndex(p=>Math.abs(p.x-x)<.5/draft.frames);
            if(existing>=0){t.selected=existing;t.editing=true;}
            else{
                const next=t.points.findIndex(p=>p.x>x),a=t.points[next-1],b=t.points[next];
                const y=a.y+(b.y-a.y)*(x-a.x)/(b.x-a.x);
                t.points.splice(next,0,{x,y});t.selected=next;mapToolTime();
            }
        }
        if(arg==='removePoint'&&t.selected>0&&t.selected<t.points.length-1){t.points.splice(t.selected,1);t.selected--;mapToolTime();}
        if(arg==='setStart'||arg==='setEnd'){
            const pos=Number($('[data-r="sourcePosition"]',surface).value);
            const end=draft.offset+draft.frames;
            if(arg==='setStart'){draft.offset=Math.min(pos,end-1);draft.frames=end-draft.offset;frame=0;}
            else{draft.frames=Math.max(1,pos-draft.offset);frame=draft.frames;}
        }
        render();return;
    }
    if(cmd==='cancelTool'){
        if(sessionTool?.newProject){
            pause();releaseStagedMedia(sessionTool);sessionTool=null;draft=null;screen='home';clearPanel();render();projectSetup();
        }else openScene(si);
        return;
    }
    if(cmd==='applyTool'){
        const t=sessionTool;
        if(!t?.loaded||t.saving||(screen==='mix'&&!t.selection))return;
        if(t.staged){
            const {id,file}=t.staged,oldUrl=mediaURLs.get(id);
            t.saving=true;
            try{await storeMedia(id,file);}finally{t.saving=false;}
            URL.revokeObjectURL(oldUrl);
            if(sessionTool!==t)return;
            t.staged=null;
        }
        if(t.newProject){finishProject(t.newProject,draft);return;}
        undoState={id:project().id,scenes:copy(project().scenes)};
        draft.id=scene()?.id||draft.id;
        project().scenes[si]=draft;persist();openScene(si);return;
    }
    if(cmd==='toolPick'||cmd==='mixFile'){
        const kind=cmd==='mixFile'?arg:screen==='importPhoto'?'photo':'video';
        if(screen==='record'){sessionTool.picking=true;stopCameraPreview(sessionTool);}
        pickFile(kind,'tool');pendingFile.owner=sessionTool;
        return;
    }
    if(cmd==='mixPick'){
        const sources=project().scenes.map((s,i)=>['mixScene:'+i,'Scene '+(i+1)+' source']);
        menu([...sources,['mixFile:video','Choose Video'],['mixFile:photo','Choose Photo']],'right:8px;bottom:calc(var(--bottom) + 110px)','Clip 2');return;
    }
    if(cmd==='mixScene'){releaseStagedMedia(sessionTool);chooseMixSource(project().scenes[Number(arg)]);return;}
    if(cmd==='toolOption'){
        const [key,value]=arg.split('|');
        clearPanel();
        if(key==='tab'){sessionTool.tab=value;sessionTool.editing=true;}
        if(key==='playOrder'){
            sessionTool.playOrder=value;
            applyMotionOrder();
        }
        if(key==='duration'){sessionTool.durationMode=value;applyMotionOrder();}
        if(key==='flip')draft.adjust.flip=value==='Mirror';
        if(key==='fit')draft.fit=value==='Fit'?'contain':'cover';
        if(key==='mix'){sessionTool.mixMode=value;updateMix();}
        render();
    }
}
async function receiveToolFile(job,file){
    const owner=job.owner;
    if(sessionTool!==owner||screen!==owner?.name)return;
    const url=URL.createObjectURL(file);
    let frames=scene()?.frames||89;
    try{
        if(job.kind==='video'){
            const v=document.createElement('video');v.preload='metadata';
            await new Promise((ok,no)=>{v.onloadedmetadata=ok;v.onerror=()=>no(Error('Choose a video this device can play.'));v.src=url;});
            if(!Number.isFinite(v.duration)||v.duration<=0)throw Error('This video has no readable duration.');
            frames=Math.max(1,Math.round(v.duration*projectFPS()));v.removeAttribute('src');v.load();
        }else{const img=new Image();img.src=url;await img.decode();}
    }finally{URL.revokeObjectURL(url);}
    if(sessionTool!==owner||screen!==owner.name)return;
    releaseStagedMedia(owner);
    const id=uid();mediaURLs.set(id,URL.createObjectURL(file));
    owner.staged={id,file};
    const source=freshScene(job.kind,{media:id,frames,assetFrames:frames});
    if(screen==='record')source.quickEffect=draft.quickEffect;
    if(screen==='mix'){chooseMixSource(source);return;}
    draft=source;owner.sourceFrames=frames;owner.loaded=true;frame=0;render();
}
document.addEventListener('input',event=>{
    const input=event.target,key=input.dataset.toolRange;
    if(!key||!sessionTool)return;
    if(playing){pause();const b=$('[data-a="play"]',surface);if(b){b.innerHTML=ic('play');b.setAttribute('aria-label','Play preview');}}
    let v=Number(input.value),unit='';
    const t=sessionTool;
    switch(key){
        case 'scale':case 'saturation':case 'contrast':case 'hue':case 'angle':draft.adjust[key]=v;unit=['angle','hue'].includes(key)?'°':'%';break;
        case 'speed':t.speed=v;unit='×';applyMotionOrder();break;
        case 'blend':t.amount=v;unit='%';updateMix();break;
        case 'pointValue':t.points[t.selected].y=v;unit=screen==='velocity'?'×':'';mapToolTime();refreshMapper();break;
        case 'length':draft.frames=v;break;
        default:return;
    }
    input.value=v;input.nextElementSibling.textContent=toolValue(key,v,unit);
    frame=clamp(frame,0,draft.frames);
    const scrub=$('[data-r="time"]',surface);if(scrub)scrub.max=draft.frames;
    syncFrame();
});


function refreshMapper(){
    const slot=$(screen==='velocity'?'.speed-grid':'.timing-board',surface);
    if(slot)slot.outerHTML=screen==='velocity'?velocityGraph():timingBoard();
    const t=sessionTool,selected=t.points[t.selected],value=$('.map-value',surface);
    if(value)value.textContent=screen==='velocity'?selected.y.toFixed(2)+'×':frameTime(selected.y);
}
let mapperDrag=null;
document.addEventListener('pointerdown',e=>{
    const handle=e.target.closest('[data-node],[data-pin]');
    if(!handle||!surface.contains(handle))return;
    pause();const t=sessionTool;
    t.selected=Number(handle.dataset.node??handle.dataset.pin);
    const track=handle.closest('.speed-plot,.time-lane');
    mapperDrag={owner:t,rect:track.getBoundingClientRect(),lane:handle.dataset.lane,id:e.pointerId};
    surface.setPointerCapture(e.pointerId);frame=Math.round(t.points[t.selected].x*draft.frames);
    refreshMapper();syncFrame();
});
document.addEventListener('pointermove',e=>{
    if(!mapperDrag||mapperDrag.id!==e.pointerId||mapperDrag.owner!==sessionTool)return;
    const t=sessionTool,i=t.selected,p=t.points[i],r=mapperDrag.rect;
    const x=clamp((e.clientX-r.left)/r.width,0,1);
    if(mapperDrag.lane==='source')p.y=Math.round(x*t.sourceFrames);
    else{
        if(i>0&&i<t.points.length-1){
            const gap=Math.min(1/Math.max(1,draft.frames),(t.points[i+1].x-t.points[i-1].x)/3);
            p.x=clamp(x,t.points[i-1].x+gap,t.points[i+1].x-gap);
        }
        if(screen==='velocity')p.y=Math.round(100*2**(2-4*clamp((e.clientY-r.top)/r.height,0,1)))/100;
    }
    mapToolTime();frame=Math.round(draft.frames*p.x);refreshMapper();syncFrame();
});
function finishMapperDrag(e){
    if(!mapperDrag||mapperDrag.id!==e.pointerId)return;
    const owner=mapperDrag.owner;mapperDrag=null;
    if(owner===sessionTool)render();
}
document.addEventListener('pointerup',finishMapperDrag);
document.addEventListener('pointercancel',finishMapperDrag);
document.addEventListener('click',e=>{
    const button=e.target.closest('[data-node],[data-pin]');
    if(!button||!surface.contains(button)||e.detail!==0)return;
    sessionTool.selected=Number(button.dataset.node??button.dataset.pin);
    sessionTool.editing=true;frame=Math.round(sessionTool.points[sessionTool.selected].x*draft.frames);render();
});


document.addEventListener('cancel',event=>{
    if(event.target.id==='file'&&screen==='record'&&sessionTool?.picking&&!sessionTool.loaded){
        sessionTool.picking=false;startCameraPreview(sessionTool);
    }
},true);
window.addEventListener('pagehide',()=>stopCameraPreview(sessionTool));


const cropPointers=new Map();
let cropStart;
function cropPose(){
    const [a,b]=cropPointers.values();
    if(!a)return null;
    return b?{x:(a.x+b.x)/2,y:(a.y+b.y)/2,distance:Math.hypot(b.x-a.x,b.y-a.y),angle:Math.atan2(b.y-a.y,b.x-a.x)}:{...a,distance:0,angle:0};
}
function beginCrop(){
    const pose=cropPose();
    cropStart=pose?{...pose,adjust:{...draft.adjust}}:null;
}
document.addEventListener('pointerdown',e=>{
    const canvas=e.target.closest('.tool-canvas');
    if(!canvas||!isSourceTool(screen)||!sessionTool?.loaded||e.target.closest('button'))return;
    pause();canvas.setPointerCapture(e.pointerId);
    cropPointers.set(e.pointerId,{x:e.clientX,y:e.clientY});beginCrop();
});
document.addEventListener('pointermove',e=>{
    if(!cropStart||!cropPointers.has(e.pointerId)||!sessionTool?.loaded)return;
    const canvas=$('.tool-canvas',surface),r=canvas.getBoundingClientRect();
    cropPointers.set(e.pointerId,{x:e.clientX,y:e.clientY});
    const pose=cropPose(),a=cropStart.adjust;
    draft.adjust={...a,x:(a.x||0)+(pose.x-cropStart.x)*100/r.width,y:(a.y||0)+(pose.y-cropStart.y)*100/r.height};
    if(cropStart.distance>0){
        draft.adjust.scale=clamp((a.scale||100)*pose.distance/cropStart.distance,20,500);
        draft.adjust.angle=(a.angle||0)+(pose.angle-cropStart.angle)*180/Math.PI;
    }
    applySourceStyle(canvas.querySelector('.cover'),draft,frame);
});
function finishCrop(e){
    if(cropPointers.delete(e.pointerId))beginCrop();
}
document.addEventListener('pointerup',finishCrop);
document.addEventListener('pointercancel',finishCrop);

