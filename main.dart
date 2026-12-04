// ==UserScript==
// @name         Grok Video Studio
// @namespace    https://grok.com/
// @version      2.7.0
// @description  Удобная студия для генерации видео в Grok (Первый кадр и Референс, 480p / 720p)
// @match        https://grok.com/*
// @run-at       document-idle
// @grant        none
// ==/UserScript==

(async () => {
  'use strict';

  // Защита от повторного запуска на одной странице
  if (window.__sgsLoaded) return;
  window.__sgsLoaded = true;

  const MAX_RECENT = 200;
  const DAY_TTL_MS = 24 * 60 * 60 * 1000;   // 24 часа хранения видео
  const TRASH_TTL_MS = 60 * 60 * 1000;      // 1 час хранения в корзине
  const STORAGE_KEY = 'grok_video_studio_prefs_v2';
  const FALLBACK_VIDEOS_KEY = 'grok_video_studio_videos_fallback_v1';
  const DB_NAME = 'grok_video_studio_db_v1';
  const DB_STORE = 'videos';

  const REF_PROMPT_LINE_1 = '@Image1 is the exact first frame of the video.';
  const REF_PROMPT_LINE_2 = '@Image2 is the exact last frame of the video.';
  const REF_PROMPT_PREFIX = `${REF_PROMPT_LINE_1}\n${REF_PROMPT_LINE_2}`;

  let busy = false;
  let cancelRequested = false;
  let activeWs = null;
  let recent = [];
  let trash = [];
  let activeGalleryTab = 'results'; // 'results' | 'trash'
  let cachedUid = '';

  // Состояние загруженных файлов и URL превью
  const slots = {
    first: { file: null, url: null },
    second: { file: null, url: null },
  };

  // Загружаем сохранённые настройки интерфейса
  function loadPrefs() {
    try {
      return JSON.parse(localStorage.getItem(STORAGE_KEY) || '{}');
    } catch {
      return {};
    }
  }

  function savePrefs(patch) {
    try {
      const next = { ...loadPrefs(), ...patch };
      localStorage.setItem(STORAGE_KEY, JSON.stringify(next));
    } catch {}
  }

  const prefs = loadPrefs();
  let currentTheme = prefs.theme === 'light' ? 'light' : 'dark';
  let currentMode = ['first', 'ref'].includes(prefs.mode) ? prefs.mode : 'first';
  let currentRes = ['480p', '720p'].includes(prefs.res) ? prefs.res : '720p';
  let currentDur = ['5', '6', '8', '10', '15'].includes(String(prefs.dur)) ? String(prefs.dur) : '6';
  let currentAr = ['2:3', '16:9', '1:1', '9:16', '3:2'].includes(prefs.ar) ? prefs.ar : '2:3';

  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const rid = () => crypto.randomUUID().replace(/-/g, '');

  // ---------- Хранилище видео (IndexedDB + fallback в localStorage) ----------
  let dbPromise = null;

  function openDb() {
    if (dbPromise) return dbPromise;
    dbPromise = new Promise((resolve, reject) => {
      if (!('indexedDB' in window)) return reject(new Error('IndexedDB недоступен'));
      const req = indexedDB.open(DB_NAME, 1);
      req.onupgradeneeded = () => {
        const db = req.result;
        if (!db.objectStoreNames.contains(DB_STORE)) {
          db.createObjectStore(DB_STORE, { keyPath: 'id' });
        }
      };
      req.onsuccess = () => resolve(req.result);
      req.onerror = () => reject(req.error || new Error('Ошибка открытия IndexedDB'));
    });
    return dbPromise;
  }

  function serializeFile(file) {
    if (!file || !(file instanceof Blob)) return null;
    return {
      blob: file,
      name: file.name || 'image.png',
      type: file.type || 'image/png',
      lastModified: file.lastModified || Date.now(),
    };
  }

  function deserializeFile(entry) {
    if (!entry || !entry.blob) return null;
    try {
      return new File([entry.blob], entry.name || 'image.png', {
        type: entry.type || entry.blob.type || 'image/png',
        lastModified: entry.lastModified || Date.now(),
      });
    } catch {
      return entry.blob;
    }
  }

  function toDbRecord(item) {
    return {
      id: item.id,
      url: item.url,
      prompt: item.prompt,
      meta: item.meta || {},
      createdAt: item.createdAt || Date.now(),
      deletedAt: item.deletedAt || null,
      params: item.params
        ? {
            mode: item.params.mode,
            res: item.params.res,
            dur: item.params.dur,
            ar: item.params.ar,
            prompt: item.params.prompt,
            files: {
              first: serializeFile(item.params.files?.first),
              second: serializeFile(item.params.files?.second),
            },
          }
        : null,
    };
  }

  function fromDbRecord(rec) {
    return {
      id: rec.id,
      url: rec.url,
      prompt: rec.prompt || '',
      meta: rec.meta || {},
      createdAt: Number(rec.createdAt) || Date.now(),
      deletedAt: rec.deletedAt ? Number(rec.deletedAt) : null,
      params: rec.params
        ? {
            mode: rec.params.mode,
            res: rec.params.res,
            dur: rec.params.dur,
            ar: rec.params.ar,
            prompt: rec.params.prompt || rec.prompt || '',
            files: {
              first: deserializeFile(rec.params.files?.first),
              second: deserializeFile(rec.params.files?.second),
            },
          }
        : null,
    };
  }

  function saveFallbackVideos() {
    try {
      const stripFiles = (item) => ({
        id: item.id,
        url: item.url,
        prompt: item.prompt,
        meta: item.meta,
        createdAt: item.createdAt,
        deletedAt: item.deletedAt || null,
        params: item.params
          ? {
              mode: item.params.mode,
              res: item.params.res,
              dur: item.params.dur,
              ar: item.params.ar,
              prompt: item.params.prompt,
              files: { first: null, second: null },
            }
          : null,
      });
      const all = [...recent, ...trash].map(stripFiles);
      localStorage.setItem(FALLBACK_VIDEOS_KEY, JSON.stringify(all));
    } catch {}
  }

  function loadFallbackVideos() {
    try {
      const raw = JSON.parse(localStorage.getItem(FALLBACK_VIDEOS_KEY) || '[]');
      return Array.isArray(raw) ? raw.map(fromDbRecord) : [];
    } catch {
      return [];
    }
  }

  async function dbPut(item) {
    try {
      const db = await openDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(DB_STORE, 'readwrite');
        tx.objectStore(DB_STORE).put(toDbRecord(item));
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error);
      });
    } catch {
      saveFallbackVideos();
    }
  }

  async function dbDelete(id) {
    try {
      const db = await openDb();
      await new Promise((resolve, reject) => {
        const tx = db.transaction(DB_STORE, 'readwrite');
        tx.objectStore(DB_STORE).delete(id);
        tx.oncomplete = () => resolve();
        tx.onerror = () => reject(tx.error);
      });
    } catch {
      saveFallbackVideos();
    }
  }

  async function dbGetAll() {
    try {
      const db = await openDb();
      const rows = await new Promise((resolve, reject) => {
        const tx = db.transaction(DB_STORE, 'readonly');
        const req = tx.objectStore(DB_STORE).getAll();
        req.onsuccess = () => resolve(req.result || []);
        req.onerror = () => reject(req.error);
      });
      return rows.map(fromDbRecord);
    } catch {
      return loadFallbackVideos();
    }
  }

  // ---------- Сессия ----------
  async function getSession() {
    const r = await fetch('/api/auth/session', { credentials: 'include' });
    if (!r.ok) return null;
    const d = await r.json();
    if (d?.status !== 'authenticated' || !d.session?.userId) return null;
    cachedUid = d.session.userId;
    return d.session;
  }

  // ---------- Загрузка картинки ----------
  async function uploadImage(file, isRef) {
    if (!file || (file.type && !file.type.startsWith('image/'))) {
      throw new Error('Нужен файл изображения (PNG, JPG, WebP).');
    }
    const fd = new FormData();
    fd.append('file', file, file.name || 'image.png');
    if (isRef) fd.append('file_source', 'IMAGINE_SELF_UPLOAD_FILE_SOURCE');
    const res = await fetch('/http/upload-file-v2/direct', {
      method: 'POST',
      body: fd,
      credentials: 'include',
    });
    if (!res.ok) throw new Error(`Ошибка загрузки изображения (${res.status})`);
    const id = (await res.json())?.fileMetadata?.fileMetadataId;
    if (!id) throw new Error('Сервер не вернул fileMetadataId.');
    return id;
  }

  // ---------- Вспомогательное ----------
  function hasRefPrefix(text) {
    const s = String(text || '');
    return s.includes(REF_PROMPT_LINE_1) && s.includes(REF_PROMPT_LINE_2);
  }

  function ensureRefPrefixText(text) {
    const trimmed = String(text || '').trim();
    if (hasRefPrefix(trimmed)) return trimmed;
    return trimmed ? `${REF_PROMPT_PREFIX}\n${trimmed}` : REF_PROMPT_PREFIX;
  }

  function formatRemainingTrash(deletedAt) {
    const leftMs = TRASH_TTL_MS - (Date.now() - deletedAt);
    if (leftMs <= 0) return 'скоро удалится';
    const mins = Math.ceil(leftMs / 60000);
    if (mins <= 1) return 'менее 1 мин';
    return `${mins} мин`;
  }

  function safeVideoUrl(url) {
    if (typeof url !== 'string' || !url.trim()) return null;
    try {
      const u = new URL(url.trim(), 'https://assets.grok.com/');
      return u.protocol === 'https:' && u.hostname === 'assets.grok.com' ? u.href : null;
    } catch {
      return null;
    }
  }

  function extractChunk(card) {
    if (!card || typeof card !== 'object') return null;
    for (const k of [
      'render_generated_video',
      'renderGeneratedVideo',
      'streamingVideoGenerationResponse',
      'streaming_video_generation_response',
    ]) {
      if (card[k]) {
        const inner = extractChunk(card[k]);
        if (inner) return inner;
      }
    }
    if (card.video_chunk || card.videoChunk) return card.video_chunk || card.videoChunk;
    if (
      'videoUrl' in card ||
      'video_url' in card ||
      ('progress' in card && ('videoId' in card || 'videoUuid' in card || 'video_uuid' in card))
    ) {
      return card;
    }
    return null;
  }

  function formatBytes(bytes) {
    if (!Number.isFinite(bytes) || bytes <= 0) return '0 B';
    if (bytes < 1024) return `${bytes} B`;
    if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
    return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
  }

  function errText(e) {
    if (!e || typeof e !== 'object') return String(e || 'Ошибка Grok');
    const msg =
      e.message ||
      e.detail ||
      e.reason ||
      e.error?.message ||
      e.code ||
      (() => {
        try {
          const s = JSON.stringify(e);
          return s && s !== '{}' ? s.slice(0, 260) : 'Ошибка потока Grok';
        } catch {
          return 'Ошибка потока Grok';
        }
      })();
    if (
      e.renderToolRateLimited !== undefined ||
      e.render_tool_rate_limited !== undefined ||
      /rate.?limit|quota|limits? (?:have been |has been )?reached/i.test(String(msg))
    ) {
      return `429 — лимит исчерпан (${msg})`;
    }
    return String(msg);
  }

  // Если URL видео не пришёл по потоку — ищем его в истории разговора
  async function fetchHistoryUrl(convId, responseId, srcIds) {
    for (let i = 0; i < 10; i++) {
      if (cancelRequested) return null;
      let d = null;
      try {
        const r = await fetch(
          `/rest/app-chat/conversations/${encodeURIComponent(convId)}/responses?includeThreads=true`,
          { credentials: 'include' }
        );
        if (r.ok) d = await r.json();
      } catch {}

      const item = (d?.responses || []).find(
        (x) => x?.responseId === responseId && x?.sender === 'assistant'
      );
      if (item) {
        if (item.streamErrors?.length) throw new Error(errText(item.streamErrors[0]));

        const candidates = [];
        for (const raw of item.cardAttachmentsJson || []) {
          try { candidates.push(typeof raw === 'string' ? JSON.parse(raw) : raw); } catch {}
        }
        candidates.push(...(item.outputChunks || []));

        for (const cand of candidates) {
          const c = extractChunk(cand);
          if (c?.moderated) throw new Error('Отклонено модерацией Grok.');
          const u = safeVideoUrl(c?.video_url || c?.videoUrl);
          const id = c?.videoUuid || c?.video_uuid || c?.videoId || c?.video_id;
          if (u && !srcIds.has(id)) return { id, url: u };
        }

        for (const a of item.fileAttachmentAssetMetadata || []) {
          if (a?.isDeleted) continue;
          if (a?.auxKeys?.moderated === 'true') throw new Error('Отклонено модерацией Grok.');
          if (String(a?.mimeType || '').startsWith('video/')) {
            const u = safeVideoUrl(a.key);
            if (u && !srcIds.has(a.assetId)) return { id: a.assetId, url: u };
          }
        }

        if (item.message && /rate.?limit|limits? (?:have been |has been )?reached/i.test(item.message)) {
          throw new Error(`429: ${item.message}`);
        }
      }
      await sleep(500);
    }
    return null;
  }

  // ---------- Генерация видео ----------
  async function generateVideo({
    userId,
    isRef,
    ids,
    prompt,
    duration,
    resolutionName,
    aspectRatio,
    sourceFiles,
    onProgress,
  }) {
    // В режиме Reference @Image1/@Image2 превращаются в <IMAGE_0>/<IMAGE_1>
    const cleanPrompt = isRef
      ? prompt.replace(/@Image(1[0-4]|[1-9])\b/gi, (_, n) => `<IMAGE_${Number(n) - 1}>`)
      : prompt;

    const native = {
      prompt: cleanPrompt,
      input_assets: ids,
      aspect_ratio: aspectRatio,
      duration,
      resolution_name: resolutionName,
      skip_audio: false,
      model_name: 'imagine-video-gen',
    };
    if (!isRef) native.mode = 'custom';

    const srcIds = new Set(ids);
    const initId = 'evt_init_' + rid();
    const reqId = crypto.randomUUID();
    let sessionId = null, convId = null, responseId = null;
    let vidId = null, vidUrl = null, submitted = false, doneFlag = false;

    await new Promise((resolve, reject) => {
      const ws = new WebSocket(`wss://grok.com/ws/mgw/?uid=${encodeURIComponent(userId)}`);
      activeWs = ws;

      const hb = setInterval(() => {
        if (ws.readyState === 1) {
          ws.send(JSON.stringify({ event: { type: 'ping', event_id: 'evt_hb_' + rid() } }));
        }
      }, 3000);

      // Для длинных роликов (10–15 с) даём увеличенный таймаут
      const timeoutMs = duration >= 10 ? 240000 : 180000;
      const timer = setTimeout(
        () => finish(new Error(`Таймаут генерации (${Math.round(timeoutMs / 1000)} с).`)),
        timeoutMs
      );

      let finished = false;
      function finish(err) {
        if (finished) return;
        finished = true;
        clearInterval(hb);
        clearTimeout(timer);
        if (activeWs === ws) activeWs = null;
        try { if (ws.readyState < 2) ws.close(); } catch {}
        err ? reject(err) : resolve();
      }

      function inspectCard(card) {
        const c = extractChunk(card);
        if (!c) return;
        const aid = c.videoUuid || c.video_uuid;
        if (aid && !srcIds.has(aid)) vidId = aid;
        if (c.moderated === true) return finish(new Error('Отклонено модерацией Grok.'));
        const rej = c.rejection_reason ?? c.rejectionReason;
        if (rej !== undefined && rej !== null && rej !== 0 && rej !== '' && rej !== 'MEDIA_REJECTION_REASON_UNSPECIFIED') {
          return finish(new Error(`Отклонено: ${rej}`));
        }
        if (c.systemErrCode) return finish(new Error(String(c.systemErrCode)));
        if (typeof c.progress === 'number') onProgress(Math.min(100, Math.max(0, c.progress)));
        if ((c.progress ?? 0) >= 100 || c.is_final || c.isFinal) {
          const u = safeVideoUrl(c.video_url || c.videoUrl);
          if (u && !srcIds.has(aid)) vidUrl = u;
        }
      }

      ws.onopen = () => {
        if (cancelRequested) return finish(new Error('Отменено пользователем.'));
        ws.send(JSON.stringify({
          event: {
            type: 'session.create',
            event_id: initId,
            session: {
              model: 'imagine-video-gen',
              x_grok: {
                protocol_capabilities: ['conversation_attached', 'custom_methods_v1', 'workspace_servers_v1'],
                use_chunk: true,
                accept_interleaved_phases: true,
                enable_image_generation: true,
                enable_side_by_side: false,
                disable_artifact: true,
                disable_text_follow_ups: true,
              },
            },
          },
        }));
      };

      ws.onerror = () => finish(new Error(cancelRequested ? 'Отменено пользователем.' : 'Ошибка WebSocket.'));
      ws.onclose = () => {
        if (!doneFlag) {
          finish(new Error(cancelRequested ? 'Отменено пользователем.' : 'Соединение закрылось до завершения.'));
        }
      };

      ws.onmessage = (e) => {
        let env;
        try { env = JSON.parse(e.data); } catch { return; }
        const ev = env?.event;
        if (!ev) return;

        if (ev.type === 'session.created' && ev.client_event_id === initId && env.session_id) {
          sessionId = env.session_id;
          return;
        }

        if (sessionId && env.session_id === sessionId && ev.type === 'conversation.attached') {
          convId = ev.conversation?.id;
          if (!convId) return finish(new Error('Нет id разговора.'));
          if (!submitted) {
            submitted = true;
            ws.send(JSON.stringify({
              session_id: sessionId,
              event: {
                type: 'response.create',
                event_id: 'evt_studio_' + reqId,
                item: {
                  type: 'message',
                  role: 'user',
                  x_grok: {
                    client_message_id: reqId,
                    input_chunks: [
                      { text: { text: cleanPrompt } },
                      { media_gen: isRef ? { reference_to_video: native } : { image_to_video: native } },
                    ],
                  },
                },
              },
            }));
          }
          return;
        }

        if (ev.type === 'error' && (!env.session_id || env.session_id === sessionId)) {
          return finish(new Error(errText(ev.error || env)));
        }
        if (sessionId && env.session_id !== sessionId) return;

        if (ev.type === 'response.created') {
          if (!responseId) responseId = ev.response?.id;
          return;
        }
        const r = ev.response_id || ev.response?.id;
        if (responseId && r && r !== responseId) return;

        if (ev.type === 'response.chunk') {
          inspectCard(ev.chunk);
        } else if (ev.type === 'response.grok.output') {
          inspectCard(ev.output?.card_attachment);
          if (ev.output?.stream_error) {
            return finish(new Error(errText(ev.output.stream_error)));
          }
        } else if (ev.type === 'response.done') {
          doneFlag = true;
          const st = ev.response?.status;
          if (st !== 'completed') return finish(new Error(`Генерация завершилась со статусом ${st}.`));
          finish();
        } else if (ev.type === 'session.ended') {
          if (!doneFlag) finish(new Error('Сессия закрылась раньше времени.'));
        }
      };
    });

    if (cancelRequested) throw new Error('Отменено пользователем.');

    if (!vidUrl && convId && responseId) {
      const hist = await fetchHistoryUrl(convId, responseId, srcIds);
      if (hist) { vidId = hist.id || vidId; vidUrl = hist.url; }
    }
    if (!vidUrl) throw new Error('Генерация завершилась, но ссылки на видео нет.');

    return {
      id: vidId || `${Date.now()}_${rid().slice(0, 6)}`,
      url: vidUrl,
      prompt,
      createdAt: Date.now(),
      deletedAt: null,
      meta: {
        mode: isRef ? 'Референс' : 'Первый кадр',
        res: resolutionName,
        dur: `${duration}с`,
        ar: aspectRatio,
      },
      // Снимок всех исходных параметров и изображений для быстрого повтора генерации
      params: {
        mode: isRef ? 'ref' : 'first',
        res: resolutionName,
        dur: String(duration),
        ar: aspectRatio,
        prompt,
        files: {
          first: sourceFiles?.first || null,
          second: isRef ? (sourceFiles?.second || null) : null,
        },
      },
    };
  }

  // Ждём готовности DOM на случай раннего запуска
  if (!document.head || !document.body) {
    await new Promise((resolve) => {
      document.addEventListener('DOMContentLoaded', resolve, { once: true });
    });
  }
  if (document.getElementById('sgs-root')) return;

  // ---------- Стили интерфейса ----------
  const style = document.createElement('style');
  style.id = 'sgs-styles';
  style.textContent = `
    #sgs-root {
      --bg: #0b0d12;
      --surface: #131620;
      --surface-2: #1a1f2e;
      --surface-hover: #22283a;
      --border: rgba(255, 255, 255, 0.09);
      --border-strong: rgba(255, 255, 255, 0.18);
      --text: #f3f5f9;
      --text-muted: #949eb3;
      --accent: #6366f1;
      --accent-2: #8b5cf6;
      --accent-soft: rgba(99, 102, 241, 0.16);
      --danger: #ef4444;
      --danger-soft: rgba(239, 68, 68, 0.14);
      --success: #22c55e;
      --success-soft: rgba(34, 197, 94, 0.14);
      --warn: #f59e0b;
      --shadow: 0 18px 48px rgba(0, 0, 0, 0.45);

      position: fixed;
      inset: 0;
      z-index: 999999;
      background:
        radial-gradient(900px 500px at 10% -10%, rgba(99, 102, 241, 0.14), transparent 60%),
        radial-gradient(700px 420px at 95% 0%, rgba(139, 92, 246, 0.12), transparent 60%),
        var(--bg);
      color: var(--text);
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Inter, Roboto, sans-serif;
      font-size: 14px;
      line-height: 1.45;
      display: flex;
      flex-direction: column;
      overflow: hidden;
      box-sizing: border-box;
    }

    #sgs-root[data-theme="light"] {
      --bg: #f4f6fa;
      --surface: #ffffff;
      --surface-2: #f0f3f8;
      --surface-hover: #e5eaf3;
      --border: rgba(15, 23, 42, 0.09);
      --border-strong: rgba(15, 23, 42, 0.18);
      --text: #0f172a;
      --text-muted: #5a657b;
      --accent: #4f46e5;
      --accent-2: #7c3aed;
      --accent-soft: rgba(79, 70, 229, 0.11);
      --danger: #dc2626;
      --danger-soft: rgba(220, 38, 38, 0.1);
      --success: #16a34a;
      --success-soft: rgba(22, 163, 74, 0.12);
      --shadow: 0 12px 32px rgba(15, 23, 42, 0.08);
    }

    #sgs-root *, #sgs-root *::before, #sgs-root *::after {
      box-sizing: border-box;
    }

    /* Шапка */
    .sgs-header {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      padding: 12px 20px;
      border-bottom: 1px solid var(--border);
      background: var(--surface);
      flex-shrink: 0;
    }

    .sgs-brand {
      display: flex;
      align-items: center;
      gap: 10px;
      font-weight: 700;
      font-size: 15px;
      letter-spacing: -0.01em;
    }

    .sgs-logo {
      width: 30px;
      height: 30px;
      border-radius: 9px;
      background: linear-gradient(135deg, var(--accent), var(--accent-2));
      display: grid;
      place-items: center;
      color: #fff;
      font-size: 15px;
      box-shadow: 0 4px 14px rgba(99, 102, 241, 0.35);
    }

    .sgs-header-right {
      display: flex;
      align-items: center;
      gap: 10px;
      flex-wrap: wrap;
    }

    .sgs-auth-pill {
      display: inline-flex;
      align-items: center;
      gap: 7px;
      padding: 5px 11px;
      border-radius: 999px;
      background: var(--surface-2);
      border: 1px solid var(--border);
      font-size: 12px;
      color: var(--text-muted);
    }

    .sgs-dot {
      width: 8px;
      height: 8px;
      border-radius: 50%;
      background: var(--warn);
      flex-shrink: 0;
    }
    .sgs-dot.ok { background: var(--success); box-shadow: 0 0 8px rgba(34, 197, 94, 0.6); }
    .sgs-dot.err { background: var(--danger); }

    .sgs-icon-btn {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 7px 12px;
      border-radius: 9px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      color: var(--text);
      font-size: 13px;
      font-weight: 500;
      cursor: pointer;
      transition: background 0.15s, border-color 0.15s, transform 0.1s;
    }
    .sgs-icon-btn:hover {
      background: var(--surface-hover);
      border-color: var(--border-strong);
    }
    .sgs-icon-btn:active { transform: scale(0.98); }

    /* Рабочая область */
    .sgs-body {
      flex: 1;
      display: grid;
      grid-template-columns: minmax(380px, 470px) 1fr;
      min-height: 0;
      overflow: hidden;
    }

    @media (max-width: 960px) {
      .sgs-body {
        grid-template-columns: 1fr;
        overflow-y: auto;
      }
    }

    /* Левая колонка — управление */
    .sgs-sidebar {
      padding: 18px 20px 24px;
      border-right: 1px solid var(--border);
      overflow-y: auto;
      overflow-anchor: none;
      display: flex;
      flex-direction: column;
      gap: 16px;
      background: var(--surface);
    }

    .sgs-section-label {
      font-size: 12px;
      font-weight: 600;
      text-transform: uppercase;
      letter-spacing: 0.05em;
      color: var(--text-muted);
      margin-bottom: 8px;
      display: flex;
      align-items: center;
      justify-content: space-between;
    }

    /* Сегментированный переключатель режимов */
    .sgs-tabs {
      display: grid;
      grid-template-columns: repeat(2, 1fr);
      gap: 4px;
      padding: 4px;
      background: var(--surface-2);
      border: 1px solid var(--border);
      border-radius: 12px;
    }

    .sgs-tab {
      border: 0;
      background: transparent;
      color: var(--text-muted);
      padding: 8px 10px;
      border-radius: 9px;
      font-size: 13px;
      font-weight: 600;
      cursor: pointer;
      transition: background 0.15s, color 0.15s, box-shadow 0.15s;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }
    .sgs-tab:hover { color: var(--text); }
    .sgs-tab.active {
      background: linear-gradient(135deg, var(--accent), var(--accent-2));
      color: #fff;
      box-shadow: 0 4px 12px rgba(99, 102, 241, 0.35);
    }

    /* Зоны загрузки изображений */
    .sgs-drop-grid {
      display: grid;
      grid-template-columns: 1fr;
      gap: 10px;
      position: relative;
      align-items: stretch;
    }
    .sgs-drop-grid.dual {
      grid-template-columns: 1fr 1fr;
    }

    .sgs-dropzone {
      position: relative;
      min-height: 146px;
      border-radius: 13px;
      border: 1.5px dashed var(--border-strong);
      background: var(--surface-2);
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
      cursor: pointer;
      transition: border-color 0.15s, background 0.15s, box-shadow 0.15s;
    }
    .sgs-dropzone:hover,
    .sgs-dropzone.dragover {
      border-color: var(--accent);
      background: var(--accent-soft);
    }
    .sgs-dropzone.has-file {
      border-style: solid;
      border-color: var(--border-strong);
      background: #080a0f;
    }
    .sgs-dropzone input[type="file"] {
      display: none !important;
    }

    .sgs-drop-empty {
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      text-align: center;
      padding: 16px 12px;
      gap: 4px;
      pointer-events: none;
    }
    .sgs-dropzone.has-file .sgs-drop-empty {
      display: none;
    }
    .sgs-drop-icon {
      font-size: 24px;
      line-height: 1;
      margin-bottom: 4px;
    }
    .sgs-drop-title {
      font-size: 13px;
      font-weight: 600;
      color: var(--text);
    }
    .sgs-drop-sub {
      font-size: 11.5px;
      color: var(--text-muted);
    }

    .sgs-preview-wrap {
      display: none;
      position: relative;
      width: 100%;
      height: 156px;
    }
    .sgs-dropzone.has-file .sgs-preview-wrap {
      display: block;
    }
    .sgs-preview-img {
      width: 100%;
      height: 100%;
      object-fit: cover;
      display: block;
    }
    .sgs-preview-tag {
      position: absolute;
      top: 8px;
      left: 8px;
      padding: 3px 8px;
      border-radius: 999px;
      background: rgba(11, 13, 18, 0.78);
      backdrop-filter: blur(4px);
      color: #fff;
      font-size: 11px;
      font-weight: 600;
      border: 1px solid rgba(255, 255, 255, 0.16);
    }
    .sgs-clear-img {
      position: absolute;
      top: 8px;
      right: 8px;
      width: 24px;
      height: 24px;
      border-radius: 50%;
      border: 1px solid rgba(255, 255, 255, 0.22);
      background: rgba(11, 13, 18, 0.8);
      color: #fff;
      font-size: 15px;
      line-height: 1;
      display: grid;
      place-items: center;
      cursor: pointer;
      transition: background 0.15s;
    }
    .sgs-clear-img:hover {
      background: var(--danger);
      border-color: var(--danger);
    }
    .sgs-preview-bar {
      position: absolute;
      left: 0;
      right: 0;
      bottom: 0;
      padding: 18px 8px 6px;
      background: linear-gradient(to top, rgba(0, 0, 0, 0.82), transparent);
      color: #e5e7eb;
      font-size: 11px;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }

    .sgs-swap-btn {
      position: absolute;
      top: 50%;
      left: 50%;
      transform: translate(-50%, -50%);
      z-index: 3;
      width: 30px;
      height: 30px;
      border-radius: 50%;
      border: 1px solid var(--border-strong);
      background: var(--surface);
      color: var(--text);
      font-size: 14px;
      place-items: center;
      cursor: pointer;
      box-shadow: 0 4px 12px rgba(0, 0, 0, 0.35);
      transition: background 0.15s, transform 0.15s;
    }
    .sgs-swap-btn:hover {
      background: var(--accent);
      color: #fff;
      border-color: var(--accent);
      transform: translate(-50%, -50%) scale(1.06);
    }

    /* Кнопки-пилюли параметров */
    .sgs-pills {
      display: flex;
      flex-wrap: wrap;
      gap: 6px;
    }
    .sgs-pill {
      display: inline-flex;
      align-items: center;
      gap: 5px;
      padding: 7px 11px;
      border-radius: 9px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      color: var(--text-muted);
      font-size: 12.5px;
      font-weight: 600;
      cursor: pointer;
      transition: background 0.15s, color 0.15s, border-color 0.15s;
    }
    .sgs-pill:hover {
      background: var(--surface-hover);
      color: var(--text);
      border-color: var(--border-strong);
    }
    .sgs-pill.active {
      background: var(--accent-soft);
      border-color: var(--accent);
      color: var(--text);
    }
    .sgs-badge-hd {
      font-size: 10px;
      font-weight: 700;
      padding: 1px 5px;
      border-radius: 4px;
      background: linear-gradient(135deg, var(--accent), var(--accent-2));
      color: #fff;
      letter-spacing: 0.03em;
    }

    /* Блок повторов */
    .sgs-control-box {
      display: flex;
      align-items: center;
      justify-content: space-between;
      padding: 7px 12px;
      border-radius: 10px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      min-height: 40px;
    }
    .sgs-stepper {
      display: inline-flex;
      align-items: center;
      gap: 8px;
    }
    .sgs-step-btn {
      width: 24px;
      height: 24px;
      border-radius: 7px;
      border: 1px solid var(--border);
      background: var(--surface);
      color: var(--text);
      font-size: 15px;
      line-height: 1;
      display: grid;
      place-items: center;
      cursor: pointer;
      transition: background 0.15s, border-color 0.15s;
    }
    .sgs-step-btn:hover {
      background: var(--surface-hover);
      border-color: var(--border-strong);
    }

    /* Промпт */
    .sgs-prompt-tools {
      display: inline-flex;
      align-items: center;
      gap: 6px;
    }
    .sgs-chip-btn {
      padding: 2px 7px;
      border-radius: 6px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      color: var(--text);
      font-size: 11px;
      font-weight: 600;
      cursor: pointer;
      transition: background 0.15s, border-color 0.15s;
    }
    .sgs-chip-btn:hover {
      background: var(--accent-soft);
      border-color: var(--accent);
    }
    .sgs-textarea {
      width: 100%;
      min-height: 112px;
      resize: vertical;
      padding: 10px 12px;
      border-radius: 11px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      color: var(--text);
      font-family: inherit;
      font-size: 13.5px;
      line-height: 1.45;
      outline: none;
      transition: border-color 0.15s, box-shadow 0.15s;
    }
    .sgs-textarea:focus {
      border-color: var(--accent);
      box-shadow: 0 0 0 3px var(--accent-soft);
    }
    .sgs-textarea::placeholder {
      color: var(--text-muted);
      opacity: 0.8;
    }
    .sgs-help {
      margin-top: 6px;
      font-size: 12px;
      color: var(--text-muted);
      line-height: 1.4;
    }

    /* Кнопки запуска и отмены */
    .sgs-actions {
      display: flex;
      gap: 8px;
      align-items: center;
    }
    .sgs-primary-btn {
      flex: 1;
      padding: 11px 16px;
      border-radius: 11px;
      border: 0;
      background: linear-gradient(135deg, var(--accent), var(--accent-2));
      color: #fff;
      font-size: 14px;
      font-weight: 700;
      cursor: pointer;
      box-shadow: 0 8px 20px rgba(99, 102, 241, 0.34);
      transition: filter 0.15s, transform 0.1s, opacity 0.15s, box-shadow 0.2s;
    }
    .sgs-primary-btn:hover:not(:disabled) { filter: brightness(1.08); }
    .sgs-primary-btn:active:not(:disabled) { transform: scale(0.99); }
    .sgs-primary-btn:disabled {
      opacity: 0.55;
      cursor: not-allowed;
    }
    .sgs-primary-btn.pulse {
      box-shadow: 0 0 0 4px rgba(99, 102, 241, 0.45), 0 8px 24px rgba(99, 102, 241, 0.5);
    }

    .sgs-stop-btn {
      display: none;
      padding: 11px 14px;
      border-radius: 11px;
      border: 1px solid rgba(239, 68, 68, 0.45);
      background: var(--danger-soft);
      color: var(--danger);
      font-size: 13.5px;
      font-weight: 700;
      cursor: pointer;
      transition: background 0.15s, color 0.15s;
    }
    .sgs-stop-btn.show { display: inline-flex; align-items: center; }
    .sgs-stop-btn:hover {
      background: var(--danger);
      color: #fff;
    }

    /* Статус и прогресс-бар */
    .sgs-status-box {
      display: none;
      padding: 10px 12px;
      border-radius: 11px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      font-size: 12.5px;
      color: var(--text);
      word-break: break-word;
    }
    .sgs-status-box.show { display: block; }
    .sgs-status-box.error {
      border-color: rgba(239, 68, 68, 0.45);
      background: var(--danger-soft);
      color: var(--danger);
    }
    .sgs-progress-track {
      display: none;
      height: 6px;
      border-radius: 999px;
      background: var(--surface);
      overflow: hidden;
      margin-top: 8px;
    }
    .sgs-progress-track.show { display: block; }
    .sgs-progress-fill {
      height: 100%;
      width: 0%;
      border-radius: 999px;
      background: linear-gradient(90deg, var(--accent), var(--accent-2));
      transition: width 0.25s ease;
    }

    /* Правая колонка — галерея */
    .sgs-main {
      padding: 18px 22px 28px;
      overflow-y: auto;
      overflow-anchor: none;
      display: flex;
      flex-direction: column;
      gap: 16px;
      min-width: 0;
    }
    .sgs-gallery-head {
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 12px;
      flex-wrap: wrap;
    }
    .sgs-gal-tabs {
      display: inline-flex;
      align-items: center;
      gap: 6px;
      padding: 4px;
      border-radius: 11px;
      background: var(--surface);
      border: 1px solid var(--border);
    }
    .sgs-gal-tab {
      display: inline-flex;
      align-items: center;
      gap: 7px;
      padding: 6px 12px;
      border-radius: 8px;
      border: 0;
      background: transparent;
      color: var(--text-muted);
      font-size: 13.5px;
      font-weight: 700;
      cursor: pointer;
      transition: background 0.15s, color 0.15s;
    }
    .sgs-gal-tab:hover { color: var(--text); }
    .sgs-gal-tab.active {
      background: var(--accent-soft);
      color: var(--text);
    }
    .sgs-count-badge {
      padding: 1px 7px;
      border-radius: 999px;
      background: var(--surface-2);
      border: 1px solid var(--border);
      font-size: 11.5px;
      font-weight: 600;
      color: var(--text-muted);
    }
    .sgs-gal-tab.active .sgs-count-badge {
      border-color: rgba(99, 102, 241, 0.35);
      color: var(--text);
    }

    .sgs-empty {
      flex: 1;
      min-height: 280px;
      border-radius: 16px;
      border: 1.5px dashed var(--border);
      background: var(--surface);
      display: flex;
      flex-direction: column;
      align-items: center;
      justify-content: center;
      text-align: center;
      padding: 28px;
      gap: 8px;
      color: var(--text-muted);
    }
    .sgs-empty-icon {
      font-size: 36px;
      margin-bottom: 4px;
    }

    .sgs-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(260px, 1fr));
      gap: 16px;
      align-items: start;
    }
    .sgs-card {
      border-radius: 14px;
      border: 1px solid var(--border);
      background: var(--surface);
      overflow: hidden;
      box-shadow: var(--shadow);
      display: flex;
      flex-direction: column;
    }
    .sgs-card video {
      width: 100%;
      max-height: 360px;
      background: #000;
      display: block;
    }
    .sgs-card-body {
      padding: 12px;
      display: flex;
      flex-direction: column;
      gap: 9px;
    }
    .sgs-card-tags {
      display: flex;
      flex-wrap: wrap;
      gap: 5px;
    }
    .sgs-tag {
      padding: 2px 7px;
      border-radius: 6px;
      background: var(--surface-2);
      border: 1px solid var(--border);
      font-size: 11px;
      font-weight: 600;
      color: var(--text-muted);
    }
    .sgs-tag.trash-timer {
      background: var(--danger-soft);
      border-color: rgba(239, 68, 68, 0.32);
      color: var(--danger);
    }
    .sgs-card-prompt {
      font-size: 12.5px;
      color: var(--text-muted);
      display: -webkit-box;
      -webkit-line-clamp: 2;
      -webkit-box-orient: vertical;
      overflow: hidden;
    }
    .sgs-card-actions {
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 6px;
    }
    .sgs-card-btn {
      padding: 7px 8px;
      border-radius: 8px;
      border: 1px solid var(--border);
      background: var(--surface-2);
      color: var(--text);
      font-size: 12px;
      font-weight: 600;
      cursor: pointer;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
      transition: background 0.15s, border-color 0.15s, color 0.15s;
    }
    .sgs-card-btn:hover { background: var(--surface-hover); border-color: var(--border-strong); }
    .sgs-card-btn.primary {
      background: var(--accent-soft);
      border-color: rgba(99, 102, 241, 0.35);
      color: var(--text);
    }
    .sgs-card-btn.repeat {
      background: rgba(139, 92, 246, 0.14);
      border-color: rgba(139, 92, 246, 0.38);
      color: var(--text);
    }
    .sgs-card-btn.repeat:hover {
      background: rgba(139, 92, 246, 0.24);
      border-color: var(--accent-2);
    }
    .sgs-card-btn.restore {
      background: var(--success-soft);
      border-color: rgba(34, 197, 94, 0.38);
      color: var(--success);
    }
    .sgs-card-btn.restore:hover {
      background: rgba(34, 197, 94, 0.24);
      border-color: var(--success);
    }
    .sgs-card-btn.danger:hover {
      background: var(--danger-soft);
      border-color: rgba(239, 68, 68, 0.4);
      color: var(--danger);
    }

    /* Плавающая кнопка разворачивания */
    #sgs-fab {
      position: fixed;
      bottom: 18px;
      right: 18px;
      z-index: 999999;
      padding: 10px 16px;
      border-radius: 999px;
      border: 1px solid rgba(255, 255, 255, 0.16);
      background: linear-gradient(135deg, #6366f1, #8b5cf6);
      color: #fff;
      font: 600 13px/1 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
      cursor: pointer;
      box-shadow: 0 10px 28px rgba(99, 102, 241, 0.42);
      display: none;
      align-items: center;
      gap: 8px;
      transition: transform 0.15s, filter 0.15s;
    }
    #sgs-fab:hover { filter: brightness(1.08); transform: translateY(-1px); }
    #sgs-fab.show { display: inline-flex; }
  `;
  document.head.appendChild(style);

  // ---------- Разметка интерфейса ----------
  const root = document.createElement('div');
  root.id = 'sgs-root';
  root.dataset.theme = currentTheme;

  root.innerHTML = `
    <header class="sgs-header">
      <div class="sgs-brand">
        <div class="sgs-logo">🎬</div>
        <span>Grok Video Studio</span>
      </div>
      <div class="sgs-header-right">
        <div class="sgs-auth-pill">
          <span id="sgs-dot" class="sgs-dot"></span>
          <span id="sgs-auth">Проверка сессии...</span>
        </div>
        <button id="sgs-theme" class="sgs-icon-btn" type="button" title="Сменить тему">☀️</button>
        <button id="sgs-hide" class="sgs-icon-btn" type="button">Показать Grok</button>
      </div>
    </header>

    <div class="sgs-body">
      <aside class="sgs-sidebar" id="sgs-sidebar">
        <!-- Режим -->
        <div>
          <div class="sgs-section-label"><span>Режим генерации</span></div>
          <div class="sgs-tabs" id="sgs-modes">
            <button type="button" class="sgs-tab" data-mode="first">Первый кадр</button>
            <button type="button" class="sgs-tab" data-mode="ref">Референс (база + реф)</button>
          </div>
        </div>

        <!-- Картинки -->
        <div id="sgs-img-section">
          <div class="sgs-section-label">
            <span id="sgs-img-heading">Первый кадр</span>
            <span style="font-weight:400;text-transform:none;letter-spacing:0;">Клик, Drag & Drop или Ctrl+V</span>
          </div>
          <div class="sgs-drop-grid" id="sgs-drop-grid">
            <div class="sgs-dropzone" id="sgs-drop-1" data-slot="first">
              <input id="sgs-file-1" type="file" accept="image/*">
              <div class="sgs-drop-empty">
                <div class="sgs-drop-icon">🖼️</div>
                <div class="sgs-drop-title" id="sgs-drop-1-title">Первый кадр</div>
                <div class="sgs-drop-sub">Нажмите или перетащите</div>
              </div>
              <div class="sgs-preview-wrap">
                <img class="sgs-preview-img" id="sgs-prev-1" alt="">
                <span class="sgs-preview-tag" id="sgs-tag-1">Первый кадр</span>
                <button type="button" class="sgs-clear-img" data-clear="first" title="Удалить">×</button>
                <div class="sgs-preview-bar"><span id="sgs-meta-1"></span></div>
              </div>
            </div>

            <button type="button" id="sgs-swap" class="sgs-swap-btn" title="Поменять картинки местами" style="display:none;">⇄</button>

            <div class="sgs-dropzone" id="sgs-drop-2" data-slot="second" style="display:none;">
              <input id="sgs-file-2" type="file" accept="image/*">
              <div class="sgs-drop-empty">
                <div class="sgs-drop-icon">🎞️</div>
                <div class="sgs-drop-title" id="sgs-drop-2-title">Референс (@Image2)</div>
                <div class="sgs-drop-sub">Нажмите или перетащите</div>
              </div>
              <div class="sgs-preview-wrap">
                <img class="sgs-preview-img" id="sgs-prev-2" alt="">
                <span class="sgs-preview-tag" id="sgs-tag-2">@Image2</span>
                <button type="button" class="sgs-clear-img" data-clear="second" title="Удалить">×</button>
                <div class="sgs-preview-bar"><span id="sgs-meta-2"></span></div>
              </div>
            </div>
          </div>
        </div>

        <!-- Качество -->
        <div>
          <div class="sgs-section-label"><span>Качество видео</span></div>
          <div class="sgs-pills" id="sgs-res-pills">
            <button type="button" class="sgs-pill" data-res="480p">480p</button>
            <button type="button" class="sgs-pill" data-res="720p">720p <span class="sgs-badge-hd">HD</span></button>
          </div>
        </div>

        <!-- Длительность -->
        <div>
          <div class="sgs-section-label"><span>Длительность</span></div>
          <div class="sgs-pills" id="sgs-dur-pills">
            <button type="button" class="sgs-pill" data-dur="5">5 с</button>
            <button type="button" class="sgs-pill" data-dur="6">6 с</button>
            <button type="button" class="sgs-pill" data-dur="8">8 с</button>
            <button type="button" class="sgs-pill" data-dur="10">10 с</button>
            <button type="button" class="sgs-pill" data-dur="15">15 с</button>
          </div>
        </div>

        <!-- Формат -->
        <div>
          <div class="sgs-section-label"><span>Соотношение сторон</span></div>
          <div class="sgs-pills" id="sgs-ar-pills">
            <button type="button" class="sgs-pill" data-ar="2:3">2:3</button>
            <button type="button" class="sgs-pill" data-ar="16:9">16:9</button>
            <button type="button" class="sgs-pill" data-ar="1:1">1:1</button>
            <button type="button" class="sgs-pill" data-ar="9:16">9:16</button>
            <button type="button" class="sgs-pill" data-ar="3:2">3:2</button>
          </div>
        </div>

        <!-- Повторы -->
        <div>
          <div class="sgs-section-label"><span>Повторов</span></div>
          <div class="sgs-control-box">
            <span style="font-size:12.5px;color:var(--text-muted);">Количество генераций в серии</span>
            <div class="sgs-stepper">
              <button type="button" class="sgs-step-btn" id="sgs-n-minus">−</button>
              <span id="sgs-n-val" style="min-width:18px;text-align:center;font-weight:700;">1</span>
              <button type="button" class="sgs-step-btn" id="sgs-n-plus">+</button>
            </div>
          </div>
        </div>

        <!-- Промпт -->
        <div>
          <div class="sgs-section-label">
            <span>Промпт</span>
            <div class="sgs-prompt-tools">
              <button type="button" class="sgs-chip-btn" id="sgs-ins-1" style="display:none;">+ @Image1</button>
              <button type="button" class="sgs-chip-btn" id="sgs-ins-2" style="display:none;">+ @Image2</button>
              <span id="sgs-char-count" style="font-weight:400;text-transform:none;letter-spacing:0;">0</span>
            </div>
          </div>
          <textarea id="sgs-p" class="sgs-textarea" placeholder="Опишите движение камеры, действия и атмосферу... (Ctrl+Enter для запуска)"></textarea>
          <div id="sgs-help" class="sgs-help"></div>
        </div>

        <!-- Запуск -->
        <div class="sgs-actions">
          <button id="sgs-g" class="sgs-primary-btn" type="button">✨ Сгенерировать</button>
          <button id="sgs-stop" class="sgs-stop-btn" type="button">Стоп</button>
        </div>

        <!-- Статус и прогресс -->
        <div id="sgs-status-box" class="sgs-status-box">
          <div id="sgs-s"></div>
          <div id="sgs-prog-track" class="sgs-progress-track">
            <div id="sgs-prog-fill" class="sgs-progress-fill"></div>
          </div>
        </div>
      </aside>

      <main class="sgs-main" id="sgs-main">
        <div class="sgs-gallery-head">
          <div class="sgs-gal-tabs">
            <button type="button" id="sgs-tab-results" class="sgs-gal-tab active">
              <span>Результаты (24ч)</span>
              <span id="sgs-gal-count" class="sgs-count-badge">0</span>
            </button>
            <button type="button" id="sgs-tab-trash" class="sgs-gal-tab">
              <span>🗑️ Корзина (1ч)</span>
              <span id="sgs-trash-count" class="sgs-count-badge">0</span>
            </button>
          </div>
          <button id="sgs-clear-all" class="sgs-icon-btn" type="button" style="display:none;">Очистить всё</button>
        </div>

        <div id="sgs-empty" class="sgs-empty">
          <div id="sgs-empty-icon" class="sgs-empty-icon">🎥</div>
          <div id="sgs-empty-title" style="font-weight:600;color:var(--text);font-size:15px;">Здесь появятся ваши видео</div>
          <div id="sgs-empty-sub" style="max-width:360px;font-size:13px;">
            Выберите режим, загрузите изображение, укажите настройки и нажмите «Сгенерировать».
          </div>
        </div>

        <div id="sgs-gal" class="sgs-grid"></div>
      </main>
    </div>
  `;

  const fab = document.createElement('button');
  fab.id = 'sgs-fab';
  fab.type = 'button';
  fab.textContent = '🎬 Video Studio';

  document.body.appendChild(root);
  document.body.appendChild(fab);

  const $ = (id) => root.querySelector('#' + id);
  let repeatCount = 1;

  // ---------- Обновление UI ----------
  function setStatus(text, { isError = false, progress = null } = {}) {
    const box = $('sgs-status-box');
    const txt = $('sgs-s');
    const track = $('sgs-prog-track');
    const fill = $('sgs-prog-fill');

    if (!text) {
      box.classList.remove('show', 'error');
      track.classList.remove('show');
      fab.textContent = '🎬 Video Studio';
      return;
    }

    box.classList.add('show');
    box.classList.toggle('error', isError);
    txt.textContent = text;

    if (typeof progress === 'number') {
      track.classList.add('show');
      fill.style.width = `${Math.min(100, Math.max(0, progress))}%`;
      fab.textContent = `🎬 ${Math.round(progress)}%`;
    } else {
      track.classList.remove('show');
      fab.textContent = busy ? '🎬 Генерация...' : '🎬 Video Studio';
    }
  }

  function updateThemeUI() {
    root.dataset.theme = currentTheme;
    $('sgs-theme').textContent = currentTheme === 'dark' ? '☀️' : '🌙';
  }

  function updatePills() {
    root.querySelectorAll('#sgs-res-pills .sgs-pill').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.res === currentRes);
    });
    root.querySelectorAll('#sgs-dur-pills .sgs-pill').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.dur === currentDur);
    });
    root.querySelectorAll('#sgs-ar-pills .sgs-pill').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.ar === currentAr);
    });
  }

  function syncPromptPrefixForMode(mode) {
    const ta = $('sgs-p');
    if (!ta) return;

    if (mode === 'ref') {
      if (!hasRefPrefix(ta.value)) {
        const trimmed = ta.value.trim();
        ta.value = trimmed ? `${REF_PROMPT_PREFIX}\n${trimmed}` : `${REF_PROMPT_PREFIX}\n`;
      }
    } else if (ta.value.startsWith(REF_PROMPT_PREFIX)) {
      ta.value = ta.value.slice(REF_PROMPT_PREFIX.length).replace(/^\r?\n/, '');
    }

    $('sgs-char-count').textContent = String(ta.value.length);
  }

  function updateModeUI() {
    root.querySelectorAll('#sgs-modes .sgs-tab').forEach((tab) => {
      tab.classList.toggle('active', tab.dataset.mode === currentMode);
    });

    const grid = $('sgs-drop-grid');
    const drop2 = $('sgs-drop-2');
    const swapBtn = $('sgs-swap');
    const ins1 = $('sgs-ins-1');
    const ins2 = $('sgs-ins-2');

    if (currentMode === 'first') {
      grid.classList.remove('dual');
      drop2.style.display = 'none';
      swapBtn.style.display = 'none';
      ins1.style.display = 'none';
      ins2.style.display = 'none';
      $('sgs-img-heading').textContent = 'Первый кадр';
      $('sgs-drop-1-title').textContent = 'Базовая картинка';
      $('sgs-tag-1').textContent = '1-й кадр';
      $('sgs-help').textContent = 'Первый кадр: видео начинается с базовой картинки и развивается по промпту.';
    } else {
      grid.classList.add('dual');
      drop2.style.display = '';
      swapBtn.style.display = 'grid';
      ins1.style.display = '';
      ins2.style.display = '';
      $('sgs-img-heading').textContent = 'База и референс';
      $('sgs-drop-1-title').textContent = 'База (@Image1)';
      $('sgs-tag-1').textContent = '@Image1';
      $('sgs-drop-2-title').textContent = 'Референс (@Image2)';
      $('sgs-tag-2').textContent = '@Image2';
      $('sgs-help').textContent = 'Референс: @Image1 (первый кадр) и @Image2 (последний кадр) автоматически добавляются в начало промпта.';
    }
  }

  function renderSlot(slotName) {
    const idx = slotName === 'first' ? '1' : '2';
    const zone = $(`sgs-drop-${idx}`);
    const img = $(`sgs-prev-${idx}`);
    const meta = $(`sgs-meta-${idx}`);
    const data = slots[slotName];

    if (data.file && data.url) {
      zone.classList.add('has-file');
      img.src = data.url;
      meta.textContent = `${data.file.name || 'image.png'} · ${formatBytes(data.file.size)}`;
    } else {
      zone.classList.remove('has-file');
      img.removeAttribute('src');
      meta.textContent = '';
    }
  }

  function setSlotFile(slotName, file) {
    if (!file) return;
    if (file.type && !file.type.startsWith('image/')) {
      setStatus('Можно загружать только изображения.', { isError: true });
      return;
    }
    if (slots[slotName].url) URL.revokeObjectURL(slots[slotName].url);
    slots[slotName].file = file;
    slots[slotName].url = URL.createObjectURL(file);
    renderSlot(slotName);
  }

  function clearSlot(slotName) {
    if (slots[slotName].url) URL.revokeObjectURL(slots[slotName].url);
    slots[slotName].file = null;
    slots[slotName].url = null;
    const input = $(slotName === 'first' ? 'sgs-file-1' : 'sgs-file-2');
    if (input) input.value = '';
    renderSlot(slotName);
  }

  // Подставляет в форму все параметры и исходные изображения БЕЗ прокрутки и дёргания меню
  function restoreGenerationParams(params) {
    if (!params) return;

    const sidebar = $('sgs-sidebar');
    const prevScrollTop = sidebar ? sidebar.scrollTop : 0;

    // 1. Режим, качество, длительность и соотношение сторон
    if (['first', 'ref'].includes(params.mode)) currentMode = params.mode;
    if (['480p', '720p'].includes(params.res)) currentRes = params.res;
    if (['5', '6', '8', '10', '15'].includes(String(params.dur))) currentDur = String(params.dur);
    if (['2:3', '16:9', '1:1', '9:16', '3:2'].includes(params.ar)) currentAr = params.ar;

    savePrefs({
      mode: currentMode,
      res: currentRes,
      dur: currentDur,
      ar: currentAr,
    });

    updateModeUI();
    updatePills();

    // 2. Изображения (первый кадр и при необходимости референс)
    if (params.files?.first) {
      setSlotFile('first', params.files.first);
    } else {
      clearSlot('first');
    }

    if (currentMode === 'ref' && params.files?.second) {
      setSlotFile('second', params.files.second);
    } else {
      clearSlot('second');
    }

    // 3. Промпт и счётчик символов (без фокуса, чтобы браузер не прокручивал сайдбар)
    const ta = $('sgs-p');
    const nextPrompt = currentMode === 'ref'
      ? ensureRefPrefixText(params.prompt || '')
      : (params.prompt || '');
    ta.value = nextPrompt;
    $('sgs-char-count').textContent = String(ta.value.length);

    // 4. Подсвечиваем кнопку генерации, сохраняя точное положение скролла меню
    const genBtn = $('sgs-g');
    genBtn.classList.add('pulse');
    setTimeout(() => genBtn.classList.remove('pulse'), 1100);

    if (sidebar) {
      sidebar.scrollTop = prevScrollTop;
      requestAnimationFrame(() => {
        sidebar.scrollTop = prevScrollTop;
      });
    }
  }

  // ---------- Обработчики событий ----------
  $('sgs-theme').onclick = () => {
    currentTheme = currentTheme === 'dark' ? 'light' : 'dark';
    savePrefs({ theme: currentTheme });
    updateThemeUI();
  };

  $('sgs-hide').onclick = () => {
    root.style.display = 'none';
    fab.classList.add('show');
  };

  fab.onclick = () => {
    root.style.display = 'flex';
    fab.classList.remove('show');
  };

  root.querySelectorAll('#sgs-modes .sgs-tab').forEach((tab) => {
    tab.onclick = () => {
      currentMode = tab.dataset.mode;
      savePrefs({ mode: currentMode });
      updateModeUI();
      syncPromptPrefixForMode(currentMode);
    };
  });

  root.querySelectorAll('#sgs-res-pills .sgs-pill').forEach((btn) => {
    btn.onclick = () => {
      currentRes = btn.dataset.res;
      savePrefs({ res: currentRes });
      updatePills();
    };
  });

  root.querySelectorAll('#sgs-dur-pills .sgs-pill').forEach((btn) => {
    btn.onclick = () => {
      currentDur = btn.dataset.dur;
      savePrefs({ dur: currentDur });
      updatePills();
    };
  });

  root.querySelectorAll('#sgs-ar-pills .sgs-pill').forEach((btn) => {
    btn.onclick = () => {
      currentAr = btn.dataset.ar;
      savePrefs({ ar: currentAr });
      updatePills();
    };
  });

  $('sgs-n-minus').onclick = () => {
    repeatCount = Math.max(1, repeatCount - 1);
    $('sgs-n-val').textContent = String(repeatCount);
  };

  $('sgs-n-plus').onclick = () => {
    repeatCount = Math.min(10, repeatCount + 1);
    $('sgs-n-val').textContent = String(repeatCount);
  };

  // Drag & Drop и выбор файлов
  ['first', 'second'].forEach((slotName) => {
    const idx = slotName === 'first' ? '1' : '2';
    const zone = $(`sgs-drop-${idx}`);
    const input = $(`sgs-file-${idx}`);

    zone.addEventListener('click', (e) => {
      if (e.target.closest('.sgs-clear-img')) return;
      input.click();
    });

    input.addEventListener('change', () => {
      if (input.files?.[0]) setSlotFile(slotName, input.files[0]);
    });

    zone.addEventListener('dragover', (e) => {
      e.preventDefault();
      zone.classList.add('dragover');
    });

    zone.addEventListener('dragleave', () => zone.classList.remove('dragover'));

    zone.addEventListener('drop', (e) => {
      e.preventDefault();
      zone.classList.remove('dragover');
      const file = e.dataTransfer?.files?.[0];
      if (file) setSlotFile(slotName, file);
    });
  });

  root.querySelectorAll('.sgs-clear-img').forEach((btn) => {
    btn.onclick = (e) => {
      e.stopPropagation();
      clearSlot(btn.dataset.clear);
    };
  });

  // Поменять кадры местами
  $('sgs-swap').onclick = () => {
    const tmp = { ...slots.first };
    slots.first.file = slots.second.file;
    slots.first.url = slots.second.url;
    slots.second.file = tmp.file;
    slots.second.url = tmp.url;
    renderSlot('first');
    renderSlot('second');
  };

  // Вставка картинки из буфера обмена (Ctrl+V)
  document.addEventListener('paste', (e) => {
    if (root.style.display === 'none') return;
    const items = Array.from(e.clipboardData?.items || []);
    const imgItem = items.find((i) => i.type.startsWith('image/'));
    if (!imgItem) return;
    const file = imgItem.getAsFile();
    if (!file) return;
    if (!slots.first.file || currentMode === 'first') {
      setSlotFile('first', file);
    } else {
      setSlotFile('second', file);
    }
  });

  // Быстрая вставка @Image1 / @Image2
  function insertAtCursor(snippet) {
    const ta = $('sgs-p');
    const start = ta.selectionStart ?? ta.value.length;
    const end = ta.selectionEnd ?? ta.value.length;
    const prefix = start > 0 && !/\s$/.test(ta.value.slice(0, start)) ? ' ' : '';
    const suffix = end < ta.value.length && !/^\s/.test(ta.value.slice(end)) ? ' ' : '';
    ta.value = ta.value.slice(0, start) + prefix + snippet + suffix + ta.value.slice(end);
    const pos = start + prefix.length + snippet.length + suffix.length;
    ta.focus();
    ta.setSelectionRange(pos, pos);
    $('sgs-char-count').textContent = String(ta.value.length);
  }

  $('sgs-ins-1').onclick = () => insertAtCursor('@Image1');
  $('sgs-ins-2').onclick = () => insertAtCursor('@Image2');

  $('sgs-p').addEventListener('input', () => {
    $('sgs-char-count').textContent = String($('sgs-p').value.length);
  });

  $('sgs-p').addEventListener('keydown', (e) => {
    if ((e.ctrlKey || e.metaKey) && e.key === 'Enter' && !busy) {
      e.preventDefault();
      $('sgs-g').click();
    }
  });

  // Переключение вкладок галереи (Результаты / Корзина)
  $('sgs-tab-results').onclick = () => {
    if (activeGalleryTab === 'results') return;
    activeGalleryTab = 'results';
    renderGallery();
  };

  $('sgs-tab-trash').onclick = () => {
    if (activeGalleryTab === 'trash') return;
    activeGalleryTab = 'trash';
    pruneExpiredItems();
    renderGallery();
  };

  // Очистить всё / Очистить корзину
  $('sgs-clear-all').onclick = async () => {
    if (activeGalleryTab === 'results') {
      const now = Date.now();
      const moved = recent.map((item) => ({ ...item, deletedAt: now }));
      trash = [...moved, ...trash];
      recent = [];
      for (const item of moved) await dbPut(item);
      renderGallery();
    } else {
      const toRemove = [...trash];
      trash = [];
      for (const item of toRemove) await dbDelete(item.id);
      renderGallery();
    }
  };

  // Отмена генерации
  $('sgs-stop').onclick = () => {
    if (!busy) return;
    cancelRequested = true;
    setStatus('Останавливаем генерацию...');
    try { if (activeWs && activeWs.readyState < 2) activeWs.close(); } catch {}
  };

  // ---------- Сессия при старте ----------
  getSession()
    .then((s) => {
      const dot = $('sgs-dot');
      if (s) {
        dot.classList.add('ok');
        $('sgs-auth').textContent = s.email ? s.email : 'Авторизован';
      } else {
        dot.classList.add('err');
        $('sgs-auth').textContent = 'Не авторизованы — войдите на grok.com';
      }
    })
    .catch(() => {
      $('sgs-dot').classList.add('err');
      $('sgs-auth').textContent = 'Ошибка проверки сессии';
    });

  // ---------- Скачивание, корзина и галерея ----------
  async function downloadVideo(item, btn) {
    const name = `grok_${item.meta?.res || 'vid'}_${String(item.id).replace(/[^a-zA-Z0-9_-]/g, '')}.mp4`;
    const prev = btn.textContent;
    btn.textContent = 'Загрузка...';
    btn.disabled = true;
    try {
      const res = await fetch(item.url, { credentials: 'include' });
      if (!res.ok) throw new Error(res.status);
      const blobUrl = URL.createObjectURL(await res.blob());
      const a = document.createElement('a');
      a.href = blobUrl;
      a.download = name;
      document.body.appendChild(a);
      a.click();
      a.remove();
      setTimeout(() => URL.revokeObjectURL(blobUrl), 2500);
    } catch {
      window.open(item.url, '_blank', 'noopener,noreferrer');
    } finally {
      btn.textContent = prev;
      btn.disabled = false;
    }
  }

  function updateGalleryChrome() {
    $('sgs-gal-count').textContent = String(recent.length);
    $('sgs-trash-count').textContent = String(trash.length);

    $('sgs-tab-results').classList.toggle('active', activeGalleryTab === 'results');
    $('sgs-tab-trash').classList.toggle('active', activeGalleryTab === 'trash');

    const list = activeGalleryTab === 'results' ? recent : trash;
    const empty = $('sgs-empty');
    const clearAll = $('sgs-clear-all');

    empty.style.display = list.length ? 'none' : 'flex';
    clearAll.style.display = list.length ? '' : 'none';
    clearAll.textContent = activeGalleryTab === 'results' ? 'В корзину всё' : 'Очистить корзину';

    if (activeGalleryTab === 'results') {
      $('sgs-empty-icon').textContent = '🎥';
      $('sgs-empty-title').textContent = 'Здесь появятся ваши видео';
      $('sgs-empty-sub').textContent =
        'Выберите режим, загрузите изображение, укажите настройки и нажмите «Сгенерировать». Все ролики сохраняются на 24 часа.';
    } else {
      $('sgs-empty-icon').textContent = '🗑️';
      $('sgs-empty-title').textContent = 'Корзина пуста';
      $('sgs-empty-sub').textContent =
        'Удалённые видео попадают сюда и хранятся 1 час, после чего удаляются автоматически.';
    }
  }

  function removeCardInPlace(card) {
    const mainEl = $('sgs-main');
    const prevScroll = mainEl ? mainEl.scrollTop : 0;
    if (card && card.parentNode) card.remove();
    updateGalleryChrome();
    if (mainEl) {
      mainEl.scrollTop = prevScroll;
      requestAnimationFrame(() => {
        mainEl.scrollTop = prevScroll;
      });
    }
  }

  function createVideoCard(item, { isTrash = false } = {}) {
    const card = document.createElement('article');
    card.className = 'sgs-card';
    card.dataset.id = item.id;

    const vid = document.createElement('video');
    vid.controls = true;
    vid.playsInline = true;
    vid.loop = true;
    vid.src = item.url;

    const body = document.createElement('div');
    body.className = 'sgs-card-body';

    const tags = document.createElement('div');
    tags.className = 'sgs-card-tags';
    [item.meta?.mode, item.meta?.res, item.meta?.dur, item.meta?.ar]
      .filter(Boolean)
      .forEach((t) => {
        const span = document.createElement('span');
        span.className = 'sgs-tag';
        span.textContent = t;
        tags.appendChild(span);
      });

    if (isTrash && item.deletedAt) {
      const timerSpan = document.createElement('span');
      timerSpan.className = 'sgs-tag trash-timer';
      timerSpan.dataset.trashTimer = item.id;
      timerSpan.textContent = `⏳ ${formatRemainingTrash(item.deletedAt)}`;
      tags.appendChild(timerSpan);
    }

    const promptEl = document.createElement('div');
    promptEl.className = 'sgs-card-prompt';
    promptEl.textContent = item.prompt;
    promptEl.title = item.prompt;

    const actions = document.createElement('div');
    actions.className = 'sgs-card-actions';

    if (!isTrash) {
      const dlBtn = document.createElement('button');
      dlBtn.type = 'button';
      dlBtn.className = 'sgs-card-btn primary';
      dlBtn.textContent = '⬇ Скачать';
      dlBtn.onclick = () => downloadVideo(item, dlBtn);

      const repeatBtn = document.createElement('button');
      repeatBtn.type = 'button';
      repeatBtn.className = 'sgs-card-btn repeat';
      repeatBtn.textContent = '🔁 Повторить';
      repeatBtn.title = 'Подставить эти изображения, промпт и настройки для повторной генерации';
      repeatBtn.onclick = () => {
        restoreGenerationParams(item.params);
        repeatBtn.textContent = '✓ Подставлено';
        setTimeout(() => { repeatBtn.textContent = '🔁 Повторить'; }, 1400);
      };

      const copyBtn = document.createElement('button');
      copyBtn.type = 'button';
      copyBtn.className = 'sgs-card-btn';
      copyBtn.textContent = '📋 Промпт';
      copyBtn.onclick = async () => {
        try {
          await navigator.clipboard.writeText(item.prompt);
          copyBtn.textContent = '✓ Скопировано';
          setTimeout(() => { copyBtn.textContent = '📋 Промпт'; }, 1400);
        } catch {}
      };

      const rmBtn = document.createElement('button');
      rmBtn.type = 'button';
      rmBtn.className = 'sgs-card-btn danger';
      rmBtn.textContent = 'Удалить';
      rmBtn.title = 'Переместить в корзину (хранится 1 час)';
      rmBtn.onclick = () => {
        recent = recent.filter((x) => x.id !== item.id);
        const trashedItem = { ...item, deletedAt: Date.now() };
        trash = [trashedItem, ...trash];
        dbPut(trashedItem);
        // Удаляем только эту карточку без перерисовки остальных и без скачка скролла
        removeCardInPlace(card);
      };

      actions.append(dlBtn, repeatBtn, copyBtn, rmBtn);
    } else {
      const restoreBtn = document.createElement('button');
      restoreBtn.type = 'button';
      restoreBtn.className = 'sgs-card-btn restore';
      restoreBtn.textContent = '↩ Восстановить';
      restoreBtn.onclick = () => {
        trash = trash.filter((x) => x.id !== item.id);
        const restoredItem = { ...item, deletedAt: null };
        recent = [restoredItem, ...recent].sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
        dbPut(restoredItem);
        removeCardInPlace(card);
      };

      const dlBtn = document.createElement('button');
      dlBtn.type = 'button';
      dlBtn.className = 'sgs-card-btn primary';
      dlBtn.textContent = '⬇ Скачать';
      dlBtn.onclick = () => downloadVideo(item, dlBtn);

      const copyBtn = document.createElement('button');
      copyBtn.type = 'button';
      copyBtn.className = 'sgs-card-btn';
      copyBtn.textContent = '📋 Промпт';
      copyBtn.onclick = async () => {
        try {
          await navigator.clipboard.writeText(item.prompt);
          copyBtn.textContent = '✓ Скопировано';
          setTimeout(() => { copyBtn.textContent = '📋 Промпт'; }, 1400);
        } catch {}
      };

      const permRmBtn = document.createElement('button');
      permRmBtn.type = 'button';
      permRmBtn.className = 'sgs-card-btn danger';
      permRmBtn.textContent = 'Навсегда';
      permRmBtn.title = 'Удалить окончательно';
      permRmBtn.onclick = () => {
        trash = trash.filter((x) => x.id !== item.id);
        dbDelete(item.id);
        removeCardInPlace(card);
      };

      actions.append(restoreBtn, dlBtn, copyBtn, permRmBtn);
    }

    body.append(tags, promptEl, actions);
    card.append(vid, body);
    return card;
  }

  function renderGallery() {
    const gal = $('sgs-gal');
    const list = activeGalleryTab === 'results' ? recent : trash;
    const isTrash = activeGalleryTab === 'trash';

    updateGalleryChrome();
    gal.innerHTML = '';

    for (const item of list) {
      gal.appendChild(createVideoCard(item, { isTrash }));
    }
  }

  async function addGeneratedVideo(item) {
    recent = [item, ...recent];
    await dbPut(item);

    // Если превышен общий лимит, удаляем самые старые
    while (recent.length > MAX_RECENT) {
      const removed = recent.pop();
      if (removed) {
        await dbDelete(removed.id);
        const oldCard = $('sgs-gal')?.querySelector(`.sgs-card[data-id="${CSS.escape(removed.id)}"]`);
        if (oldCard) oldCard.remove();
      }
    }

    if (activeGalleryTab === 'results') {
      const gal = $('sgs-gal');
      gal.prepend(createVideoCard(item, { isTrash: false }));
    }
    updateGalleryChrome();
  }

  async function pruneExpiredItems() {
    const now = Date.now();
    const expiredRecent = recent.filter((x) => now - (x.createdAt || now) >= DAY_TTL_MS);
    const expiredTrash = trash.filter((x) => now - (x.deletedAt || now) >= TRASH_TTL_MS);

    if (expiredRecent.length) {
      const ids = new Set(expiredRecent.map((x) => x.id));
      recent = recent.filter((x) => !ids.has(x.id));
      for (const item of expiredRecent) {
        await dbDelete(item.id);
        if (activeGalleryTab === 'results') {
          const card = $('sgs-gal')?.querySelector(`.sgs-card[data-id="${CSS.escape(item.id)}"]`);
          if (card) removeCardInPlace(card);
        }
      }
    }

    if (expiredTrash.length) {
      const ids = new Set(expiredTrash.map((x) => x.id));
      trash = trash.filter((x) => !ids.has(x.id));
      for (const item of expiredTrash) {
        await dbDelete(item.id);
        if (activeGalleryTab === 'trash') {
          const card = $('sgs-gal')?.querySelector(`.sgs-card[data-id="${CSS.escape(item.id)}"]`);
          if (card) removeCardInPlace(card);
        }
      }
    }

    // Обновляем отображение оставшегося времени в корзине
    if (activeGalleryTab === 'trash') {
      for (const item of trash) {
        const el = $('sgs-gal')?.querySelector(`[data-trash-timer="${CSS.escape(item.id)}"]`);
        if (el) el.textContent = `⏳ ${formatRemainingTrash(item.deletedAt)}`;
      }
    }

    if (expiredRecent.length || expiredTrash.length) {
      updateGalleryChrome();
    }
  }

  async function restorePersistedVideos() {
    const all = await dbGetAll();
    const now = Date.now();
    const nextRecent = [];
    const nextTrash = [];
    const toDelete = [];

    for (const item of all) {
      if (item.deletedAt) {
        if (now - item.deletedAt >= TRASH_TTL_MS) {
          toDelete.push(item.id);
        } else {
          nextTrash.push(item);
        }
      } else {
        if (now - (item.createdAt || now) >= DAY_TTL_MS) {
          toDelete.push(item.id);
        } else {
          nextRecent.push(item);
        }
      }
    }

    nextRecent.sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
    nextTrash.sort((a, b) => (b.deletedAt || 0) - (a.deletedAt || 0));

    recent = nextRecent.slice(0, MAX_RECENT);
    trash = nextTrash;

    for (const id of toDelete) await dbDelete(id);
    renderGallery();
  }

  // Периодически проверяем срок хранения (1 час для корзины, 24 часа для видео)
  setInterval(() => {
    pruneExpiredItems();
  }, 30000);

  // ---------- Запуск генерации ----------
  $('sgs-g').onclick = async () => {
    if (busy) return;

    // Фиксируем текущие параметры на момент старта, чтобы они точно сохранились в истории
    const genMode = currentMode;
    const isRef = genMode === 'ref';
    const genRes = currentRes;
    const genDur = Number(currentDur);
    const genAr = currentAr;
    const genRepeatCount = repeatCount;
    const f1 = slots.first.file;
    const f2 = isRef ? slots.second.file : null;

    let prompt = $('sgs-p').value.trim();
    if (isRef) {
      prompt = ensureRefPrefixText(prompt);
      if ($('sgs-p').value.trim() !== prompt) {
        $('sgs-p').value = prompt;
        $('sgs-char-count').textContent = String(prompt.length);
      }
    }

    if (!f1) {
      setStatus('Загрузите базовую картинку.', { isError: true });
      return;
    }
    if (isRef && !f2) {
      setStatus('В режиме «Референс» загрузите вторую картинку.', { isError: true });
      return;
    }
    if (!prompt) {
      setStatus('Введите текстовый промпт для видео.', { isError: true });
      return;
    }

    busy = true;
    cancelRequested = false;
    $('sgs-g').disabled = true;
    $('sgs-stop').classList.add('show');

    try {
      const uid = cachedUid || (await getSession())?.userId;
      if (!uid) throw new Error('Не авторизованы на grok.com.');

      setStatus('Загрузка базовой картинки...', { progress: 5 });
      const ids = [await uploadImage(f1, isRef)];

      if (isRef) {
        setStatus('Загрузка референса...', { progress: 12 });
        ids.push(await uploadImage(f2, true));
      }

      // Повторы идут строго по очереди, не параллельно
      let ok = 0;
      for (let i = 1; i <= genRepeatCount; i++) {
        if (cancelRequested) break;
        const tag = genRepeatCount > 1 ? `[${i}/${genRepeatCount}] ` : '';
        try {
          setStatus(`${tag}Подключение к Grok (${genRes})...`, { progress: 15 });
          const item = await generateVideo({
            userId: uid,
            isRef,
            ids,
            prompt,
            duration: genDur,
            resolutionName: genRes,
            aspectRatio: genAr,
            sourceFiles: { first: f1, second: f2 },
            onProgress: (p) => setStatus(`${tag}Генерация ${genRes} (${Math.round(p)}%)...`, { progress: p }),
          });
          await addGeneratedVideo(item);
          ok++;
        } catch (e) {
          setStatus(`${tag}Ошибка: ${e.message}`, { isError: true });
          if (cancelRequested || /429|лимит/i.test(e.message)) break;
          await sleep(1500);
        }
      }

      if (cancelRequested) {
        setStatus(ok ? `Остановлено. Успело сгенерироваться: ${ok} из ${genRepeatCount}.` : 'Генерация остановлена.');
      } else if (ok) {
        setStatus(`Готово: ${ok} из ${genRepeatCount}.`, { progress: 100 });
      }
    } catch (e) {
      setStatus(`Ошибка: ${e.message}`, { isError: true });
    } finally {
      busy = false;
      cancelRequested = false;
      $('sgs-g').disabled = false;
      $('sgs-stop').classList.remove('show');
    }
  };

  // Первичная инициализация UI и загрузка сохранённой истории
  updateThemeUI();
  updatePills();
  updateModeUI();
  syncPromptPrefixForMode(currentMode);
  await restorePersistedVideos();
})();
