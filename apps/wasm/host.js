const canvas = document.querySelector('#portrait canvas');
const context = canvas.getContext('2d', {alpha: false});
const controls = document.querySelector('#controls');
const sidebar = controls.querySelector('canvas');
const panelContext = sidebar.getContext('2d', {alpha: false});
const fields = document.querySelector('#fields');
const status = document.querySelector('#status');
const worker = new Worker('./worker.js');
const started = performance.now();
const actions = [];
let plot;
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

// Send the available height in Strata pixels. Both panels still belong to
// one viewer, so resizing never reloads the model or resets the editor.
function panelHeight() {
  const {width, height} = controls.getBoundingClientRect();
  return Math.max(320, Math.min(canvas.height, Math.round(height * sidebar.width / width)));
}
let height = panelHeight();
function post(action) {
  worker.postMessage({...action, panelHeight:height});
}

function send() {
  if (busy) return;
  if (actions.length) {
    busy = true;
    const action = actions.shift();
    // Repeat only pointer state during animation, never a wheel or text edit.
    pointerPosition = {x:action.x, y:action.y, flags:action.flags};
    post(action);
  } else if (settling && !pointerPosition.flags) {
    settling--;
    busy = true;
    post(pointerPosition);
  } else {
    canvas.dataset.idle = 'true';
  }
}

worker.onmessage = ({data}) => {
  if (data.error) return problem(data.error);
  // Split in the gutter of Strata's 1100 × 800 frame. Each canvas clips the
  // same ImageData, avoiding a second render and a copy of the pixel buffer.
  const frame = new ImageData(data.pixels, sidebar.width + canvas.width, canvas.height);
  if (sidebar.height !== data.panel.frameHeight) sidebar.height = data.panel.frameHeight;
  panelContext.putImageData(frame, 0, 0);
  context.putImageData(frame, -sidebar.width, 0);
  if (plot?.equal !== data.panel.plot.equal) {
    document.querySelector('#zoom-hint').textContent = data.panel.plot.equal
      ? 'Turn off Equal x and y units for directional zoom'
      : 'Hold X or Y while pinching · Option/Alt + scroll to zoom by direction';
  }
  plot = data.panel.plot;
  syncInputs(data.panel);
  if (data.figure) {
    const {svg, format, name} = data.figure;
    exportFigure(svg, format, name).catch(() => alert('Could not export the figure.'));
  }
  if (!frames) canvas.dataset.startup = performance.now() - started;
  status.hidden = true;
  canvas.dataset.frame = ++frames;
  canvas.dataset.ms = data.ms;
  canvas.dataset.orbits = data.orbits;
  if (data.samples) {
    canvas.dataset.example = data.example;
    canvas.parameters = data.parameters;
    canvas.bounds = data.panel.bounds;
    canvas.plotRect = plotRect();
    canvas.duration = data.panel.time;
    canvas.samples = data.samples;
    canvas.measurements ??= [];
    canvas.measurements.push({ms:data.ms, clockReads:data.clockReads});
  }
  busy = false;
  send();
};
post({init:true, test:location.search === '?test'});
new ResizeObserver(() => {
  const next = panelHeight();
  if (next === height) return;
  height = next;
  settling = 10;
  enqueue({});
}).observe(controls);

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
  const horizontal = x => 100*x/sidebar.width + '%';
  const vertical = y => 100*y/sidebar.height + '%';
  fields.style.clipPath = `inset(${vertical(top)} 0 ${vertical(sidebar.height-top-height)} 0)`;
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
  else enqueue({x:160, y:150, wheel:-dy/36});
}

controls.addEventListener('wheel', e => {
  if (e.ctrlKey) return;
  e.preventDefault();
  const scale = e.deltaMode === 1 ? 36 : e.deltaMode === 2 ? sidebar.height :
                sidebar.height / sidebar.getBoundingClientRect().height;
  scrollPanel(e.deltaY * scale);
}, {passive:false});

