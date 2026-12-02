import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import "./style.css";

interface AssetFileStatus {
  id: string;
  label: string;
  path: string;
  ok: boolean;
  detail: string;
}

interface AssetStatus {
  root: string;
  allReady: boolean;
  items: AssetFileStatus[];
}

type EnginePhase =
  | "uninitialized"
  | "initializing"
  | "ready"
  | "speaking"
  | "stopping"
  | "error";

interface EngineStatus {
  phase: EnginePhase;
  assetRoot: string | null;
  threads: number;
  audioDevice: string | null;
  audioSampleRate: number | null;
  audioChannels: number | null;
  buildVersion: string;
  lastError: string | null;
}

interface StreamingMetricsEvent {
  phase: string;
  ttfaMs: number | null;
  frames: number;
  audioDurationS: number;
  elapsedS: number;
  rtf: number | null;
  underruns: number;
  phonemesPreview: string | null;
  error: string | null;
}

const PRESETS: { label: string; text: string }[] = [
  { label: 'PR#234: "Hành lý."', text: "Hành lý." },
  { label: 'PR#234: "Xin chào."', text: "Xin chào." },
  { label: 'PR#234: "Được."', text: "Được." },
  { label: 'PR#234: "Cảm ơn."', text: "Cảm ơn." },
  {
    label: "Đoạn dài VI + EN + số",
    text: "Xin chào mọi người. Đây là bản thử nghiệm VieNeu TTS v3 Turbo chạy trực tiếp trên thiết bị với giọng Ngọc Huyền. Tỉ lệ giải ngân đầu tư công đạt 68,5% kế hoạch năm 2026, hỗ trợ streaming 80 millisecond mỗi frame.",
  },
];

const app = document.querySelector<HTMLDivElement>("#app")!;
app.innerHTML = `
  <div class="container">
    <header>
      <div>
        <h1>Onas Audio — VieNeu-TTS v3 Turbo Streaming PoC</h1>
        <p class="subtitle">In-process audio.cpp C ABI (Q8_0) + Rust sea-g2p + Native cpal · Giọng Ngọc Huyền (PR #234)</p>
      </div>
      <span id="statusBadge" class="badge">uninitialized</span>
    </header>

    <section class="card">
      <h2>1. Local Assets & Engine</h2>
      <div class="row">
        <input id="assetRootInput" type="text" placeholder="Path to assets/vieneu" />
        <button id="verifyBtn">Verify Assets</button>
        <label for="threadsSelect">Threads:</label>
        <select id="threadsSelect">
          <option value="1">1</option>
          <option value="2">2</option>
          <option value="4" selected>4</option>
          <option value="6">6</option>
          <option value="8">8</option>
        </select>
        <button id="initBtn" class="primary">Initialize Engine</button>
      </div>
      <div id="assetList" class="asset-list"></div>
      <div id="audioInfo" class="subtitle">Audio output: not opened</div>
    </section>

    <section class="card">
      <h2>2. Synthesis & PR #234 Presets</h2>
      <div class="preset-row" id="presetRow"></div>
      <textarea id="textInput" placeholder="Nhập văn bản tiếng Việt / English...">Hành lý.</textarea>
      <div class="row">
        <button id="speakBtn" class="primary" disabled>Speak</button>
        <button id="stopBtn" class="danger" disabled>Stop</button>
      </div>
    </section>

    <section class="card">
      <h2>3. Live Streaming Metrics</h2>
      <div class="metrics-grid">
        <div class="metric-box">
          <div class="metric-label">TTFA</div>
          <div class="metric-value" id="mTtfa">—</div>
        </div>
        <div class="metric-box">
          <div class="metric-label">Frames (80ms)</div>
          <div class="metric-value" id="mFrames">0</div>
        </div>
        <div class="metric-box">
          <div class="metric-label">Audio Duration</div>
          <div class="metric-value" id="mDuration">0.00 s</div>
        </div>
        <div class="metric-box">
          <div class="metric-label">Elapsed</div>
          <div class="metric-value" id="mElapsed">0.00 s</div>
        </div>
        <div class="metric-box">
          <div class="metric-label">RTF</div>
          <div class="metric-value" id="mRtf">—</div>
        </div>
        <div class="metric-box">
          <div class="metric-label">Underruns</div>
          <div class="metric-value" id="mUnderruns">0</div>
        </div>
      </div>
      <div id="phonemesBox" class="phonemes-box">SEA-G2P phonemes: (waiting)</div>
      <div id="logBox" class="log-box"></div>
    </section>
  </div>
`;

const statusBadge = document.getElementById("statusBadge")!;
const assetRootInput = document.getElementById("assetRootInput") as HTMLInputElement;
const verifyBtn = document.getElementById("verifyBtn") as HTMLButtonElement;
const threadsSelect = document.getElementById("threadsSelect") as HTMLSelectElement;
const initBtn = document.getElementById("initBtn") as HTMLButtonElement;
const assetList = document.getElementById("assetList")!;
const audioInfo = document.getElementById("audioInfo")!;
const presetRow = document.getElementById("presetRow")!;
const textInput = document.getElementById("textInput") as HTMLTextAreaElement;
const speakBtn = document.getElementById("speakBtn") as HTMLButtonElement;
const stopBtn = document.getElementById("stopBtn") as HTMLButtonElement;

