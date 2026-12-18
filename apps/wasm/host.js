const canvas = document.querySelector('canvas');
const context = canvas.getContext('2d', {alpha: false});
const status = document.querySelector('#status');
const worker = new Worker('./worker.js');
const started = performance.now();
const actions = [];
let busy = true;
let frames = 0;
// The native loop advances toggle animations every frame. Finish those
// transitions on demand without repainting the whole canvas indefinitely.
let settling = 10;
let pointerPosition = {x:-1, y:-1, flags:0};

function problem(error) {
  worker.terminate();
  status.hidden = false;
  status.textContent = 'Unable to run this WasmGC prototype. ' + error.message;
}
worker.onerror = problem;

function send() {
  if (busy) return;
  if (actions.length) {
    busy = true;
    pointerPosition = actions.shift();
    worker.postMessage(pointerPosition);
  } else if (settling && !pointerPosition.flags) {
    settling--;
    busy = true;
    worker.postMessage(pointerPosition);
  } else {
    canvas.dataset.idle = 'true';
  }
}

worker.onmessage = ({data}) => {
  if (data.error) return problem(data.error);
  context.putImageData(new ImageData(data.pixels, canvas.width, canvas.height), 0, 0);
  if (!frames) canvas.dataset.startup = performance.now() - started;
  status.hidden = true;
  canvas.dataset.frame = ++frames;
  canvas.dataset.ms = data.ms;
  canvas.dataset.orbits = data.orbits;
  if (data.samples) {
    canvas.dataset.example = data.example;
    canvas.parameters = data.parameters;
    canvas.samples = data.samples;
    canvas.measurements ??= [];
    canvas.measurements.push({ms:data.ms, clockReads:data.clockReads});
  }
  busy = false;
  send();
};
worker.postMessage({init:true, test:location.search === '?test'});

function pointer(e, flags) {
  if (!e.isPrimary) return;
  const r = canvas.getBoundingClientRect();
  const x = (e.clientX-r.left)*canvas.width/r.width;
  const y = (e.clientY-r.top)*canvas.height/r.height;
  // Coalesce motion, always preserve press and release edges.
  if (e.type === 'pointermove' && actions.at(-1)?.move) actions.pop();
  canvas.dataset.idle = 'false';
  if (e.type === 'pointerup') settling = 10;
  actions.push({x, y, flags, move:e.type === 'pointermove'});
  send();
}
canvas.onpointerdown = e => {
  if (e.button !== 0) return;
  canvas.setPointerCapture(e.pointerId);
  pointer(e, 3);
};
canvas.onpointerup = canvas.onpointercancel = e => pointer(e, 0);
canvas.onpointermove = canvas.onpointerleave = e => pointer(e, e.buttons & 1);
