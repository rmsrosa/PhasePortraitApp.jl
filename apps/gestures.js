// A view maps the new unit square back to the old one, with y increasing
// upwards. Compose successive events while Julia is still drawing a frame.
function composeViews([k, x, y], [s, dx, dy]) {
  const combined = [k*s, x + k*dx, y + k*dy];
  return combined.every(Number.isFinite) && combined[0] > 0 ? combined : [k, x, y];
}

function bindPlotGestures(element, plotRect, navigate, tap) {
  function point(e, r) {
    return [(e.clientX - r.left)/r.width, 1 - (e.clientY - r.top)/r.height];
  }
  function inside(e, r) {
    return r && point(e, r).every(v => v >= 0 && v <= 1);
  }
  function zoom([x, y], k) {
    if (!Number.isFinite(k) || k <= 0) return;
    navigate([k, x*(1-k), y*(1-k)]);
  }

  // Trackpads generally send Ctrl+wheel for pinch and plain wheel for pan.
  let safari = null;
  element.addEventListener('wheel', e => {
    const r = plotRect();
    if (!inside(e, r)) return;
    e.preventDefault();
    if (safari) return;
    const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? r.height : 1;
    if (e.ctrlKey) zoom(point(e, r), Math.exp(e.deltaY*unit/100));
    else navigate([1, e.deltaX*unit/r.width, -e.deltaY*unit/r.height]);
  }, {passive:false, capture:true});

  // Consume the whole touch sequence. Only a completed single tap selects
  // a seed, even when the second finger arrives long after the first.
  let active = false, single = null, pair = null;
  function fingers(touches) {
    if (touches.length !== 2) return null;
    const [a, b] = touches;
    const distance = Math.hypot(a.clientX-b.clientX, a.clientY-b.clientY);
    if (!distance) return null;
    const center = {clientX:(a.clientX+b.clientX)/2, clientY:(a.clientY+b.clientY)/2};
    return {center, distance};
  }
  function touch(e) {
    const touches = e.targetTouches;
    const next = fingers(touches);
    if (!active && e.type === 'touchstart') {
      active = inside(next?.center ?? touches[0], plotRect());
      if (active && touches.length === 1) single = touches[0];
    }
    if (!active) return;
    e.preventDefault();
    e.stopPropagation();
    if (e.type === 'touchcancel' || touches.length > 1) single = null;
    if (single && touches.length === 1 &&
        Math.hypot(single.clientX-touches[0].clientX, single.clientY-touches[0].clientY) > 8)
      single = null;
    if (pair && next && e.type === 'touchmove') {
      const r = plotRect();
      if (r) {
        const [x,y] = point(pair.center, r);
        const [u,v] = point(next.center, r);
        const k = pair.distance / next.distance;
        navigate([k, x-k*u, y-k*v]);
      }
    }
    pair = next;
    if (!touches.length) {
      if (single && e.type === 'touchend') tap(single);
      active = false;
      single = null;
    }
  }
  for (const type of ['touchstart','touchmove','touchend','touchcancel'])
    element.addEventListener(type, touch, {passive:false, capture:true});

  // Safari on macOS reports cumulative scale through GestureEvent. On a
  // touchscreen the TouchEvents above already include scale and translation.
  element.addEventListener('gesturestart', e => {
    const r = plotRect();
    if (active || !inside(e, r)) return;
    e.preventDefault();
    safari = {center:point(e,r), scale:1};
  });
  element.addEventListener('gesturechange', e => {
    if (!safari || active || !(e.scale > 0)) return;
    e.preventDefault();
    zoom(safari.center, safari.scale/e.scale);
    safari.scale = e.scale;
  });
  element.addEventListener('gestureend', () => { safari = null; });
}
