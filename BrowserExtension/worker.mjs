import {captureCurrentPage, validateCapture} from './capture.mjs';
import {installVideoJobs} from './video-orchestrator.mjs';

installVideoJobs(chrome);

export async function sendCapture(capture) {
  validateCapture(capture);
  let response;
  try { response = await chrome.runtime.sendNativeMessage('com.catecho.reader', capture); }
  catch { throw new Error('Catecho is not connected. Follow the extension README to install its native host, then retry.'); }
  if (!response?.ok) throw new Error(response?.error || 'Catecho could not accept this capture.');
  return response;
}

async function currentCapture(tab, selectionText, frameURL) {
  const current = tab || (await chrome.tabs.query({active: true, currentWindow: true}))[0];
  if (!current?.id || !/^https?:\/\//i.test(current.url || '')) throw new Error('Open a webpage first. Browser settings cannot be captured.');
  if (selectionText?.trim()) return {schemaVersion: 1, kind: 'selection', title: current.title || 'Selected text', text: selectionText, sourceURL: frameURL || current.url};
  const results = await chrome.scripting.executeScript({target: {tabId: current.id}, func: captureCurrentPage});
  if (!results[0]?.result) throw new Error('This page cannot be read. Select and copy its text, then use Catecho’s Read clipboard action.');
  return results[0].result;
}

async function perform(tab, selection, frameURL) {
  try {
    const response = await sendCapture(await currentCapture(tab, selection, frameURL));
    await chrome.action.setBadgeText({text: ''});
    await chrome.action.setTitle({title: 'Sent to Catecho — open its reader panel'});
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
  chrome.contextMenus.create({id: 'catecho-selection', title: 'Read selection with Catecho', contexts: ['selection'], documentUrlPatterns: ['http://*/*', 'https://*/*']});
});
chrome.contextMenus.onClicked.addListener((info, tab) => {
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
