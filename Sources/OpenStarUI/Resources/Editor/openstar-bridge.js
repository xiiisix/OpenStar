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
            box.className = 'os-modal';
            box.style.cssText = 'position:fixed;inset:calc(var(--top) + 12px) 10px calc(var(--bottom) + 12px);z-index:120;background:rgba(24,26,34,.97);color:#fff;border-radius:18px;border:1px solid rgba(255,255,255,.16);display:flex;flex-direction:column;overflow:hidden;font-family:-apple-system,system-ui,sans-serif;box-shadow:0 18px 46px rgba(0,0,0,.6)';
            box.innerHTML =
                '<div style="display:flex;align-items:center;justify-content:space-between;padding:12px 14px;border-bottom:1px solid rgba(255,255,255,.12)">' +
                '  <div style="font-weight:700;font-size:15px">OpenStar 3D Studio (Metal GPU)</div>' +
                '  <button type="button" data-close style="background:rgba(255,255,255,.14);color:#fff;border:0;border-radius:10px;padding:6px 12px;font-weight:600">Done</button>' +
                '</div>' +
                '<div style="display:flex;justify-content:center;align-items:center;padding:10px;background:radial-gradient(circle at 50% 40%, #2a314a, #101219);min-height:190px">' +
                '  <img data-preview style="width:184px;height:184px;object-fit:contain" alt="3D Preview">' +
                '</div>' +
                '<div style="padding:8px 12px;display:grid;grid-template-columns:1fr 1fr;gap:6px;font-size:12px;border-bottom:1px solid rgba(255,255,255,.1)">' +
                '  <label>Yaw <input data-yaw type="range" min="-3.14" max="3.14" step="0.08" value="0.58" style="width:100%"></label>' +
                '  <label>Pitch <input data-pitch type="range" min="-1.5" max="1.5" step="0.08" value="0.32" style="width:100%"></label>' +
                '  <label>Zoom <input data-zoom type="range" min="0.55" max="1.65" step="0.05" value="1.0" style="width:100%"></label>' +
                '  <label>Shader <select data-mode style="width:100%;background:#1e2230;color:#fff;border:1px solid rgba(255,255,255,.2);border-radius:6px;padding:3px">' +
                modes.map(m => '<option value="' + m.id + '">' + m.name + '</option>').join('') +
                '  </select></label>' +
                '</div>' +
                '<div data-grid style="flex:1;overflow:auto;padding:8px 12px;display:grid;grid-template-columns:1fr 1fr;gap:7px"></div>';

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
                '<button type="button" data-id="' + item.id + '" data-obj="' + (item.isOBJ ? '1' : '0') + '" style="text-align:left;padding:9px 10px;border-radius:10px;border:1px solid rgba(255,255,255,.12);background:rgba(255,255,255,.06);color:#fff">' +
                '<div style="font-size:12px;font-weight:600">' + item.name + '</div>' +
                '<div style="font-size:10px;opacity:.65">' + item.cat + '</div></button>'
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
                const cacheKey = (lyr.media || lyr.color || 'layer') + '|' + metalID;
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
                    const res = await callOpenStar('applyBundledLUT', { imageBase64: imgB64, lutID, intensity: 1.0 });
                    dataURL = res?.dataURL || '';
                } else if (imgB64) {
                    const res = await callOpenStar('renderMetalEffect', { imageBase64: imgB64, effectID: metalID, timeSeconds: (frame || 0) / 30.0 });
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
            box.className = 'os-modal';
            box.style.cssText = 'position:fixed;inset:calc(var(--top) + 12px) 10px calc(var(--bottom) + 12px);z-index:120;background:rgba(24,26,34,.97);color:#fff;border-radius:18px;border:1px solid rgba(255,255,255,.16);display:flex;flex-direction:column;overflow:hidden;font-family:-apple-system,system-ui,sans-serif;box-shadow:0 18px 46px rgba(0,0,0,.6)';
            box.innerHTML =
                '<div style="display:flex;align-items:center;justify-content:space-between;padding:12px 14px;border-bottom:1px solid rgba(255,255,255,.12)">' +
                '  <div style="font-weight:700;font-size:15px">OpenStar Media Packs (380+)</div>' +
                '  <button type="button" data-close style="background:rgba(255,255,255,.14);color:#fff;border:0;border-radius:10px;padding:6px 12px;font-weight:600">Done</button>' +
                '</div>' +
                '<div data-tabs style="display:flex;gap:6px;overflow-x:auto;padding:8px 12px;border-bottom:1px solid rgba(255,255,255,.1)">' +
                kinds.map(([k, label]) => '<button type="button" data-kind="' + k + '" style="flex:0 0 auto;padding:6px 11px;border-radius:999px;border:0;background:rgba(255,255,255,.12);color:#fff;font-size:12px;font-weight:600">' + label + '</button>').join('') +
                '</div>' +
                '<div data-preview-bar style="display:none;padding:10px 12px;background:rgba(0,0,0,.35);align-items:center;gap:10px;border-bottom:1px solid rgba(255,255,255,.1)">' +
                '  <img data-thumb style="width:54px;height:54px;object-fit:contain;border-radius:8px;background:#111">' +
                '  <div data-meta style="font-size:12px;flex:1"></div>' +
                '</div>' +
                '<div data-list style="flex:1;overflow:auto;padding:8px 12px;display:grid;grid-template-columns:1fr 1fr;gap:7px"></div>';

            const listEl = box.querySelector('[data-list]');
            const previewBar = box.querySelector('[data-preview-bar]');
            const thumb = box.querySelector('[data-thumb]');
            const meta = box.querySelector('[data-meta]');

            async function loadTab(kind) {
                activeKind = kind;
                box.querySelectorAll('[data-kind]').forEach(b => {
                    b.style.background = b.dataset.kind === kind ? '#ff3b7f' : 'rgba(255,255,255,.12)';
                });
                const res = await callOpenStar('listAssetCatalog', { kind, limit: 120 });
                const items = res.items || [];
                listEl.innerHTML = items.map(item =>
                    '<button type="button" data-asset-id="' + item.id + '" style="text-align:left;padding:9px 10px;border-radius:10px;border:1px solid rgba(255,255,255,.12);background:rgba(255,255,255,.06);color:#fff">' +
                    '<div style="font-size:12px;font-weight:600">' + item.name + '</div>' +
                    '<div style="font-size:10px;opacity:.65">' + item.category + ' · ' + Math.max(1, Math.round((item.bytes || 0) / 1024)) + ' KB</div></button>'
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
                if (arg === 'Particles' || arg === 'GIF') { clearPanel(); return openAssetPacksModal('clip'); }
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
                    const p = project();
                    menu([
                        ['mute', 'Preview Audio ' + (muted ? 'Off' : 'On')],
                        ['rename', 'Rename Project', !p],
                        ['restoreProject', 'Import Project'],
                        ['osStudio3D', '3D Objects & Camera'],
                        ['osAssetPacks', 'Media Packs (380+ Assets)'],
                        ['osEngineInfo', 'OpenStar Engine Status'],
                        ['osPurgeCaches', 'Clear Metal GPU Cache']
                    ], 'left:8px;bottom:calc(var(--bottom) + 50px)', 'Settings');
                    return;
                }
            }

            return originalAction(a);
        };
    }
})();
