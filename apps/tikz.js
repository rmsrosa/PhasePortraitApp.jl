// Translate the two browser renderers' own vector drawings to a standalone
// document. The SVG path library preserves Plotly's arcs and marker outlines.
function tikzFigure(svg) {
  const root = new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement;
  if (root.localName !== 'svg') throw Error('Invalid figure');
  // Isolate generated SVG from page styles while resolving transforms and clips.
  const host = document.createElement('div');
  host.style.cssText = 'position:fixed;left:0;top:0;visibility:hidden;pointer-events:none';
  host.attachShadow({mode:'closed'}).append(root);
  document.body.append(host);
  try {
    const lines = [
      '\\documentclass[tikz,border=0pt]{standalone}',
      '\\usetikzlibrary{svg.path}',
      '\\begin{document}',
      '\\begin{tikzpicture}[x=1pt,y=1pt,xscale=0.5,yscale=-0.5,line cap=round,line join=round,inner sep=0pt]',
      '\\clip (0,0) rectangle (800,800);'
    ];
    const num = n => Number(n.toFixed(3));
    const point = (x,y) => '(' + num(x) + ',' + num(y) + ')';
    const greek = [...'αβγδεζηθικλμνξπρςστυφχψωΓΔΘΛΞΠΣΥΦΨΩ'];
    const names = 'alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi pi rho varsigma sigma tau upsilon phi chi psi omega Gamma Delta Theta Lambda Xi Pi Sigma Upsilon Phi Psi Omega'.split(' ');
    // Never interpolate user-supplied markup or TeX commands into a label.
    const label = text => [...text].map(c => {
      if (c === '_') return '\\_';
      if (c === '−') return '-';
      const j = 'οΑΒΕΖΗΙΚΜΝΟΡΤΧ'.indexOf(c);
      if (j >= 0) return 'oABEZHIKMNOPTX'[j];
      const i = greek.indexOf(c);
      if (i >= 0) return '\\ensuremath{\\' + names[i] + '}';
      return /[a-zA-Z0-9 .+=(),:-]/.test(c) ? c : '?';
    }).join('');
    function color(css) {
      const [r,g,b,a] = (css.match(/[\d.]+/g) || []).map(Number);
      if (b === undefined || a === 0) return null;
      return '{rgb,255:red,' + r + ';green,' + g + ';blue,' + b + '}';
    }
    function draw(el) {
      if (!el.getCTM) return;  // Clip definitions are referenced by the owning group.
      const style = getComputedStyle(el);
      if (style.display === 'none' || +style.opacity === 0) return;
      const m = el.getCTM();
      const at = (x,y) => point(m.a*x + m.c*y + m.e, m.b*x + m.d*y + m.f);
      const rect = r => {
        const x = r.x.baseVal.value, y = r.y.baseVal.value;
        return at(x,y) + ' rectangle ' + at(x+r.width.baseVal.value, y+r.height.baseVal.value);
      };
      const id = el.getAttribute('clip-path')?.match(/#([^)"']+)/)?.[1];
      const clip = id && root.getElementById(id)?.querySelector('rect');
      if (clip) lines.push('\\begin{scope}', '\\clip ' + rect(clip) + ';');
      const fill = +style.fillOpacity ? color(style.fill) : null;
      const stroke = +style.strokeOpacity && parseFloat(style.strokeWidth) ? color(style.stroke) : null;
      const opts = [];
      if (fill) opts.push('fill=' + fill);
      if (stroke) opts.push('draw=' + stroke, 'line width=' + num(parseFloat(style.strokeWidth)/2) + 'pt');
      if (stroke && style.strokeDasharray !== 'none') {
        const dash = style.strokeDasharray.split(',').map(parseFloat);
        if (dash.length === 1) dash.push(dash[0]);
        opts.push('dash pattern=' + dash.map((d,i) => (i%2 ? 'off ' : 'on ') + num(d/2) + 'pt').join(' '));
      }
      let path;
      switch (el.localName) {
        case 'g':
          for (const child of el.children) draw(child);
          break;
        case 'rect':
          path = rect(el);
          break;
        case 'circle':
          path = at(el.cx.baseVal.value,el.cy.baseVal.value) + ' circle[radius=' + num(el.r.baseVal.value) + 'pt]';
          break;
        case 'polygon':
          path = Array.from(el.points, p => at(p.x,p.y)).join(' -- ') + ' -- cycle';
          break;
        case 'path': {
          const d = el.getAttribute('d');
          if (!d || !/^[MmLlHhVvCcSsQqTtAaZzEe0-9+.,\s-]+$/.test(d)) break;
          opts.push('cm={' + [m.a,m.b,m.c,m.d].map(num).join(',') + ',' + point(m.e,m.f) + '}');
          path = 'svg {' + d + '}';
          break;
        }
        case 'text': {
          if (!fill || !el.textContent) break;
          const pos = at(parseFloat(el.getAttribute('x')) || 0, parseFloat(el.getAttribute('y')) || 0);
          const anchor = {start:'base west', middle:'base', end:'base east'}[style.textAnchor] || 'base west';
          const size = num(parseFloat(style.fontSize)/2);
          const angle = num(-Math.atan2(m.b, m.a)*180/Math.PI);
          lines.push('\\node[anchor=' + anchor + ',rotate=' + angle + ',text=' + fill +
            ',font=\\fontsize{' + size + '}{' + size + '}\\selectfont] at ' + pos + ' {' + label(el.textContent) + '};');
          break;
        }
      }
      if (path && (fill || stroke)) lines.push('\\path[' + opts.join(',') + '] ' + path + ';');
      if (clip) lines.push('\\end{scope}');
    }
    for (const child of root.children) draw(child);
    lines.push('\\end{tikzpicture}', '\\end{document}', '');
    return lines.join('\n');
  } finally {
    host.remove();
  }
}
