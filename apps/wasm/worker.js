let ex, state, test;
let clockReads = 0;
async function load(path) {
  const response = await fetch(path);
  if (!response.ok) throw Error(path + ' ' + response.status);
  return response.arrayBuffer();
}

async function init() {
  const [wasm, atlas] = await Promise.all([load('./app.wasm'), load('./atlas.bin')]);
  const {instance} = await WebAssembly.instantiate(wasm, {
    dart: {stackTraceGetCurrent: () => new Error().stack, print: () => {}, stringFromAsciiBytes: () => ""},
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
    const orbits = ex.frame(state, data.x ?? -1, data.y ?? -1, data.flags ?? 0);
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
    postMessage({pixels, ms, orbits, example, parameters, samples, clockReads}, [pixels.buffer]);
  } catch (error) {
    postMessage({error: {message: String(error)}});
  }
};
