'use strict';

const projectChoices = {
    fps: [24, 25, 30, 48, 50, 60],
    format: ['16:9', '4:3', '1:1', '4:5', '9:16'],
    resolution: [720, 1080, 2160]
};
let setup = null;

function projectSetting(key, fallback) {
    const value = (sessionTool?.newProject || project())?.[key];
    return projectChoices[key].includes(value) ? value : fallback;
}
function projectFPS() { return projectSetting('fps', 30); }
function aspect(format) {
    const [width, height] = format.split(':').map(Number);
    return width / height;
}
function projectRatio() { return aspect(projectSetting('format', '4:5')); }
function outputCanvas() {
    const ratio = projectRatio(), side = projectSetting('resolution', 720);
    const canvas = document.createElement('canvas');
    canvas.width = ratio > 1 ? Math.round(side * ratio / 2) * 2 : side;
    canvas.height = ratio < 1 ? Math.round(side / ratio / 2) * 2 : side;
    return canvas;
}

function projectSetup() {
    setup = {fps:30, format:'1:1', resolution:1080};
    function row(key, label) {
        const buttons = projectChoices[key].map(value => {
            const text = key === 'resolution' ? (value === 2160 ? '4K' : value + 'p') : String(value);
            const ratio = key === 'format' ? aspect(value) : 1;
            const content = key === 'format'
                ? '<i class="format-outline" style="width:'+Math.min(25,22*ratio)+'px;height:'+Math.min(22,25/ratio)+'px"></i>'
                : esc(text);
            return btn('setupOption:'+key+'|'+value, text, content, 'setup-option', 'aria-pressed="'+(setup[key]===value)+'"');
        }).join('');
        return '<fieldset><legend>'+label+'</legend><div class="setup-segments">'+buttons+'</div></fieldset>';
    }
    modal('<h2>New Project</h2>'+row('fps','Frame Rate')+row('format','Video Format')+row('resolution','Resolution')+
        '<div class="setup-actions">'+btn('setupSong','Select Song')+btn('setupVideo','Edit Video')+'</div>', 'project-setup');
}
function changeSetupOption(arg) {
    const [key, raw] = arg.split('|');
    const value = key === 'format' ? raw : Number(raw);
    if (!setup || !projectChoices[key]?.includes(value)) return;
    setup[key] = value;
    for (const button of overlay.querySelectorAll('[data-a^="setupOption:'+key+'|"]')) {
        button.setAttribute('aria-pressed', String(button.dataset.a===('setupOption:'+arg)));
    }
}
function finishProject(settings, firstScene) {
    projects.push({...makeProject('New Project', firstScene), ...settings});
    pi = projects.length - 1;
    undoState = null;
    setup = null;
    persist();
    openScene(0);
}
async function createSongProject(file, settings) {
    const audio = document.createElement('audio');
    const url = URL.createObjectURL(file);
    let frames;
    try {
        audio.preload = 'metadata';
        await new Promise((resolve,reject) => {
            audio.onloadedmetadata = resolve;
            audio.onerror = () => reject(Error('Choose an audio file this device can play.'));
            audio.src = url;
        });
        if (!Number.isFinite(audio.duration) || audio.duration<=0) throw Error('This file has no readable duration.');
        frames = Math.max(1, Math.round(audio.duration * settings.fps));
    } finally {
        audio.removeAttribute('src');
        audio.load();
        URL.revokeObjectURL(url);
    }
    if (setup !== settings || screen !== 'home') return;
    const id = uid();
    await storeMedia(id, file);
    if (setup === settings && screen === 'home') finishProject(settings, freshScene('black',{audio:id,frames}));
}
