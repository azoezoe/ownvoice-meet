// The captions window (core): what others say, in English with the Chinese meaning under it.
// It also opens the optional windows and owns the global shortcut for the reply window.

import { getVersion } from '@tauri-apps/api/app';
import { invoke } from '@tauri-apps/api/core';
import { listen } from '@tauri-apps/api/event';
import { WebviewWindow } from '@tauri-apps/api/webviewWindow';
import { isRegistered, register, unregister } from '@tauri-apps/plugin-global-shortcut';
import { FollowBottom } from '../shared/follow.ts';
import { captionLines, DEFAULT_LANGUAGES } from '../shared/caption-languages.ts';
import { adaptPlatformText } from '../shared/platform.ts';
import { newerRelease } from '../settings/version.ts';
import type { Automation, Segment, SegmentInfo, Session, Settings, Views } from '../shared/types.ts';
import { setView, viewControls } from '../shared/view.ts';
import { openWindow, toggleWindow, type OptionalWindow } from '../shared/windows.ts';

const REPLY_SHORTCUT = 'CommandOrControl+Shift+Space';
const MAX_ROWS = 500;
adaptPlatformText();

const list = document.querySelector<HTMLElement>('#captions')!;
const status = document.querySelector<HTMLElement>('#status')!;
const listenBtn = document.querySelector<HTMLButtonElement>('#listen')!;
const follow = new FollowBottom(list);
const rows = new Map<number, HTMLElement>();
const segments = new Map<number, Segment>();
let displayLanguages: string[] = [...DEFAULT_LANGUAGES];
let spokenLanguage = 'en-US';

function showStatus(message: string): void {
  status.textContent = message;
  document.querySelector<HTMLElement>('#status-panel')!.hidden = !message;
  document.querySelector<HTMLButtonElement>('#status-settings')!.hidden = !/設定|API key|金鑰|翻譯未完成/.test(message);
}

function applySettings(s: Settings): void {
  displayLanguages = s.display_languages;
  spokenLanguage = s.stt_language;
  const names: Record<string, string> = { ja: '日', en: '英', zh: '中' };
  document.querySelector('#languages')!.textContent = displayLanguages.map((c) => names[c] ?? c).join('・');
  for (const seg of segments.values()) render(seg);
}
void listen<Settings>('settings-changed', (e) => applySettings(e.payload));
for (const id of ['languages', 'status-settings']) {
  document.querySelector(`#${id}`)!.addEventListener('click', () => void openWindow('settings'));
}

function render(seg: Segment): void {
  segments.set(seg.id, seg);
  let row = rows.get(seg.id);
  if (!row) {
    list.querySelector('.empty')?.remove();
    row = document.createElement('div');
    list.append(row);
    rows.set(seg.id, row);
    if (rows.size > MAX_ROWS) {
      const [oldest] = rows.keys();
      if (oldest !== undefined) {
        rows.get(oldest)?.remove();
        rows.delete(oldest);
        segments.delete(oldest);
      }
    }
  }
  row.className = seg.final ? 'seg' : 'seg interim';
  row.replaceChildren();
  for (const line of captionLines(seg, displayLanguages, spokenLanguage)) {
    const div = document.createElement('div');
    div.className = `caption-language lang-${line.code}${line.pending ? ' pending' : ''}`;
    div.lang = line.code === 'zh' ? 'zh-Hant' : line.code;
    const label = document.createElement('span');
    label.className = 'language-label';
    label.textContent = line.label;
    const text = document.createElement('span');
    text.textContent = line.text || '翻譯中…';
    div.append(label, text);
    row.append(div);
  }
  follow.settle();
}

function setListening(on: boolean): void {
  listenBtn.setAttribute('aria-pressed', String(on));
  listenBtn.textContent = on ? '■ 停止' : '▶ 聆聽';
  if (!on) document.querySelector<HTMLElement>('#level')!.textContent = '';
}

/** Keep a toggle button in step with its window, including when the user closes the window. */
async function track(name: OptionalWindow, btn: HTMLButtonElement): Promise<void> {
  const w = await WebviewWindow.getByLabel(name);
  btn.setAttribute('aria-pressed', String(w !== null));
  void w?.once('tauri://destroyed', () => btn.setAttribute('aria-pressed', 'false'));
}

for (const name of ['reply', 'script', 'settings'] as const) {
  const btn = document.querySelector<HTMLButtonElement>(`#${name}`)!;
  btn.addEventListener('click', async () => {
    await toggleWindow(name);
    await track(name, btn);
  });
}

listenBtn.addEventListener('click', async () => {
  const on = listenBtn.getAttribute('aria-pressed') !== 'true';
  listenBtn.disabled = true;
  try {
    setListening(await invoke<boolean>('set_listening', { on }));
  } catch (e) {
    showStatus(String(e));
  } finally {
    listenBtn.disabled = false;
  }
});
document.querySelector('#demo')!.addEventListener('click', () => void invoke('start_demo'));
document.querySelector('#clear')!.addEventListener('click', () => void invoke('clear_captions'));

// Text size, background opacity and translation only (stored in settings).
await viewControls('captions', document.querySelector('#view')!, () => follow.settle());

// Click-through: on from here; off from the tray or the shortcut, since this window no longer
// gets the mouse.
const throughBtn = document.querySelector<HTMLButtonElement>('#through')!;
const throughNote = document.querySelector<HTMLElement>('#through-note')!;
const showThrough = (on: boolean): void => {
  throughBtn.setAttribute('aria-pressed', String(on));
  throughNote.classList.toggle('on', on);
};
throughBtn.addEventListener('click', () => void invoke('set_click_through', { on: true }));
void listen<boolean>('click-through', (e) => showThrough(e.payload));
showThrough(await invoke<boolean>('click_through'));

