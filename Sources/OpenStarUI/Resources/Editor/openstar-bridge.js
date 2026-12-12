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
                        ['osShareQR', 'Share OSQR1 QR Card', !layer()],
                        ['osImportQRPrompt', 'Import OSQR1 QR Code'],
                        ['osMegaFx', 'Browse 2,738 Metal FX'],
                        ['osTemplates', '60+ Multi-Layer QR Templates'],
                        ['resetPose', 'Reset Transform', !layer()],
                        ['clearFx', 'Clear Effect', !layer()],
                        ['mirror', 'Mirror', !layer()]
                    ], 'left:60px;top:calc(var(--top) + 43px)', 'OpenStar QR & FX');
                    return;
                }
                if (cmd === 'settings') {
                    const p = project();
                    menu([
                        ['mute', 'Preview Audio ' + (muted ? 'Off' : 'On')],
                        ['rename', 'Rename Project', !p],
                        ['restoreProject', 'Import Project'],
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
