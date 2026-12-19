let ex, state, test;
let clockReads = 0;
const encoder = new TextEncoder();
const decoder = new TextDecoder();
let panel;
const editor = {
  panel(top, height, overlays, xmin, xmax, ymin, ymax, time) {
    panel = {top, height, overlays, bounds:[xmin, xmax, ymin, ymax], time, fields:[]};
  },
  plot(x, y, width, height, equal) {
    panel.plot = {x, y, width, height, equal: Boolean(equal)};
  },
  field(slot, x, y, w, h, labelSize, valueSize) {
    const bytes = new Uint8Array(ex.memory.buffer, 0, labelSize + valueSize);
    const label = decoder.decode(bytes.subarray(0, labelSize));
    const value = decoder.decode(bytes.subarray(labelSize));
    panel.fields.push({slot, x, y, w, h, label, value});
  }
};

async function load(path) {
  const response = await fetch(path);
  if (!response.ok) throw Error(path + ' ' + response.status);
  return response.arrayBuffer();
}

async function init() {
  const [wasm, atlas] = await Promise.all([load('./app.wasm'), load('./atlas.bin')]);
  const {instance} = await WebAssembly.instantiate(wasm, {
    dart: {stackTraceGetCurrent: () => new Error().stack, print: () => {}, stringFromAsciiBytes: () => ""},
    editor,
    clock: {now: () => { clockReads++; return performance.now(); }}
  });
  ex = instance.exports;
  ex.reserve(atlas.byteLength);
  new Uint8Array(ex.memory.buffer).set(new Uint8Array(atlas));
  state = ex.start(atlas.byteLength);
}

onmessage = async ({data}) => {
  try {
    if (data.init) {
      test = data.test;
      await init();
    }
    clockReads = 0;
    const t = performance.now();
    if (data.slot) {
      const bytes = encoder.encode(data.value);
      ex.reserve(bytes.length);
      new Uint8Array(ex.memory.buffer).set(bytes);
      ex.edit(state, data.slot, bytes.length);
    }
    if (data.view) ex.navigate(state, ...data.view);
    const orbits = ex.frame(state, data.x ?? -1, data.y ?? -1, data.flags ?? 0,
                            data.wheel ?? 0, data.panelHeight);
    panel.frameHeight = data.panelHeight;
    const pixels = new Uint8ClampedArray(ex.memory.buffer, 0, 1100*800*4).slice();
    const ms = performance.now()-t;
    let samples, parameters, example;
    if (test) {
      example = ex.example_index(state);
      const count = ex.parameters(state);
      parameters = new Float64Array(ex.memory.buffer, 0, count).slice();
      const n = ex.samples(state);
      samples = new Float64Array(ex.memory.buffer, 0, n*2).slice();
    }
    postMessage({pixels, panel, ms, orbits, example, parameters, samples, clockReads}, [pixels.buffer]);
  } catch (error) {
    postMessage({error: {message: String(error)}});
  }
};
