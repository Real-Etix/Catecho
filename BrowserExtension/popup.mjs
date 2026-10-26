const button = document.querySelector('#read');
const status = document.querySelector('#status');
button.addEventListener('click', async () => {
  button.disabled = true;
  status.textContent = 'Sending to Catecho…';
  try {
    const result = await chrome.runtime.sendMessage({type: 'read-current-page'});
    status.textContent = result?.ok ? 'Sent. Your summary will appear in Catecho’s reader panel.' : (result?.error || 'Could not send this page. Try selecting a passage.');
  } catch { status.textContent = 'The extension could not connect. Reload it and retry.'; }
  finally { button.disabled = false; }
});