// HTML inputs sit above the canvas. Keep taps and horizontal text selection
// native, but let a vertical swipe continue scrolling through the form.
let fieldTouch;
fields.addEventListener('touchstart', e => {
  fieldTouch = e.touches.length === 1 ? e.touches[0] : null;
}, {passive:true});
fields.addEventListener('touchmove', e => {
  if (!fieldTouch || e.touches.length !== 1) return;
  const point = e.touches[0];
  const dy = fieldTouch.clientY - point.clientY;
  if (Math.abs(dy) <= Math.abs(fieldTouch.clientX - point.clientX)) return;
  e.preventDefault();
  scrollPanel(dy * sidebar.height / sidebar.getBoundingClientRect().height);
  fieldTouch = point;
}, {passive:false});

function position(e, target=e.currentTarget) {
  const r = target.getBoundingClientRect();
  return {
    x:(e.clientX-r.left)*target.width/r.width + (target === canvas ? sidebar.width : 0),
    y:(e.clientY-r.top)*target.height/r.height
  };
}

function pointer(point, flags, move=false) {
  // Coalesce motion, always preserve press and release edges.
  if (move && actions.at(-1)?.move) actions.pop();
  enqueue({...point, flags, move});
}

function plotRect() {
  if (!plot || fields.hidden) return null;
  const r = canvas.getBoundingClientRect();
  const scale = r.width / canvas.width;
  return {left:r.left + (plot.x-sidebar.width)*scale, top:r.top + plot.y*scale,
          width:plot.width*scale, height:plot.height*scale};
}

bindPlotGestures(canvas, plotRect, () => plot.equal, view => {
  if (fields.contains(document.activeElement)) document.activeElement.blur();
  const last = actions.at(-1);
  if (last?.view) last.view = composeViews(last.view, view);
  else enqueue({view});
}, e => {
  const point = position(e, canvas);
  pointer(point, 3);
  pointer(point, 0);
}, {
  // Convert the touch radius from CSS pixels to the fixed Strata canvas.
  start: e => pointer({...position(e, canvas),
                       touchScale:canvas.width / canvas.getBoundingClientRect().width}, 5),
  move: e => pointer(position(e, canvas), 1, true),
  end: e => pointer(e ? position(e, canvas) : {x:-1, y:-1}, 0)
});

// Wait for the gesture direction before operating a control. A vertical
// swipe scrolls even when it starts over a slider or a toggle.
let touch;
for (const target of [sidebar, canvas]) {
  target.onpointerdown = e => {
    if (!e.isPrimary || e.button !== 0) return;
    if (fields.contains(document.activeElement)) document.activeElement.blur();
    if (target === canvas && e.pointerType === 'touch') return;
    target.setPointerCapture(e.pointerId);
    const point = position(e);
    if (target === sidebar && e.pointerType === 'touch' && point.x < 330) {
      touch = point;
    } else {
      pointer(point, 3);
    }
  };
  target.onpointermove = target.onpointerleave = e => {
    if (!e.isPrimary || (target === canvas && e.pointerType === 'touch')) return;
    const point = position(e);
    if (touch) {
      const dx = point.x - touch.x, dy = point.y - touch.y;
      if (!touch.scrolling && Math.hypot(dx, dy) < 6) return;
      if (touch.scrolling || Math.abs(dy) > Math.abs(dx)) {
        scrollPanel(-dy);
        touch = {...point, scrolling:true};
        return;
      }
      pointer(touch, 3);
      touch = null;
    }
    pointer(point, e.buttons & 1, true);
  };
  target.onpointerup = target.onpointercancel = e => {
    if (!e.isPrimary || (target === canvas && e.pointerType === 'touch')) return;
    if (touch && !touch.scrolling && e.type === 'pointerup') pointer(touch, 3);
    touch = null;
    settling = 10;
    pointer(position(e), 0);
  };
}
