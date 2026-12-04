import { createController } from './lib/controller.js';

const controller = createController({ chrome });

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (!msg || msg.target === 'offscreen') return false; // meant for the audio document
  controller.handle(msg).then(sendResponse, () => sendResponse(undefined));
  return true; // async response
});

chrome.commands.onCommand.addListener((command) => {
  if (command === 'toggle-playback') controller.handle({ type: 'toggle' });
});
