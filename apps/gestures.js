// A view maps the new unit square back to the old one, with y increasing
// upwards. Compose successive events while Julia is still drawing a frame.
function composeViews([kx, ky, x, y], [sx, sy, dx, dy]) {
  const combined = [kx*sx, ky*sy, x + kx*dx, y + ky*dy];
  return combined.every(Number.isFinite) && combined[0] > 0 && combined[1] > 0
    ? combined : [kx, ky, x, y];
}

// Weight log zoom by the angle of relative finger motion. The dominant axis
// receives the full zoom, both do at 45°, and the inverse undoes the pinch.
function pinchScales(start, current) {
  const dx = Math.abs(current.vx - start.vx), dy = Math.abs(current.vy - start.vy);
  const k = start.distance / current.distance;
  // Ignore small fluctuations in finger spacing during two-finger pans.
  if (Math.abs(Math.log(k)) < 0.01) return [1, 1];
  const ax = Math.atan2(dx, dy), ay = Math.atan2(dy, dx);
  return [k ** (ax/Math.max(ax, ay)), k ** (ay/Math.max(ax, ay))];
}

function bindPlotGestures(element, plotRect, navigate, tap) {
  function point(e, r) {
    return [(e.clientX - r.left)/r.width, 1 - (e.clientY - r.top)/r.height];
  }
  function inside(e, r) {
    return r && point(e, r).every(v => v >= 0 && v <= 1);
  }
  // Desktop browsers often report scale without individual contacts.
  function zoom([x, y], k, e) {
    if (!Number.isFinite(k) || k <= 0) return;
    const kx = e.altKey && !e.shiftKey ? 1 : k;
    const ky = e.shiftKey && !e.altKey ? 1 : k;
    navigate([kx, ky, x*(1-kx), y*(1-ky)]);
  }

  // Trackpads generally send Ctrl+wheel for pinch and plain wheel for pan.
  let safari = null;
  element.addEventListener('wheel', e => {
    const r = plotRect();
    if (!inside(e, r)) return;
    e.preventDefault();
    if (safari) return;
    const unit = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? r.height : 1;
    if (e.ctrlKey) zoom(point(e, r), Math.exp((e.deltaY || e.deltaX)*unit/100), e);
    else navigate([1, 1, e.deltaX*unit/r.width, -e.deltaY*unit/r.height]);
  }, {passive:false, capture:true});

  // Consume the whole touch sequence. Only a completed single tap selects
  // a seed, even when the second finger arrives long after the first.
  let active = false, single = null, pinch = null;
  function fingers(touches) {
    if (touches.length !== 2) return null;
    const [a, b] = touches[0].identifier < touches[1].identifier ? touches : [touches[1], touches[0]];
    const vx = b.clientX-a.clientX, vy = b.clientY-a.clientY;
    const distance = Math.hypot(vx, vy);
    if (!distance) return null;
    const center = {clientX:(a.clientX+b.clientX)/2, clientY:(a.clientY+b.clientY)/2};
    return {center, distance, vx, vy};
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
    if (!next) {
      pinch = null;
    } else if (!pinch) {
      // Keep the same reference rectangle as equal units resizes the plot.
      const rect = plotRect();
      if (rect) pinch = {start:next, rect, center:point(next.center, rect), sx:1, sy:1};
    } else if (e.type === 'touchmove') {
      const [sx, sy] = pinchScales(pinch.start, next);
      const kx = sx / pinch.sx, ky = sy / pinch.sy;
      const center = point(next.center, pinch.rect);
      const [x, y] = pinch.center;
      navigate([kx, ky, x-kx*center[0], y-ky*center[1]]);
      Object.assign(pinch, {center, sx, sy});
    }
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
    zoom(safari.center, safari.scale/e.scale, e);
    safari.scale = e.scale;
  });
  element.addEventListener('gestureend', () => { safari = null; });
}