void listen<Segment>('caption', (e) => render(e.payload));
void listen('captions-clear', () => {
  rows.clear();
  segments.clear();
  const empty = document.createElement('div');
  empty.className = 'empty';
  empty.textContent = '按「聆聽」開始擷取系統音訊，或按 Demo 看示範。';
  list.replaceChildren(empty);
});
// A live hypothesis that ended with no final text.
void listen<number>('caption-remove', (e) => {
  rows.get(e.payload)?.remove();
  rows.delete(e.payload);
  segments.delete(e.payload);
});
// Level meter: five bars over the loudness of the last 100 ms of system audio.
const level = document.querySelector<HTMLElement>('#level')!;
void listen<number>('level', (e) => {
  const bars = Math.min(5, Math.round(Math.sqrt(e.payload) * 12));
  level.textContent = '▮'.repeat(bars) + '▯'.repeat(5 - bars);
});
void listen<string>('status', (e) => showStatus(e.payload));
void listen<boolean>('listening', (e) => setListening(e.payload));

// ---------- segments of a saved session (archive.rs) ----------
// "新段落" (or Ctrl+Shift+F9, registered on the Rust side) starts the next segment: a new recording
// file and transcript section, named from the agenda in Settings. Click the name to rename it.
const segBtn = document.querySelector<HTMLButtonElement>('#segment')!;
const segName = document.querySelector<HTMLButtonElement>('#seg-name')!;
const segEdit = document.querySelector<HTMLInputElement>('#seg-edit')!;
let currentSeg: SegmentInfo | null = null;

const pad2 = (n: number) => String(n).padStart(2, '0');

function showSegment(seg: SegmentInfo | null): void {
  currentSeg = seg;
  segBtn.hidden = segName.hidden = !seg;
  segEdit.hidden = true;
  if (!seg) return;
  segName.textContent = `${seg.recording ? '● ' : ''}${pad2(seg.index)} · ${seg.name}`;
  segName.classList.toggle('rec', seg.recording);
  segName.title = `${seg.recording ? '錄音中。' : ''}點一下改名。存在 ${seg.dir}`;
}

void listen<SegmentInfo | null>('segment', (e) => {
  const seg = e.payload;
  if (seg && currentSeg && seg.index > currentSeg.index) {
    list.querySelector('.empty')?.remove();
    const d = document.createElement('div');
    d.className = 'divider';
    d.textContent = `── ${pad2(seg.index)} · ${seg.name} ──`;
    list.append(d);
  }
  showSegment(seg);
});

segBtn.addEventListener('click', () => {
  invoke<SegmentInfo>('next_segment', { name: null }).catch((err) => (showStatus(String(err))));
});

segName.addEventListener('click', () => {
  if (!currentSeg) return;
  segEdit.value = currentSeg.name;
  segName.hidden = true;
  segEdit.hidden = false;
  segEdit.focus();
  segEdit.select();
});

segEdit.addEventListener('keydown', (e) => {
  if (e.key === 'Escape') showSegment(currentSeg);
  if (e.key !== 'Enter') return;
  const name = segEdit.value.trim();
  if (!name) return showSegment(currentSeg);
  invoke<SegmentInfo>('rename_segment', { name }).catch((err) => {
    showStatus(String(err));
    showSegment(currentSeg);
  });
});
segEdit.addEventListener('blur', () => showSegment(currentSeg));

void invoke<SegmentInfo | null>('current_segment').then(showSegment);

// ---------- a newer version (Settings: update_check, on by default) ----------
// Twenty seconds after start, one question to GitHub: is there a newer release? If so, a dot on ⚙
// and a line in the status bar; Settings has the button that installs it.
const UPDATE_CHECK_DELAY_MS = 20_000;
void invoke<Settings>('get_settings').then((s) => {
  if (!s.update_check) return;
  setTimeout(async () => {
    const found = await newerRelease(await getVersion().catch(() => ''));
    if (!found) return;
    const gear = document.querySelector<HTMLButtonElement>('#settings')!;
    gear.classList.add('has-update');
    gear.title = `設定：有新版本 ${found.tag}`;
    showStatus(`有新版本 ${found.tag}：按 ⚙ 設定 → 檢查更新`);
  }, UPDATE_CHECK_DELAY_MS);
});

applySettings(await invoke<Settings>('get_settings'));
const snap = await invoke<Session>('snapshot');
snap.segments.forEach(render);
setListening(snap.listening);
showStatus(snap.status);

// Type a reply without leaving the meeting app: the shortcut opens and focuses the reply window.
try {
  // Only this key: the Rust side owns the click-through key, which must survive a reload here.
  if (await isRegistered(REPLY_SHORTCUT)) await unregister(REPLY_SHORTCUT);
  await register(REPLY_SHORTCUT, (e) => {
    if (e.state !== 'Pressed') return;
    void openWindow('reply').then(() => track('reply', document.querySelector('#reply')!));
  });
} catch (e) {
  showStatus(`快捷鍵註冊失敗（可能被其他程式占用）：${String(e)}`);
}

// The reply window opens with the app unless the user closed it last time (view.rs remembers).
if ((await invoke<Views>('get_view')).reply_open) {
  await openWindow('reply', false);
  await track('reply', document.querySelector<HTMLButtonElement>('#reply')!);
}

// Scripted demos and checks (debug builds only): open windows and start listening without the mouse.
const auto = await invoke<Automation | null>('automation');
if (auto) {
  for (const name of auto.open ?? []) {
    if (name === 'reply' || name === 'script' || name === 'settings') {
      await openWindow(name, false);
      await track(name, document.querySelector<HTMLButtonElement>(`#${name}`)!);
    }
  }
  if (auto.listen) setListening(await invoke<boolean>('set_listening', { on: true }));
}
