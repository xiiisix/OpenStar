'use strict';
// OpenStar Native Metal GPU, 2,738-Effect Library, OSQR1 QR & FFmpeg 9.0.3 Bridge
// Enhances the authentic Video Star UI menus without altering its layout or visuals.
(function initOpenStarBridge() {
    const nativeHandler = () => window.webkit?.messageHandlers?.openstarNative;
    const metalPreviewCache = new Map();

    async function callOpenStar(actionName, payload = {}) {
        const handler = nativeHandler();
        if (!handler) throw new Error('Native OpenStar engine requires the iOS app.');
        return await handler.postMessage({ action: actionName, payload });
    }

    function base64ToBlob(b64, mimeType) {
        const raw = atob(b64);
        const bytes = new Uint8Array(raw.length);
        for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
        return new Blob([bytes], { type: mimeType });
    }

    async function captureLayerImageBase64(targetLayer) {
        const c = document.createElement('canvas');
        c.width = 512;
        c.height = 512;
        const ctx = c.getContext('2d');
        if (targetLayer.kind === 'color') {
            ctx.fillStyle = targetLayer.color || '#ffffff';
            ctx.fillRect(0, 0, c.width, c.height);
        } else if (targetLayer.kind === 'text') {
            ctx.fillStyle = '#000000';
            ctx.fillRect(0, 0, c.width, c.height);
            ctx.fillStyle = targetLayer.color || '#ffffff';
            ctx.font = '700 68px -apple-system, Arial';
            ctx.textAlign = 'center';
            ctx.textBaseline = 'middle';
            ctx.fillText(targetLayer.text || 'OPENSTAR', c.width / 2, c.height / 2, c.width - 32);
        } else {
            const src = mediaURLs.get(targetLayer.media);
            if (src) {
                const el = await volumeTexture(targetLayer, src, frame);
                const w = el.videoWidth || el.naturalWidth || 512;
                const h = el.videoHeight || el.naturalHeight || 512;
                const scale = Math.max(c.width / w, c.height / h);
                ctx.drawImage(el, (w - c.width / scale) / 2, (h - c.height / scale) / 2, c.width / scale, c.height / scale, 0, 0, c.width, c.height);
            } else {
                const grad = ctx.createLinearGradient(0, 0, c.width, c.height);
                grad.addColorStop(0, '#8f40ff');
                grad.addColorStop(1, '#00f0ff');
                ctx.fillStyle = grad;
                ctx.fillRect(0, 0, c.width, c.height);
            }
        }
        return c.toDataURL('image/jpeg', 0.9).split(',')[1];
    }

    async function applyOpenStarMetalEffect(effectID, displayName) {
        ensureLayer();
        const l = layer();
        l.openstarFxId = effectID;
        l.openstarFxName = displayName || effectID;
        clearPanel();
        notice('Rendering Metal FX: ' + l.openstarFxName + '…');
        try {
            const imgB64 = await captureLayerImageBase64(l);
            const res = await callOpenStar('renderMetalEffect', {
                imageBase64: imgB64,
                effectID: effectID,
                timeSeconds: frame / Math.max(1, projectFPS())
            });
            if (res?.dataURL) {
                const blob = await (await fetch(res.dataURL)).blob();
                const mediaId = 'osfx_' + uid();
                await storeMedia(mediaId, blob);
                metalPreviewCache.set(l, res.dataURL);
                if (l.kind === 'color' || l.kind === 'text') {
                    l.kind = 'photo';
                }
                l.media = mediaId;
                l.fx = '';
                render();
                notice('Applied Metal FX (' + res.stageCount + ' pass' + (res.stageCount === 1 ? '' : 'es') + ')');
            }
        } catch (err) {
            notice(err.message || 'Metal FX failed');
        }
    }

    function openMegaEffectBrowser(title = 'OpenStar Metal FX (2,738)') {
        const field = '<input class="inputbox" id="osFxQuery" type="search" placeholder="Search 2,738 Metal effects (glow, shake, vhs, glitch…)">';
        modal('<h2>' + esc(title) + '</h2><label class="fx-query">' + vectorIcon('search') + field + '</label><div class="search-results" id="osFxResults"></div>', 'search-panel fx-search');
        const input = $('#osFxQuery', overlay);
        const results = $('#osFxResults', overlay);

        async function runQuery() {
            const q = input.value.trim();
            try {
                const data = await callOpenStar('searchEffects', { query: q, limit: 80 });
                const list = data?.results || [];
                if (!list.length) {
                    results.innerHTML = '<div class="body">No matching Metal effects.</div>';
                    return;
                }
                results.innerHTML = list.map(item =>
                    btn('osApplyFx:' + item.id + '|' + item.name, item.name, ic('bolt') + esc(item.name) + ' <small style="opacity:.55;margin-left:auto">' + esc(item.category) + '</small>', '')
                ).join('');
            } catch (err) {
                results.innerHTML = '<div class="body">' + esc(err.message || 'Search unavailable') + '</div>';
            }
        }
        input.oninput = () => { runQuery(); };
        runQuery();
    }

    function openTemplatesBrowser() {
        const field = '<input class="inputbox" id="osTplQuery" type="search" placeholder="Search 60+ Multi-Layer QR templates">';
        modal('<h2>OpenStar Templates (60)</h2><label class="fx-query">' + vectorIcon('search') + field + '</label><div class="search-results" id="osTplResults"></div>', 'search-panel fx-search');
        const input = $('#osTplQuery', overlay);
        const results = $('#osTplResults', overlay);

        async function runQuery() {
            try {
                const data = await callOpenStar('listTemplates', { query: input.value.trim() });
                const list = data?.templates || [];
                results.innerHTML = list.map(t =>
                    btn('osExportTplQR:' + t.id, t.name, ic('qr') + esc(t.name) + ' <small style="opacity:.55;margin-left:auto">' + esc(t.category) + '</small>', '')
                ).join('');
            } catch (err) {
                results.innerHTML = '<div class="body">' + esc(err.message || 'Templates unavailable') + '</div>';
            }
        }
        input.oninput = () => { runQuery(); };
        runQuery();
    }

    async function showEngineStatus() {
        try {
            const info = await callOpenStar('engineInfo');
            const summary =
                'GPU: ' + info.deviceName + '\n' +
                'Shaders: ' + info.atomicShaderCount + ' Metal · ' + info.megaEffectCount + ' Effects\n' +
                'Templates: ' + info.templateCount + ' · Blend Modes: ' + info.blendModeCount + '\n' +
                'FFmpeg: ' + (info.ffmpegLinked ? info.ffmpegVersion + ' (LGPL-3.0)' : 'Not linked') + '\n' +
                'Schema: OpenStar v' + info.schemaVersion;
            message('OpenStar Native Engine', summary);
        } catch (err) {
            message('OpenStar Engine', err.message || 'Running in web preview mode.');
        }
    }

    async function shareCurrentLayerQR() {
        try {
            const l = layer();
            const effectIDs = l?.openstarFxId ? [l.openstarFxId] : [];
            const name = l?.openstarFxName || l?.title || project()?.title || 'OpenStar Preset';
            const card = await callOpenStar('exportQRCard', { name, effectIDs });
            const blob = base64ToBlob(card.pngBase64, 'image/png');
            await deliver(blob, name.replace(/[^a-z0-9_-]/gi, '_') + '_OSQR1.png');
            notice('Generated OSQR1 QR Card (' + card.framedBytes + ' B)');
        } catch (err) {
            message('QR Export', err.message || 'Could not generate QR card.');
        }
    }

    async function importQRCodeString() {
        const raw = $('#entry')?.value?.trim();
        if (!raw) return;
        clearPanel();
        try {
            const decoded = await callOpenStar('decodeQR', { qrString: raw });
            const firstId = decoded.effectIDs?.[0];
            if (firstId && screen === 'layers') {
                await applyOpenStarMetalEffect(firstId, decoded.name);
            } else {
                message('Imported QR: ' + decoded.name, decoded.badge + ' · ' + decoded.effectCount + ' effect(s) by ' + decoded.author);
            }
        } catch (err) {
            message('QR Import', err.message || 'Invalid OSQR1 code.');
        }
    }

    async function open3DStudioModal() {
        try {
            const catalog = await callOpenStar('list3DShapes');
            const shapes = catalog.shapes || [];
            const objs = catalog.objModels || [];
            const modes = catalog.renderModes || [];
            const box = document.createElement('div');
            box.className = 'vs-sheet';
            box.innerHTML =
                '<div class="vs-sheet-head">' +
                '  <strong>3D Studio (Metal GPU)</strong>' +
                '  <button type="button" data-close>Done</button>' +
                '</div>' +
                '<div style="display:flex;justify-content:center;align-items:center;padding:10px;background:#ececf0;border-bottom:1px solid #d9d9de;min-height:186px">' +
                '  <img data-preview style="width:180px;height:180px;object-fit:contain" alt="3D Preview">' +
                '</div>' +
                '<div style="padding:8px 12px;display:grid;grid-template-columns:1fr 1fr;gap:8px;font-size:12px;font-weight:600;background:#fff;border-bottom:1px solid #d9d9de">' +
                '  <label>Yaw <input data-yaw type="range" min="-3.14" max="3.14" step="0.08" value="0.58" style="width:100%"></label>' +
                '  <label>Pitch <input data-pitch type="range" min="-1.5" max="1.5" step="0.08" value="0.32" style="width:100%"></label>' +
                '  <label>Zoom <input data-zoom type="range" min="0.55" max="1.65" step="0.05" value="1.0" style="width:100%"></label>' +
                '  <label>Shader <select data-mode style="width:100%;background:#f4f4f6;color:#1d1d1f;border:1px solid #d4d4d8;border-radius:7px;padding:4px">' +
                modes.map(m => '<option value="' + m.id + '">' + m.name + '</option>').join('') +
                '  </select></label>' +
                '</div>' +
                '<div data-grid class="vs-grid"></div>';

            let activeShape = 'cube';
            let activeOBJ = '';
            let last3DDataURL = '';
            const preview = box.querySelector('[data-preview]');
            const yawEl = box.querySelector('[data-yaw]');
            const pitchEl = box.querySelector('[data-pitch]');
            const zoomEl = box.querySelector('[data-zoom]');
            const modeEl = box.querySelector('[data-mode]');
            const grid = box.querySelector('[data-grid]');

            const applyBtn = document.createElement('button');
            applyBtn.type = 'button';
            applyBtn.textContent = 'Apply to Layer';
            applyBtn.style.cssText = 'margin:8px 12px 0;padding:10px;border:0;border-radius:10px;background:#ff3b7f;color:#fff;font-weight:700;font-size:13px';
            box.insertBefore(applyBtn, grid);

            async function refresh3D() {
                const payload = {
                    shape: activeShape,
                    objModelID: activeOBJ,
                    rotX: parseFloat(pitchEl.value),
                    rotY: parseFloat(yawEl.value),
                    zoom: parseFloat(zoomEl.value),
                    renderMode: parseInt(modeEl.value, 10) || 0,
                    width: 320,
                    height: 320
                };
                try {
                    const srcB64 = await captureLayerBase64();
                    if (srcB64) payload.imageBase64 = srcB64;
                } catch (_) {}
                const res = await callOpenStar('render3DObject', payload);
                if (res && res.dataURL) {
                    last3DDataURL = res.dataURL;
                    preview.src = res.dataURL;
                }
            }

            applyBtn.addEventListener('click', () => {
                if (!last3DDataURL) return;
                if (typeof draft !== 'undefined' && draft) {
                    colorLayer('photo', { title: '3D ' + (activeShape || activeOBJ), osRenderedDataURL: last3DDataURL, fx: '3D ' + (activeShape || 'Object') });
                    draft.threeD = true;
                    render();
                    notice('Applied 3D Object to Layer ' + (li + 1));
                }
                box.remove();
            });

            const allEntries = shapes.map(s => ({ id: s.id, name: s.name, cat: s.category, isOBJ: false }))
                .concat(objs.map(o => ({ id: o.id, name: o.name, cat: o.category, isOBJ: true })));
            grid.innerHTML = allEntries.map(item =>
                '<button type="button" class="vs-card" data-id="' + item.id + '" data-obj="' + (item.isOBJ ? '1' : '0') + '">' +
                '<div style="font-size:12px;font-weight:650">' + item.name + '</div>' +
                '<div style="font-size:10px;color:#666">' + item.cat + '</div></button>'
            ).join('');

            grid.addEventListener('click', ev => {
                const btn = ev.target.closest('button[data-id]');
                if (!btn) return;
                if (btn.dataset.obj === '1') { activeOBJ = btn.dataset.id; activeShape = ''; }
                else { activeShape = btn.dataset.id; activeOBJ = ''; }
                refresh3D().catch(() => {});
            });
            [yawEl, pitchEl, zoomEl, modeEl].forEach(el => el.addEventListener('input', () => refresh3D().catch(() => {})));
            box.querySelector('[data-close]').addEventListener('click', () => box.remove());
            document.body.appendChild(box);
            await refresh3D();
        } catch (err) {
            message('OpenStar 3D Studio', err.message || 'Unable to launch 3D Studio.');
        }
    }

    async function captureLayerBase64() {
        try {
            const l = (typeof layer === 'function') ? layer() : null;
            const mediaId = l?.media || (typeof scene === 'function' ? scene()?.media : null);
            const url = mediaId && typeof mediaURLs !== 'undefined' ? mediaURLs.get(mediaId) : null;
            if (url) {
                const img = await new Promise((ok, no) => {
                    const el = new Image();
                    el.crossOrigin = 'anonymous';
                    el.onload = () => ok(el);
                    el.onerror = no;
                    el.src = url;
                }).catch(() => null);
                if (img && img.naturalWidth > 0) {
                    const c = document.createElement('canvas');
                    const sc = Math.min(1, 320 / Math.max(img.naturalWidth, img.naturalHeight));
                    c.width = Math.max(32, Math.round(img.naturalWidth * sc));
                    c.height = Math.max(32, Math.round(img.naturalHeight * sc));
                    c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
                    return c.toDataURL('image/jpeg', 0.82).split(',')[1] || '';
                }
            }
            if (typeof paintFrame === 'function' && (draft || scene())) {
                const c = await paintFrame(draft || scene(), frame || 0);
                if (c && c.width > 0) return c.toDataURL('image/jpeg', 0.8).split(',')[1] || '';
            }
        } catch (_) {}
        return '';
    }

    const fxRenderCache = new Map();
    let fxDebounceTimer = null;

    function triggerLiveMetalLayerEffect(fxName) {
        if (!nativeHandler() || !layer()) return;
        const entry = (typeof effects !== 'undefined') ? effects.find(e => e[0] === fxName) : null;
        const metalID = entry?.[2] || '';
        const lyr = layer();
        if (!fxName || !metalID) {
            delete lyr.osRenderedDataURL;
            render();
            return;
        }
        clearTimeout(fxDebounceTimer);
        fxDebounceTimer = setTimeout(async () => {
            try {
                const mix = Math.max(0, Math.min(1, (lyr.fxMix ?? 100) / 100));
                const cacheKey = (lyr.media || lyr.color || 'layer') + '|' + metalID + '|' + Math.round(mix * 20);
                if (fxRenderCache.has(cacheKey)) {
                    lyr.osRenderedDataURL = fxRenderCache.get(cacheKey);
                    render();
                    return;
                }
                const imgB64 = await captureLayerBase64();
                let dataURL = '';
                if (metalID.startsWith('3d:')) {
                    const shape = metalID.slice(3);
                    const res = await callOpenStar('render3DObject', { shape, imageBase64: imgB64, width: 320, height: 320 });
                    dataURL = res?.dataURL || '';
                } else if (metalID.startsWith('lut:') && imgB64) {
                    const lutID = metalID.slice(4);
                    const res = await callOpenStar('applyBundledLUT', { imageBase64: imgB64, lutID, intensity: mix });
                    dataURL = res?.dataURL || '';
                } else if (imgB64) {
                    const res = await callOpenStar('renderMetalEffect', { imageBase64: imgB64, effectID: metalID, timeSeconds: (frame || 0) / 30.0, mix });
                    dataURL = res?.dataURL || '';
                }
                if (dataURL && layer() === lyr && lyr.fx === fxName) {
                    if (fxRenderCache.size > 40) fxRenderCache.delete(fxRenderCache.keys().next().value);
                    fxRenderCache.set(cacheKey, dataURL);
                    lyr.osRenderedDataURL = dataURL;
                    render();
                }
            } catch (_) {}
        }, 90);
    }

    async function openAssetPacksModal(initialKind = 'sticker') {
        try {
            const kinds = [
                ['sticker', 'Stickers'],
                ['matte', 'Mattes'],
                ['lut', '3D LUTs'],
                ['sfx', 'SFX'],
                ['clip', 'Clips'],
                ['font', 'Fonts']
            ];
            let activeKind = 'sticker';
            let audioEl = null;

            const box = document.createElement('div');
            box.className = 'vs-sheet';
            box.innerHTML =
                '<div class="vs-sheet-head">' +
                '  <strong>Media Packs (380+)</strong>' +
                '  <button type="button" data-close>Done</button>' +
                '</div>' +
                '<div data-tabs class="vs-tabs">' +
                kinds.map(([k, label]) => '<button type="button" data-kind="' + k + '">' + label + '</button>').join('') +
                '</div>' +
                '<div data-preview-bar style="display:none;padding:9px 12px;background:#fff;align-items:center;gap:10px;border-bottom:1px solid #e2e2e7">' +
                '  <img data-thumb style="width:52px;height:52px;object-fit:contain;border-radius:8px;background:#f0f0f4;border:1px solid #ddd">' +
                '  <div data-meta style="font-size:12px;font-weight:600;flex:1"></div>' +
                '</div>' +
                '<div data-list class="vs-grid"></div>';

            const listEl = box.querySelector('[data-list]');
            const previewBar = box.querySelector('[data-preview-bar]');
            const thumb = box.querySelector('[data-thumb]');
            const meta = box.querySelector('[data-meta]');

            async function loadTab(kind) {
                activeKind = kind;
                box.querySelectorAll('[data-kind]').forEach(b => {
                    b.classList.toggle('active', b.dataset.kind === kind);
                });
                const res = await callOpenStar('listAssetCatalog', { kind, limit: 120 });
                const items = res.items || [];
                listEl.innerHTML = items.map(item =>
                    '<button type="button" class="vs-card" data-asset-id="' + item.id + '">' +
                    '<div style="font-size:12px;font-weight:650">' + item.name + '</div>' +
                    '<div style="font-size:10px;color:#666">' + item.category + ' · ' + Math.max(1, Math.round((item.bytes || 0) / 1024)) + ' KB</div></button>'
                ).join('');
            }

            box.querySelector('[data-tabs]').addEventListener('click', ev => {
                const btn = ev.target.closest('button[data-kind]');
                if (btn) loadTab(btn.dataset.kind).catch(() => {});
            });

            listEl.addEventListener('click', async ev => {
                const btn = ev.target.closest('button[data-asset-id]');
                if (!btn) return;
                const id = btn.dataset.assetId;
                try {
                    if (activeKind === 'lut') {
                        const srcCanvas = document.querySelector('canvas');
                        if (srcCanvas && srcCanvas.width > 0) {
                            const b64 = srcCanvas.toDataURL('image/jpeg', 0.8).split(',')[1] || '';
                            const graded = await callOpenStar('applyBundledLUT', { imageBase64: b64, lutID: id, intensity: 1.0 });
                            previewBar.style.display = 'flex';
                            thumb.style.display = 'block';
                            thumb.src = graded.dataURL;
                            meta.textContent = 'Applied 3D LUT on Metal GPU: ' + id;
                            notice('3D LUT applied on Metal GPU');
                            return;
                        }
                    }
                    const loaded = await callOpenStar('loadAssetData', { assetID: id });
                    previewBar.style.display = 'flex';
                    meta.textContent = loaded.name + ' (' + Math.max(1, Math.round((loaded.bytes || 0) / 1024)) + ' KB)';
                    if (loaded.mimeType && loaded.mimeType.startsWith('image/')) {
                        thumb.style.display = 'block';
                        thumb.src = loaded.dataURL;
                        if (typeof draft !== 'undefined' && draft && (activeKind === 'sticker' || activeKind === 'clip' || activeKind === 'matte')) {
                            colorLayer('photo', { title: loaded.name, osRenderedDataURL: loaded.dataURL });
                            notice('Added ' + loaded.name + ' to Layer ' + (li + 1));
                            box.remove();
                        }
                    } else if (loaded.mimeType === 'audio/wav') {
                        thumb.style.display = 'none';
                        if (audioEl) audioEl.pause();
                        audioEl = new Audio(loaded.dataURL);
                        audioEl.play().catch(() => {});
                        if (typeof scene === 'function' && scene() && typeof storeMedia === 'function') {
                            const wavBlob = await (await fetch(loaded.dataURL)).blob();
                            const mid = uid();
                            await storeMedia(mid, wavBlob);
                            scene().audio = mid;
                            muted = false;
                            persist();
                            notice('Attached SFX: ' + loaded.name);
                        } else {
                            notice('Playing SFX: ' + loaded.name);
                        }
                    } else if (loaded.mimeType === 'font/ttf') {
                        thumb.style.display = 'none';
                        const fam = 'OSFont_' + loaded.id.replace(/[^a-z0-9]/gi, '_');
                        if (!document.getElementById('style_' + fam)) {
                            const st = document.createElement('style');
                            st.id = 'style_' + fam;
                            st.textContent = '@font-face{font-family:"' + fam + '";src:url(' + loaded.dataURL + ') format("truetype")}';
                            document.head.appendChild(st);
                        }
                        if (typeof draft !== 'undefined' && draft) {
                            if (layer()?.kind === 'text') {
                                layer().fontFamily = '"' + fam + '"';
                                render();
                            } else {
                                colorLayer('text', { text: loaded.name, color: '#ffffff', fontFamily: '"' + fam + '"' });
                            }
                            notice('Applied font: ' + loaded.name);
                            box.remove();
                        }
                    } else {
                        thumb.style.display = 'none';
                        notice('Loaded ' + loaded.name);
                    }
                } catch (e) {
                    notice(e.message || 'Asset preview failed');
                }
            });

            box.querySelector('[data-close]').addEventListener('click', () => {
                if (audioEl) audioEl.pause();
                box.remove();
            });
            document.body.appendChild(box);
            await loadTab(initialKind || 'sticker');
        } catch (err) {
            message('OpenStar Media Packs', err.message || 'Unable to load asset packs.');
        }
    }

    const OS_PREFS_KEY = 'openstar.ui.prefs.v1';
    function loadPrefs() {
        try { return Object.assign({ accent: '#af126f', resolution: '1080p', fps: 30, giphyKey: '' }, JSON.parse(localStorage.getItem(OS_PREFS_KEY) || '{}')); }
        catch { return { accent: '#af126f', resolution: '1080p', fps: 30, giphyKey: '' }; }
    }
    function applyPrefs(prefs) {
        document.documentElement.style.setProperty('--ink', prefs.accent || '#af126f');
        if (typeof device !== 'undefined' && device) device.style.setProperty('--ink', prefs.accent || '#af126f');
        try { localStorage.setItem(OS_PREFS_KEY, JSON.stringify(prefs)); } catch (_) {}
    }
    applyPrefs(loadPrefs());

    window.addEventListener('openstar:fxMix', () => {
        if (typeof layer === 'function' && layer()?.fx) triggerLiveMetalLayerEffect(layer().fx);
    });

    async function openGiphyPicker() {
        try {
            const prefs = loadPrefs();
            let stickersOnly = false;
            const box = document.createElement('div');
            box.className = 'vs-sheet';
            box.innerHTML =
                '<div class="vs-sheet-head"><strong>GIPHY GIFs & Stickers</strong><button type="button" data-close>Done</button></div>' +
                '<div style="padding:8px 12px;background:#fff;border-bottom:1px solid #e2e2e7;display:flex;gap:6px">' +
                '  <input data-q type="search" placeholder="Search GIPHY..." style="flex:1;padding:8px 10px;border-radius:8px;border:1px solid #d4d4d8;font-size:14px">' +
                '  <button type="button" data-go style="padding:8px 12px;border-radius:8px;border:0;background:var(--ink,#af126f);color:#fff;font-weight:650">Go</button>' +
                '</div>' +
                '<div class="vs-tabs">' +
                '  <button type="button" data-mode="gifs" class="active">GIFs</button>' +
                '  <button type="button" data-mode="stickers">Stickers</button>' +
                '  <button type="button" data-mode="bundled">Bundled Clips (16)</button>' +
                '</div>' +
                '<div data-grid class="vs-grid"></div>';
            const qEl = box.querySelector('[data-q]');
            const grid = box.querySelector('[data-grid]');

            async function runSearch(forceBundled = false) {
                grid.innerHTML = '<div style="grid-column:1/-1;text-align:center;padding:24px;color:#666;font-size:13px">Loading…</div>';
                if (forceBundled) {
                    const res = await callOpenStar('listAssetCatalog', { kind: 'clip', query: qEl.value.trim(), limit: 30 });
                    const items = res.items || [];
                    grid.innerHTML = items.map(it =>
                        '<button type="button" class="vs-card" data-bundled="' + it.id + '"><div style="font-size:12px;font-weight:650">' + it.name + '</div><div style="font-size:10px;color:#666">Bundled Animated GIF</div></button>'
                    ).join('');
                    return;
                }
                const res = await callOpenStar('searchGiphy', { query: qEl.value.trim(), stickers: stickersOnly, limit: 24, apiKey: prefs.giphyKey || '' });
                const items = res.items || [];
                grid.innerHTML = items.map(it => it.isBundled
                    ? '<button type="button" class="vs-card" data-bundled="' + it.assetID + '"><div style="font-size:12px;font-weight:650">' + it.title + '</div><div style="font-size:10px;color:#666">Offline Bundled GIF</div></button>'
                    : '<button type="button" class="vs-card" data-url="' + it.fullURL + '" data-title="' + (it.title || 'GIF') + '" style="padding:4px;overflow:hidden"><img src="' + it.thumbURL + '" style="width:100%;height:92px;object-fit:cover;border-radius:6px;display:block" alt=""></button>'
                ).join('');
            }

            box.querySelector('[data-go]').addEventListener('click', () => runSearch(false));
            qEl.addEventListener('keydown', e => { if (e.key === 'Enter') runSearch(false); });
            box.querySelectorAll('[data-mode]').forEach(b => b.addEventListener('click', () => {
                box.querySelectorAll('[data-mode]').forEach(x => x.classList.remove('active'));
                b.classList.add('active');
                if (b.dataset.mode === 'bundled') { runSearch(true); }
                else { stickersOnly = b.dataset.mode === 'stickers'; runSearch(false); }
            }));
            grid.addEventListener('click', async ev => {
                const btn = ev.target.closest('button');
                if (!btn) return;
                try {
                    let dataURL = '';
                    let title = btn.dataset.title || 'GIF';
                    if (btn.dataset.bundled) {
                        const loaded = await callOpenStar('loadAssetData', { assetID: btn.dataset.bundled });
                        dataURL = loaded.dataURL;
                        title = loaded.name;
                    } else if (btn.dataset.url) {
                        const dl = await callOpenStar('downloadGiphyGIF', { url: btn.dataset.url });
                        dataURL = dl.dataURL;
                    }
                    if (dataURL && typeof draft !== 'undefined' && draft) {
                        colorLayer('photo', { title, osRenderedDataURL: dataURL });
                        notice('Added ' + title + ' to Layer ' + (li + 1));
                        box.remove();
                    }
                } catch (e) { notice(e.message || 'Could not load GIF'); }
            });
            box.querySelector('[data-close]').addEventListener('click', () => box.remove());
            document.body.appendChild(box);
            await runSearch(false);
        } catch (err) {
            message('GIPHY', err.message || 'Unable to open GIPHY.');
        }
    }

    function openVideoStarSettings() {
        const prefs = loadPrefs();
        const accents = [['#af126f', 'Classic Pink'], ['#e11d48', 'Neon Rose'], ['#007aff', 'Electric Blue'], ['#7c3aed', 'Cyber Purple'], ['#111827', 'Graphite']];
        const box = document.createElement('div');
        box.className = 'vs-sheet';
        box.innerHTML =
            '<div class="vs-sheet-head"><strong>Video Star Settings</strong><button type="button" data-close>Done</button></div>' +
            '<div style="flex:1;overflow:auto">' +
            '  <div class="vs-setting-row"><span>Accent Theme</span><div style="display:flex;gap:6px">' +
            accents.map(([hex, name]) => '<button type="button" data-accent="' + hex + '" title="' + name + '" style="width:24px;height:24px;border-radius:50%;background:' + hex + ';border:' + (prefs.accent === hex ? '2.5px solid #000' : '1px solid #ccc') + '"></button>').join('') +
            '  </div></div>' +
            '  <div class="vs-setting-row"><span>Preview Audio</span><button type="button" data-toggle-audio style="padding:5px 12px;border-radius:7px;border:1px solid #ccc;font-weight:650">' + (muted ? 'Off' : 'On') + '</button></div>' +
            '  <div class="vs-setting-row"><span>Transparency Grid</span><button type="button" data-toggle-grid style="padding:5px 12px;border-radius:7px;border:1px solid #ccc;font-weight:650">' + (grid ? 'On' : 'Off') + '</button></div>' +
            '  <div class="vs-setting-row"><span>Export Resolution</span><select data-res style="padding:5px 8px;border-radius:7px;border:1px solid #ccc">' +
            ['720p', '1080p', '4K'].map(r => '<option value="' + r + '"' + (prefs.resolution === r ? ' selected' : '') + '>' + r + '</option>').join('') +
            '  </select></div>' +
            '  <div class="vs-setting-row"><span>Default Frame Rate</span><select data-fps style="padding:5px 8px;border-radius:7px;border:1px solid #ccc">' +
            [24, 30, 60].map(f => '<option value="' + f + '"' + (Number(prefs.fps) === f ? ' selected' : '') + '>' + f + ' fps</option>').join('') +
            '  </select></div>' +
            '  <div class="vs-setting-row" style="flex-direction:column;align-items:stretch;gap:6px"><span>GIPHY API Key (optional)</span><input data-giphy-key type="text" value="' + (prefs.giphyKey || '') + '" placeholder="Uses default key if blank" style="padding:7px 9px;border-radius:7px;border:1px solid #ccc;font-size:13px"></div>' +
            '  <div class="vs-setting-row"><button type="button" data-engine style="color:var(--ink,#af126f);font-weight:650">Engine & FFmpeg Status</button><button type="button" data-purge style="color:#d93025;font-weight:650">Clear GPU Cache</button></div>' +
            '</div>';
        box.querySelectorAll('[data-accent]').forEach(b => b.addEventListener('click', () => {
            prefs.accent = b.dataset.accent;
            applyPrefs(prefs);
            box.remove();
            openVideoStarSettings();
        }));
        box.querySelector('[data-toggle-audio]').addEventListener('click', e => { muted = !muted; e.target.textContent = muted ? 'Off' : 'On'; });
        box.querySelector('[data-toggle-grid]').addEventListener('click', e => { grid = !grid; e.target.textContent = grid ? 'On' : 'Off'; render(); });
        box.querySelector('[data-res]').addEventListener('change', e => { prefs.resolution = e.target.value; applyPrefs(prefs); });
        box.querySelector('[data-fps]').addEventListener('change', e => { prefs.fps = Number(e.target.value); applyPrefs(prefs); });
        box.querySelector('[data-giphy-key]').addEventListener('change', e => { prefs.giphyKey = e.target.value.trim(); applyPrefs(prefs); });
        box.querySelector('[data-engine]').addEventListener('click', () => { box.remove(); showEngineStatus(); });
        box.querySelector('[data-purge]').addEventListener('click', () => { callOpenStar('purgeCaches').then(() => notice('Cleared Metal GPU cache')).catch(() => {}); });
        box.querySelector('[data-close]').addEventListener('click', () => box.remove());
        document.body.appendChild(box);
    }

    // Wrap global action() cleanly to extend menus with OpenStar native features
    const originalAction = window.action;
    if (typeof originalAction === 'function') {
        window.action = function openStarAction(a) {
            const [cmd, ...rest] = a.split(':');
            const arg = rest.join(':');

            if (cmd === 'osMegaFx') {
                if (!nativeHandler()) return message('OpenStar Metal FX', '2,738 Metal GPU effects require the iOS app.');
                return openMegaEffectBrowser();
            }
            if (cmd === 'osApplyFx') {
                const [fxId, ...nameParts] = arg.split('|');
                return applyOpenStarMetalEffect(fxId, nameParts.join('|'));
            }
            if (cmd === 'osTemplates') return openTemplatesBrowser();
            if (cmd === 'osStudio3D') return open3DStudioModal();
            if (cmd === 'osAssetPacks') return openAssetPacksModal(arg || 'sticker');
            if (cmd === 'clearFx' && layer()) { delete layer().osRenderedDataURL; }
            if (cmd === 'fx') {
                const res = originalAction(a);
                triggerLiveMetalLayerEffect(layer()?.fx || '');
                return res;
            }
            if (cmd === 'source' && nativeHandler()) {
                if (arg === 'Stickers' || arg === 'Overlay' || arg === 'Zaps!') { clearPanel(); return openAssetPacksModal('sticker'); }
                if (arg === 'Particles') { clearPanel(); return openAssetPacksModal('clip'); }
                if (arg === 'GIF') { clearPanel(); return openGiphyPicker(); }
                if (arg === '3D Object') { clearPanel(); return open3DStudioModal(); }
                if (arg === 'Animated Text') { clearPanel(); return openAssetPacksModal('font'); }
            }
            if (cmd === 'audio' && nativeHandler()) {
                if (screen === 'home') openScene();
                if (!scene()) { message('Audio', 'Add a scene first.'); return; }
                menu([
                    ['osAssetPacks:sfx', 'Studio SFX Pack (60 Sounds)'],
                    ['importAudio', 'Import Audio File'],
                    ['mute', muted ? 'Unmute Preview' : 'Mute Preview'],
                    ['removeAudio', 'Remove Audio', !scene().audio]
                ], 'left:8px;bottom:calc(var(--bottom) + 50px)', 'Audio & SFX');
                return;
            }
            if (cmd === 'osExportTplQR') {
                return callOpenStar('exportTemplateQR', { templateID: arg })
                    .then(card => deliver(base64ToBlob(card.pngBase64, 'image/png'), arg.replace(/\./g, '_') + '_QR.png'))
                    .then(() => notice('Template QR card ready'))
                    .catch(err => message('Template QR', err.message || 'Export failed'));
            }
            if (cmd === 'osShareQR') return shareCurrentLayerQR();
            if (cmd === 'osImportQRPrompt') return form('Paste OSQR1 QR Code', 'OSQR1:', 'osDoImportQR');
            if (cmd === 'osDoImportQR') return importQRCodeString();
            if (cmd === 'osEngineInfo') return showEngineStatus();
            if (cmd === 'osPurgeCaches') {
                return callOpenStar('purgeCaches')
                    .then(() => { clearPanel(); notice('Cleared Metal GPU & frame caches'); })
                    .catch(() => clearPanel());
            }

            // Enhance existing Video Star menus when running inside OpenStar iOS
            if (nativeHandler()) {
                if (cmd === 'libraryInfo') {
                    return openMegaEffectBrowser('OpenStar Effect Library (2,738)');
                }
                if (cmd === 'effectSearch') {
                    return openMegaEffectBrowser('Search 2,738 Metal FX');
                }
                if (cmd === 'presets') {
                    menu([
                        ['osStudio3D', '3D Objects & Camera (Metal 3D)'],
                        ['osAssetPacks', 'Stickers, Mattes, LUTs, SFX & Clips'],
                        ['osShareQR', 'Share OSQR1 QR Card', !layer()],
                        ['osImportQRPrompt', 'Import OSQR1 QR Code'],
                        ['osMegaFx', 'Browse 2,738 Metal FX'],
                        ['osTemplates', '60+ Multi-Layer QR Templates'],
                        ['resetPose', 'Reset Transform', !layer()],
                        ['clearFx', 'Clear Effect', !layer()],
                        ['mirror', 'Mirror', !layer()]
                    ], 'left:60px;top:calc(var(--top) + 43px)', 'OpenStar Studio');
                    return;
                }
                if (cmd === 'settings') {
                    return openVideoStarSettings();
                }
            }

            return originalAction(a);
        };
    }
})();
