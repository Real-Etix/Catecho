import {captureCurrentPage, validateCapture} from './capture.mjs';
import {installVideoJobs} from './video-orchestrator.mjs';

installVideoJobs(chrome);

export async function sendCapture(capture) {
  validateCapture(capture);
  return sendNative(capture);
}

async function sendNative(value) {
  let response;
  try { response = await chrome.runtime.sendNativeMessage('com.catecho.reader', value); }
  catch { throw new Error('Catecho is not connected. Follow the extension README to install its native host, then retry.'); }
  if (!response?.ok) throw new Error(response?.error || 'Catecho could not accept this capture.');
  return response;
}

const byteLength = value => new TextEncoder().encode(value).length;
function usableTranslationURL(value) {
  if (typeof value !== 'string' || byteLength(value) > 4096 || /[\s\p{Cc}\p{Cf}]/u.test(value)) return false;
  const authority = value.match(/^https?:\/\/([^/?#]+)/i)?.[1];
  if (!authority || authority.includes('\\') || authority.includes('@')) return false;
  try {
    const url = new URL(value);
    return ['http:', 'https:'].includes(url.protocol) && !!url.hostname && !url.username && !url.password;
  } catch { return false; }
}

function translationRequest(tab, text, frameURL) {
  if (typeof text !== 'string' || !text.trim() || text.includes('\0')) throw new Error('Select nonblank text to translate.');
  if (byteLength(text) > 12000) throw new Error('The selection exceeds 12,000 UTF-8 bytes. Select a smaller passage.');
  const title = tab?.title ?? '';
  if (typeof title !== 'string' || byteLength(title) > 512 || title.includes('\0')) throw new Error('The translation title must be at most 512 UTF-8 bytes without NUL characters.');
  const sourceURL = usableTranslationURL(frameURL) ? frameURL : tab?.url;
  if (!usableTranslationURL(sourceURL)) throw new Error('Use a normal HTTP(S) webpage to translate a selection.');
  const request = {type: 'translation-request', schemaVersion: 1, selection: {kind: 'selection', title, text: text.replace(/\r\n?/g, '\n'), sourceURL}};
  if (byteLength(JSON.stringify(request)) > 128 * 1024) throw new Error('The translation request is too large. Select a smaller passage.');
  return request;
}

async function currentCapture(tab, selectionText, frameURL) {
  const current = tab || (await chrome.tabs.query({active: true, currentWindow: true}))[0];
  if (!current?.id || !/^https?:\/\//i.test(current.url || '')) throw new Error('Open a webpage first. Browser settings cannot be captured.');
  if (selectionText?.trim()) return {schemaVersion: 1, kind: 'selection', title: current.title || 'Selected text', text: selectionText, sourceURL: frameURL || current.url};
  const results = await chrome.scripting.executeScript({target: {tabId: current.id}, func: captureCurrentPage});
  if (!results[0]?.result) throw new Error('This page cannot be read. Select and copy its text, then use Catecho’s Read clipboard action.');
  return results[0].result;
}

async function perform(tab, selection, frameURL, translating = false) {
  try {
    const response = translating
      ? await sendNative(translationRequest(tab, selection, frameURL))
      : await sendCapture(await currentCapture(tab, selection, frameURL));
    await chrome.action.setBadgeText({text: ''});
    await chrome.action.setTitle({title: translating ? 'Sent to Catecho — open its translation panel' : 'Sent to Catecho — open its reader panel'});
    return response;
  } catch (error) {
    await chrome.action.setBadgeText({text: '!'});
    await chrome.action.setBadgeBackgroundColor({color: '#8b352a'});
    await chrome.action.setTitle({title: error.message});
    return {ok: false, error: error.message};
  }
}

chrome.runtime.onInstalled.addListener(async () => {
  await chrome.contextMenus.removeAll();
  chrome.contextMenus.create({id: 'catecho-page', title: 'Read page with Catecho', contexts: ['page'], documentUrlPatterns: ['http://*/*', 'https://*/*']});
  chrome.contextMenus.create({id: 'catecho-translate-selection', title: 'Translate & Explain with Catecho', contexts: ['selection'], documentUrlPatterns: ['http://*/*', 'https://*/*']});
  chrome.contextMenus.create({id: 'catecho-selection', title: 'Read selection with Catecho', contexts: ['selection'], documentUrlPatterns: ['http://*/*', 'https://*/*']});
});
chrome.contextMenus.onClicked.addListener((info, tab) => {
  if (info.menuItemId === 'catecho-translate-selection') return perform(tab, info.selectionText, info.frameUrl, true);
  if (!['catecho-page', 'catecho-selection'].includes(info.menuItemId)) return;
  return perform(tab, info.menuItemId === 'catecho-selection' ? info.selectionText : undefined, info.frameUrl);
});
chrome.commands.onCommand.addListener(command => {
  if (command === 'read-with-catecho') return perform();
});
chrome.runtime.onMessage.addListener((message, sender, respond) => {
  // No externally_connectable manifest entry; only our own popup can send this.
  if (message?.type !== 'read-current-page') return false;
  perform().then(respond);
  return true;
});
