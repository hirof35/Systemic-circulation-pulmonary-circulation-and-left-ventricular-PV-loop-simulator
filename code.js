const ws = new WebSocket("ws://localhost:8080/ws");

ws.onmessage = (event) => {
  const data = JSON.parse(event.data);
  waveHistory.push(data.sample);
  if (waveHistory.length > maxWavePoints) waveHistory.shift();

  pvHistory.push({ vLV: data.sample.vLV, pLV: data.sample.pLV });
  if (pvHistory.length > maxPvPoints) pvHistory.shift();

  // 指標とESPVR傾きもサーバー値に同期
  model.emaxLV = data.emaxLV;
  model.v0 = data.v0;
  document.getElementById("bpVal").textContent = `${data.sbp.toFixed(0)} / ${data.dbp.toFixed(0)}`;
  document.getElementById("papVal").textContent = `${data.spap.toFixed(0)} / ${data.dpap.toFixed(0)}`;
  document.getElementById("svVal").textContent = `${data.sv.toFixed(0)}`;
  document.getElementById("coVal").textContent = `${data.co.toFixed(2)}`;
  document.getElementById("efVal").textContent = `${data.ef.toFixed(0)}`;
};

function sendParams(params) {
  if (ws.readyState === WebSocket.OPEN) {
    ws.send(JSON.stringify({ type: "params", ...params }));
  }
}
