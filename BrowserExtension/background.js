const api = typeof browser !== "undefined" ? browser : chrome;
const DEFAULT_PORT = 42877;

const sessionsByTab = new Map();
let lastStatus = { connected: false, message: "Not configured", updatedAt: 0, count: 0 };
let syncInFlight = false;
let syncTimer = null;

function detectBrowserName() {
  const ua = navigator.userAgent || "";
  if (ua.includes("Firefox/")) return "Firefox";
  if (ua.includes("Edg/")) return "Microsoft Edge";
  if (ua.includes("Brave")) return "Brave";
  if (ua.includes("Arc")) return "Arc";
  return "Google Chrome";
}

function getConfig() {
  return new Promise((resolve) => {
    api.storage.local.get(["macpilotPort", "macpilotToken"], (res) => {
      const port = Number(res.macpilotPort) || DEFAULT_PORT;
      const token = (res.macpilotToken || "").trim();
      resolve({ port, token });
    });
  });
}

async function executeCommand(cmd) {
  if (!cmd || typeof cmd.tabId !== "number") return;
  if (cmd.action === "focusTab") {
    try {
      const tab = await api.tabs.update(cmd.tabId, { active: true });
      if (tab && typeof tab.windowId === "number") {
        await api.windows.update(tab.windowId, { focused: true });
      }
    } catch (_) {}
    return;
  }
  try {
    await api.tabs.sendMessage(cmd.tabId, {
      type: "macpilot:command",
      action: cmd.action,
      value: cmd.value
    });
  } catch (_) {}
}

async function syncWithMacPilot() {
  if (syncInFlight) return;
  syncInFlight = true;
  try {
    const { port, token } = await getConfig();
    if (!token) {
      lastStatus = {
        connected: false,
        message: "Paste bearer token from MacPilot Settings",
        updatedAt: Date.now(),
        count: sessionsByTab.size
      };
      return;
    }
    const sessions = Array.from(sessionsByTab.values());
    const response = await fetch(`http://127.0.0.1:${port}/v1/media/browser-state`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        Authorization: `Bearer ${token}`
      },
      body: JSON.stringify({ sessions })
    });
    if (!response.ok) {
      lastStatus = {
        connected: false,
        message: response.status === 401 ? "Invalid bearer token (401)" : `HTTP ${response.status}`,
        updatedAt: Date.now(),
        count: sessions.length
      };
      return;
    }
    const data = await response.json();
    lastStatus = {
      connected: true,
      message: `Connected · ${sessions.length} active`,
      updatedAt: Date.now(),
      count: sessions.length
    };
    if (Array.isArray(data.commands)) {
      for (const cmd of data.commands) {
        await executeCommand(cmd);
      }
    }
  } catch (err) {
    lastStatus = {
      connected: false,
      message: "MacPilot unreachable on 127.0.0.1",
      updatedAt: Date.now(),
      count: sessionsByTab.size
    };
  } finally {
    syncInFlight = false;
  }
}

function scheduleLoop() {
  if (syncTimer) clearTimeout(syncTimer);
  const delay = sessionsByTab.size > 0 ? 1000 : 3000;
  syncTimer = setTimeout(async () => {
    await syncWithMacPilot();
    scheduleLoop();
  }, delay);
}

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!message) return false;
  const tabId = sender.tab ? sender.tab.id : null;

  if (message.type === "macpilot:mediaUpdate" && tabId !== null) {
    const browserName = detectBrowserName();
    sessionsByTab.set(tabId, {
      id: `ext:${browserName.toLowerCase().replace(/\s+/g, "-")}:${tabId}`,
      tabId,
      ...message.payload,
      browserName,
      isActiveTab: Boolean(sender.tab && sender.tab.active)
    });
    syncWithMacPilot();
    sendResponse({ ok: true });
    return true;
  }

  if (message.type === "macpilot:mediaClear" && tabId !== null) {
    sessionsByTab.delete(tabId);
    syncWithMacPilot();
    sendResponse({ ok: true });
    return true;
  }

  if (message.type === "macpilot:getStatus") {
    sendResponse(lastStatus);
    return true;
  }

  if (message.type === "macpilot:testNow") {
    syncWithMacPilot().then(() => sendResponse(lastStatus));
    return true;
  }

  return false;
});

api.tabs.onRemoved.addListener((tabId) => {
  if (sessionsByTab.delete(tabId)) {
    syncWithMacPilot();
  }
});

api.tabs.onActivated.addListener(({ tabId }) => {
  for (const [id, entry] of sessionsByTab.entries()) {
    entry.isActiveTab = id === tabId;
  }
  if (sessionsByTab.size > 0) syncWithMacPilot();
});

api.tabs.onUpdated.addListener((tabId, changeInfo) => {
  if (changeInfo.url && sessionsByTab.has(tabId)) {
    const entry = sessionsByTab.get(tabId);
    if (entry && entry.url !== changeInfo.url) {
      sessionsByTab.delete(tabId);
      syncWithMacPilot();
    }
  }
});

scheduleLoop();
