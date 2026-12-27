let ex, state, test;
let clockReads = 0;
const encoder = new TextEncoder();
const decoder = new TextDecoder();
let panel;
const color = argb => '#' + (argb & 0xffffff).toString(16).padStart(6, '0');
const number = x => Math.round(x * 1000) / 1000;
let figure;

function beginFigure(format, screen) {
  figure = {
    format:['SVG','PNG','PDF','TikZ'][format-1],
    name:['phase-portrait','bifurcation-diagram','phase-line','time-dependent'][screen-1],
    parts:['<svg xmlns="http://www.w3.org/2000/svg" width="800" height="800" viewBox="0 0 800 800" font-family="sans-serif">'],
    clips:0
  };
}

function finishFigure() {
  if (!figure) return;
  if (figure.clips) figure.parts.push('</g>');
  figure.parts.push('</svg>');
  const {format, name, parts} = figure;
  figure = null;
  return {format, name, svg:parts.join('')};
}

function shape(kind, argb, width, x, y, u, v, a, b) {
  const parts = figure.parts;
  const style = width ? `fill="none" stroke="${color(argb)}" stroke-width="${number(width)}" stroke-linecap="round"`
                      : `fill="${color(argb)}"`;
  const rect = `x="${number(x)}" y="${number(y)}" width="${number(u)}" height="${number(v)}"`;
  switch (kind) {
    case 1: parts.push(`<rect ${rect} ${style}/>`); break;
    case 2: parts.push(`<path d="M${number(x)} ${number(y)}L${number(u)} ${number(v)}" ${style}/>`); break;
    case 3: parts.push(`<circle cx="${number(x)}" cy="${number(y)}" r="${u}" ${style}/>`); break;
    case 4: parts.push(`<polygon points="${[x,y,u,v,a,b].map(number).join(' ')}" ${style}/>`); break;
    case 5:
      if (figure.clips) parts.push('</g>');
      const id = 'clip' + (++figure.clips);
      parts.push(`<clipPath id="${id}"><rect ${rect}/></clipPath><g clip-path="url(#${id})">`);
  }
}

function label(n, argb, x, y, size) {
  const text = decoder.decode(new Uint8Array(ex.memory.buffer, 0, n))
      .replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;');
  figure.parts.push(`<text x="${number(x)}" y="${number(y+size)}" font-size="${size}" fill="${color(argb)}">${text}</text>`);
}

const editor = {
  figure:beginFigure, shape, label,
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
                            data.wheel ?? 0, data.panelHeight, data.touchScale ?? 1);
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
    postMessage({pixels, panel, figure:finishFigure(), ms, orbits, example, parameters, samples, clockReads}, [pixels.buffer]);
  } catch (error) {
    postMessage({error: {message: String(error)}});
  }
};
