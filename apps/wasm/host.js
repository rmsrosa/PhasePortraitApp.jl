const canvas = document.querySelector('canvas');
const context = canvas.getContext('2d', {alpha: false});
const fields = document.querySelector('#fields');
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
    const action = actions.shift();
    // Repeat only pointer state during animation, never a wheel or text edit.
    pointerPosition = {x:action.x, y:action.y, flags:action.flags};
    worker.postMessage(action);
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
  syncInputs(data.panel);
  if (!frames) canvas.dataset.startup = performance.now() - started;
  status.hidden = true;
  canvas.dataset.frame = ++frames;
  canvas.dataset.ms = data.ms;
  canvas.dataset.orbits = data.orbits;
  if (data.samples) {
    canvas.dataset.example = data.example;
    canvas.parameters = data.parameters;
    canvas.bounds = data.panel.bounds;
    canvas.duration = data.panel.time;
    canvas.samples = data.samples;
    canvas.measurements ??= [];
    canvas.measurements.push({ms:data.ms, clockReads:data.clockReads});
  }
  busy = false;
  send();
};
worker.postMessage({init:true, test:location.search === '?test'});

function enqueue(action) {
  canvas.dataset.idle = 'false';
  actions.push(action);
  send();
}

// Keep DOM focus, selection, composition and uncommitted drafts across frames.
// Strata supplies the logical rectangles, including scrolling and popup state.
const inputs = new Map();
function syncInputs({top, height, overlays, fields:layout}) {
  fields.hidden = overlays > 0;
  const horizontal = x => 100*x/canvas.width + '%';
  const vertical = y => 100*y/canvas.height + '%';
  fields.style.clipPath = `inset(${vertical(top)} 0 ${vertical(canvas.height-top-height)} 0)`;
  const active = new Set();
  let previous = null;
  for (const {slot, x, y, w, h, label, value} of layout) {
    active.add(slot);
    let input = inputs.get(slot);
    if (!input) {
      input = document.createElement('input');
      input.spellcheck = false;
      input.autocomplete = 'off';
      input.maxLength = 256;
      input.onchange = () => {
        settling = Math.max(settling, 2);
        enqueue({slot, value:input.value});
      };
      input.onkeydown = e => {
        if (e.key === 'Enter' && !e.isComposing) input.blur();
      };
      inputs.set(slot, input);
      fields.insertBefore(input, previous ? previous.nextSibling : fields.firstChild);
    }
    previous = input;
    const renamed = input.getAttribute('aria-label') !== label;
    if (renamed) input.setAttribute('aria-label', label);
    if (renamed || (input !== document.activeElement && !actions.some(a => a.slot === slot))) {
      if (input.value !== value) input.value = value;
    }
    Object.assign(input.style, {
      left:horizontal(x), top:vertical(y), width:horizontal(w), height:vertical(h)
    });
    input.onfocus = () => {
      const dy = y < top ? y-top-4 : Math.max(0, y+h-top-height+4);
      if (dy) scrollPanel(dy);
    };
  }
  for (const [slot, input] of inputs) {
    if (!active.has(slot)) {
      input.remove();
      inputs.delete(slot);
    }
  }
}

function scrollPanel(dy) {
  // Strata interprets one wheel unit as 36 logical pixels.
  const last = actions.at(-1);
  if (last?.wheel) last.wheel -= dy/36;
  else enqueue({x:160, y:400, wheel:-dy/36});
}

document.querySelector('main').addEventListener('wheel', e => {
  const rect = canvas.getBoundingClientRect();
  if (e.ctrlKey || (e.clientX-rect.left)*canvas.width/rect.width > 356) return;
  e.preventDefault();
  const scale = e.deltaMode === 1 ? 36 : e.deltaMode === 2 ? 716 : canvas.height/rect.height;
  scrollPanel(e.deltaY * scale);
}, {passive:false});

function pointer(e, flags) {
  if (!e.isPrimary) return;
  const r = canvas.getBoundingClientRect();
  const x = (e.clientX-r.left)*canvas.width/r.width;
  const y = (e.clientY-r.top)*canvas.height/r.height;
  // Coalesce motion, always preserve press and release edges.
  if (e.type === 'pointermove' && actions.at(-1)?.move) actions.pop();
  if (e.type === 'pointerup') settling = 10;
  enqueue({x, y, flags, move:e.type === 'pointermove'});
}
canvas.onpointerdown = e => {
  if (e.button !== 0) return;
  if (fields.contains(document.activeElement)) document.activeElement.blur();
  canvas.setPointerCapture(e.pointerId);
  pointer(e, 3);
};
canvas.onpointerup = canvas.onpointercancel = e => pointer(e, 0);
canvas.onpointermove = canvas.onpointerleave = e => pointer(e, e.buttons & 1);
