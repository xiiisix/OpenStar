'use strict';
const isVolume = layer => layer.fx === '3D Cube' || layer.fx === 'Bloated Cube';
function volumeMarkup(index,layer){
    return '<div class="material volume-layer" data-material="'+index+'"><canvas aria-label="3D layer preview"></canvas><div class="volume-texture">'+mediaHTML(layer)+'</div></div>';
}
function drawVolume(ctx,l,p,scene,width,height,texture,viewAngle=0){
    const rad=Math.PI/180;
    const yaw=p.turn*rad, tilt=(12+(p.pitch||0)+viewAngle)*rad, roll=(p.roll||0)*rad;
    const size=width*.37*p.size/100;
    function rotate(x,y,z){
        const a=x*Math.cos(yaw)+z*Math.sin(yaw),b=-x*Math.sin(yaw)+z*Math.cos(yaw);
        const c=y*Math.cos(tilt)-b*Math.sin(tilt);
        return [a*Math.cos(roll)-c*Math.sin(roll),a*Math.sin(roll)+c*Math.cos(roll),y*Math.sin(tilt)+b*Math.cos(tilt)];
    }
    const zOffset=width*p.depth/180;
    function project(point){
        const [x,y,z]=point,scale=width*3/Math.max(width*.5,width*3-z*size-zOffset);
        return [(0.5+p.x/100)*width+x*size*scale,(0.5+p.y/100)*height+y*size*scale];
    }
    const vertices=[[-1,-1,1],[1,-1,1],[1,1,1],[-1,1,1],[-1,-1,-1],[1,-1,-1],[1,1,-1],[-1,1,-1]].map(v=>rotate(...v));
    const faces=[
        [[0,1,2,3],[0,0,1]], [[5,4,7,6],[0,0,-1]], [[4,0,3,7],[-1,0,0]],
        [[1,5,6,2],[1,0,0]], [[4,5,1,0],[0,-1,0]], [[3,2,6,7],[0,1,0]]
    ].map(([ids,n])=>({pts:ids.map(i=>project(vertices[i])),normal:rotate(...n),z:ids.reduce((sum,i)=>sum+vertices[i][2],0)/4})).sort((a,b)=>a.z-b.z);
    const light=scene.light, tint=(light.on&&light.tint||'#ffffff').match(/[0-9a-f]{2}/ig).map(v=>parseInt(v,16)/255);
    const rgb=(l.color||'#ffffff').match(/[0-9a-f]{2}/ig).map(v=>parseInt(v,16));
    const lx=light.on?(light.x-50)/40:-.25,ly=light.on?(light.y-50)/40:-.7,lz=.86,norm=Math.hypot(lx,ly,lz);
    ctx.save();ctx.globalAlpha=p.opacity/100;
    for(const f of faces){
        const [a,b,c,d]=f.pts;
        const cross=(b[0]-a[0])*(d[1]-a[1])-(b[1]-a[1])*(d[0]-a[0]);
        if(cross<=.01)continue;
        const incidence=Math.max(0,(f.normal[0]*lx+f.normal[1]*ly+f.normal[2]*lz)/norm);
        const shade=Math.min(1.3,(light.on? .08+light.ambient*.006:.57)+(light.on?light.power*.011:.62)*incidence);
        ctx.save();
        ctx.beginPath();ctx.moveTo(...a);ctx.lineTo(...b);ctx.lineTo(...c);ctx.lineTo(...d);ctx.closePath();
        ctx.fillStyle='rgb('+rgb.map((v,i)=>Math.round(clamp(v*shade*tint[i],0,255))).join(',')+')';ctx.fill();ctx.clip();
        if(texture&&(texture.naturalWidth||texture.videoWidth)){
            const tw=texture.naturalWidth||texture.videoWidth,th=texture.naturalHeight||texture.videoHeight;
            ctx.save();
            ctx.transform((b[0]-a[0])/tw,(b[1]-a[1])/tw,(d[0]-a[0])/th,(d[1]-a[1])/th,a[0],a[1]);
            if(l.mirror%2){ctx.translate(tw,0);ctx.scale(-1,1);}
            if(l.mirror>=2){ctx.translate(0,th);ctx.scale(1,-1);}
            ctx.drawImage(texture,0,0,tw,th);ctx.restore();
            ctx.fillStyle='rgba(0,0,0,'+clamp(1-shade,0,.9)+')';ctx.fill();
        }else if(l.kind==='text'){
            ctx.fillStyle=l.color;ctx.textAlign='center';ctx.font='600 '+Math.round(size*.2)+'px -apple-system,Arial';
            ctx.fillText(l.text,(a[0]+c[0])/2,(a[1]+c[1])/2);
        }
        if(l.fx==='Bloated Cube'){
            const midX=(a[0]+c[0])/2,midY=(a[1]+c[1])/2;
            const sheen=ctx.createRadialGradient(midX,midY,0,midX,midY,Math.max(1,size*1.3));
            sheen.addColorStop(0,'rgba(255,255,255,.25)');sheen.addColorStop(.7,'transparent');sheen.addColorStop(1,'rgba(0,0,0,.27)');
            ctx.fillStyle=sheen;ctx.fill();
        }
        ctx.restore();
    }
    ctx.restore();
}
function updateVolumes(s,time,root=surface){
    root.querySelectorAll('.volume-layer').forEach(el=>{
        const l=s.layers[Number(el.dataset.material)];if(!l)return;
        const canvas=el.querySelector('canvas'), width=Math.max(2,Math.round(el.clientWidth*Math.min(2,devicePixelRatio)));
        const height=Math.max(2,Math.round(el.clientHeight*Math.min(2,devicePixelRatio)));
        if(canvas.width!==width||canvas.height!==height){canvas.width=width;canvas.height=height;}
        const ctx=canvas.getContext('2d');ctx.clearRect(0,0,width,height);
        drawVolume(ctx,l,poseAt(l,time),s,width,height,el.querySelector('img,video'),screen==='keys'||screen==='layers'?(s.viewAngle||0):0);
        if(l.mask)applyLayerMask(canvas,l.mask,time);
    });
}

const exportTextures = new Map();
async function volumeTexture(layer, src, frame) {
    let entry = exportTextures.get(src);
    if (!entry) {
        const element = layer.kind === 'video' || layer.type === 'video' ? document.createElement('video') : new Image();
        if (element.tagName === 'VIDEO') {
            element.muted = true;
            element.playsInline = true;
            element.preload = 'auto';
        }
        const ready = new Promise((resolve, reject) => {
            element.addEventListener(element.tagName === 'VIDEO' ? 'loadeddata' : 'load', resolve, {once:true});
            element.addEventListener('error', reject, {once:true});
        });
        element.src = src;
        entry = {element, ready};
        exportTextures.set(src, entry);
    }
    await entry.ready;
    const element = entry.element;
    if (element.tagName === 'VIDEO' && Number.isFinite(element.duration)) {
        const time = Math.min((frame + (layer.offset || 0)) / projectFPS(), Math.max(0, element.duration - 1/120));
        if (Math.abs(element.currentTime-time) > .002) {
            await new Promise(resolve => {
                element.addEventListener('seeked', resolve, {once:true});
                element.currentTime = time;
            });
        }
    }
    return element;
}
