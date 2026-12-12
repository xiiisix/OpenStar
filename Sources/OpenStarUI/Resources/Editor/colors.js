'use strict';
let picker, palette=[];
try{palette=JSON.parse(localStorage.getItem('videostar.ui.swatches')||'[]');}catch{}
function fromHex(hex){
    const [r,g,b]=hex.match(/[0-9a-f]{2}/gi).map(x=>Number.parseInt(x,16)/255);
    const v=Math.max(r,g,b),delta=v-Math.min(r,g,b);
    const h=delta===0?0:v===r?(g-b)/delta:v===g?2+(b-r)/delta:4+(r-g)/delta;
    return {h:(h*60+360)%360,s:v?delta/v:0,v};
}
function toHex({h,s,v}){
    function channel(n){const k=(n+h/60)%6;return Math.round(255*v*(1-s*Math.max(0,Math.min(k,4-k,1)))).toString(16).padStart(2,'0');}
    return '#'+channel(5)+channel(3)+channel(1);
}
function showColorWheel(title,value,kind){
    picker={title,kind,...fromHex(value)};
    modal('<div class="wheel-toolbar">'+btn('colorSettings','Enter hex color','<span class="picked-sample"></span>')+btn('colorSettings','Color values','☷')+icon('saveSwatch','Save color','heart')+icon('colorHistory','Saved colors','rotate')+'</div>'+
        '<div class="wheel" role="slider" aria-label="Color hue and saturation" tabindex="0"><i class="crosshair"></i></div>'+
        '<div class="wheel-level">'+range('value','Brightness',Math.round(picker.v*100),0,100,1,'class="value-range"')+'</div>'+
        '<div class="wheel-corner">'+btn('colorSettings','Color value','<span class="wheel-circle"></span>')+'</div>'+
        '<div class="wheel-bottom">'+btn('colorSettings','Edit color value','♢')+btn('colorDone','Done',ic('check'))+'</div>','picker-panel',false);
    updateWheel(false);
}
function updateWheel(commit=true){
    const wheel=$('.wheel',overlay);if(!wheel||!picker)return;
    const rgb=toHex(picker),rad=picker.h*Math.PI/180;
    const cross=$('.crosshair',wheel);
    cross.style.left=(50+50*picker.s*Math.cos(rad))+'%';
    cross.style.top=(50-50*picker.s*Math.sin(rad))+'%';
    wheel.style.setProperty('--dark',1-picker.v);
    wheel.setAttribute('aria-valuetext',rgb);
    $('.picker-panel',overlay).style.setProperty('--picked',rgb);
    $('.value-range',overlay).value=picker.v*100;
    if(commit)saveColor({dataset:{color:picker.kind},value:rgb});
}
function pointColor(e){
    const wheel=e.target.closest('.wheel');if(!wheel)return;
    const r=wheel.getBoundingClientRect(),x=(e.clientX-r.left)/r.width*2-1,y=1-(e.clientY-r.top)/r.height*2;
    picker.h=(Math.atan2(y,x)*180/Math.PI+360)%360;picker.s=Math.min(1,Math.hypot(x,y));
    // Give a fully black starting color a visible hue when the wheel is first touched.
    if(picker.v===0&&picker.s>.01)picker.v=1;
    updateWheel();
}
function rememberColor(){
    const color=toHex(picker);palette=[color,...palette.filter(x=>x!==color)].slice(0,24);
    try{localStorage.setItem('videostar.ui.swatches',JSON.stringify(palette));}catch{}
    notice('Color saved');
}
function showSwatches(){
    const colors=[...new Set([...palette,'#ffffff','#000000','#b81776','#ff1e44','#ffce00','#24bb76','#0085d1','#734dea'])];
    modal('<h2>Colors</h2><div class="swatch-grid">'+colors.map(c=>btn('chooseSwatch:'+c,c,'<span style="background:'+c+'"></span>')).join('')+'</div>','menu');
}
function applySwatch(hex){showColorWheel(picker.title,hex,picker.kind);updateWheel();}
function showHexEntry(){
    const initial=toHex(picker);modal('<h2>'+esc(picker.title)+'</h2><input class="inputbox" id="hex-color" aria-label="Hex color" value="'+initial+'" maxlength="7"><div class="choices">'+btn('chooseSwatch:'+initial,'Back')+'<button id="use-hex">Done</button></div>');
    const submit=()=>{const hex=$('#hex-color').value.trim();if(/^#?[a-f0-9]{6}$/i.test(hex))applySwatch('#'+hex.replace('#',''));else notice('Enter six hexadecimal digits.');};
    $('#use-hex').onclick=submit;$('#hex-color').onkeydown=e=>{if(e.key==='Enter')submit();};
}
document.addEventListener('pointerdown',e=>{if(e.target.closest('.wheel')){e.target.setPointerCapture(e.pointerId);pointColor(e);}});
document.addEventListener('pointermove',e=>{if(e.buttons&&e.target.closest('.wheel'))pointColor(e);});
document.addEventListener('input',e=>{if(e.target.dataset.r==='value'){picker.v=Number(e.target.value)/100;updateWheel();e.stopImmediatePropagation();}},true);
document.addEventListener('keydown',e=>{
    if(!e.target.closest('.wheel')||!e.key.startsWith('Arrow'))return;
    e.preventDefault();if(e.key==='ArrowLeft'||e.key==='ArrowRight')picker.h=(picker.h+(e.key==='ArrowLeft'?-5:5)+360)%360;
    else picker.s=clamp(picker.s+(e.key==='ArrowUp'?.05:-.05),0,1);updateWheel();
});