const mTtfa = document.getElementById("mTtfa")!;
const mFrames = document.getElementById("mFrames")!;
const mDuration = document.getElementById("mDuration")!;
const mElapsed = document.getElementById("mElapsed")!;
const mRtf = document.getElementById("mRtf")!;
const mUnderruns = document.getElementById("mUnderruns")!;
const phonemesBox = document.getElementById("phonemesBox")!;
const logBox = document.getElementById("logBox")!;

let assetsReady = false;
let currentPhase: EnginePhase = "uninitialized";

function appendLog(msg: string) {
  const ts = new Date().toLocaleTimeString();
  logBox.textContent = `[${ts}] ${msg}\n${logBox.textContent ?? ""}`.slice(0, 4000);
}

function renderStatus(status: EngineStatus) {
  currentPhase = status.phase;
  statusBadge.textContent = status.phase;
  statusBadge.className = `badge ${status.phase}`;

  const isBusy =
    status.phase === "initializing" ||
    status.phase === "speaking" ||
    status.phase === "stopping";
  initBtn.disabled = !assetsReady || isBusy;
  verifyBtn.disabled = isBusy;
  speakBtn.disabled = status.phase !== "ready";
  stopBtn.disabled = status.phase !== "speaking";

  if (status.audioDevice) {
    audioInfo.textContent = `Audio output: ${status.audioDevice} (${status.audioSampleRate} Hz, ${status.audioChannels} ch) · audio.cpp ${status.buildVersion}`;
  }
  if (status.lastError) {
    appendLog(`ERROR: ${status.lastError}`);
  }
}

function renderAssets(status: AssetStatus) {
  assetsReady = status.allReady;
  assetList.innerHTML = status.items
    .map(
      (item) => `
      <div class="asset-item">
        <span class="name">${item.label}</span>
        <span class="detail ${item.ok ? "ok" : "err"}">${item.ok ? "OK · " : "MISSING · "}${item.detail}</span>
      </div>`
    )
    .join("");
  initBtn.disabled = !assetsReady || currentPhase === "initializing" || currentPhase === "speaking";
}

function renderMetrics(m: StreamingMetricsEvent) {
  mTtfa.textContent = m.ttfaMs !== null ? `${m.ttfaMs.toFixed(0)} ms` : "—";
  mFrames.textContent = `${m.frames}`;
  mDuration.textContent = `${m.audioDurationS.toFixed(2)} s`;
  mElapsed.textContent = `${m.elapsedS.toFixed(2)} s`;
  mRtf.textContent = m.rtf !== null ? m.rtf.toFixed(3) : "—";
  mUnderruns.textContent = `${m.underruns}`;

  if (m.phonemesPreview !== null) {
    phonemesBox.textContent = `SEA-G2P phonemes: ${m.phonemesPreview}`;
  }
  if (m.phase === "completed" || m.phase === "stopped") {
    appendLog(
      `Run ${m.phase}: TTFA=${m.ttfaMs?.toFixed(0) ?? "—"}ms, frames=${m.frames}, audio=${m.audioDurationS.toFixed(2)}s, elapsed=${m.elapsedS.toFixed(2)}s, RTF=${m.rtf?.toFixed(3) ?? "—"}, underruns=${m.underruns}`
    );
  }
  if (m.error) {
    appendLog(`ERROR: ${m.error}`);
  }
}

PRESETS.forEach((preset) => {
  const btn = document.createElement("button");
  btn.className = "preset-btn";
  btn.textContent = preset.label;
  btn.addEventListener("click", () => {
    textInput.value = preset.text;
  });
  presetRow.appendChild(btn);
});

async function refreshAssets() {
  try {
    const res = await invoke<AssetStatus>("check_assets", {
      assetRoot: assetRootInput.value.trim(),
    });
    renderAssets(res);
  } catch (err) {
    appendLog(`check_assets failed: ${String(err)}`);
  }
}

verifyBtn.addEventListener("click", refreshAssets);

initBtn.addEventListener("click", async () => {
  const assetRoot = assetRootInput.value.trim();
  const threads = Number(threadsSelect.value);
  appendLog(`Initializing engine (threads=${threads})...`);
  initBtn.disabled = true;
  try {
    const status = await invoke<EngineStatus>("init_engine", { assetRoot, threads });
    renderStatus(status);
    appendLog("Engine initialized and warm.");
  } catch (err) {
    appendLog(`init_engine failed: ${String(err)}`);
    const status = await invoke<EngineStatus>("get_status");
    renderStatus(status);
  }
});

speakBtn.addEventListener("click", async () => {
  const text = textInput.value;
  mTtfa.textContent = "—";
  mFrames.textContent = "0";
  mDuration.textContent = "0.00 s";
  mElapsed.textContent = "0.00 s";
  mRtf.textContent = "—";
  mUnderruns.textContent = "0";
  try {
    await invoke("speak", { text });
  } catch (err) {
    appendLog(`speak failed: ${String(err)}`);
  }
});

stopBtn.addEventListener("click", async () => {
  try {
    const status = await invoke<EngineStatus>("stop");
    renderStatus(status);
    appendLog("Stop requested: audio ring buffer flushed.");
  } catch (err) {
    appendLog(`stop failed: ${String(err)}`);
  }
});

async function bootstrap() {
  await listen<EngineStatus>("tts-status", (ev) => renderStatus(ev.payload));
  await listen<StreamingMetricsEvent>("tts-metrics", (ev) => renderMetrics(ev.payload));

  const root = await invoke<string>("default_asset_root");
  assetRootInput.value = root;
  await refreshAssets();
  const status = await invoke<EngineStatus>("get_status");
  renderStatus(status);
}

bootstrap();
