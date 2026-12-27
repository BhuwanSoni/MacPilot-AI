const api = typeof browser !== "undefined" ? browser : chrome;
const portInput = document.getElementById("port");
const tokenInput = document.getElementById("token");
const saveBtn = document.getElementById("save");
const dot = document.getElementById("dot");
const statusText = document.getElementById("statusText");

function renderStatus(status) {
  if (!status) return;
  dot.className = status.connected ? "dot ok" : "dot err";
  statusText.textContent = status.message || (status.connected ? "Connected" : "Disconnected");
}

api.storage.local.get(["macpilotPort", "macpilotToken"], (res) => {
  portInput.value = res.macpilotPort || 42877;
  tokenInput.value = res.macpilotToken || "";
});

api.runtime.sendMessage({ type: "macpilot:getStatus" }, renderStatus);

saveBtn.addEventListener("click", () => {
  const macpilotPort = Number(portInput.value) || 42877;
  const macpilotToken = tokenInput.value.trim();
  statusText.textContent = "Testing...";
  api.storage.local.set({ macpilotPort, macpilotToken }, () => {
    api.runtime.sendMessage({ type: "macpilot:testNow" }, renderStatus);
  });
});
