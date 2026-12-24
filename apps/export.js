// Both browser frontends produce a standalone vector drawing. Rasterize only
// for PNG. Printing the SVG lets the browser keep vector paths in Save as PDF.
async function exportFigure(svg, format, name) {
  const download = (href, ext) => {
    const link = document.createElement('a');
    link.download = name + '.' + ext;
    link.href = href;
    link.click();
  };
  if (format === 'SVG' || format === 'TikZ') {
    const tex = format === 'TikZ';
    const type = (tex ? 'text/plain' : 'image/svg+xml') + ';charset=utf-8';
    const url = URL.createObjectURL(new Blob([tex ? tikzFigure(svg) : svg], {type}));
    download(url, tex ? 'tex' : 'svg');
    setTimeout(() => URL.revokeObjectURL(url), 30000);
    return;
  }
  const image = new Image();
  // WebKit may route blob-backed images through its network process
  // even while offline. A data URL keeps the SVG decoder self-contained.
  image.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  await image.decode();
  if (format === 'PDF') {
    const style = document.createElement('style');
    style.textContent = `
      #print-figure { display:none }
      @media print {
        @page { margin: 10mm }
        body > :not(#print-figure) { display:none !important }
        body { margin:0 !important; background:white !important }
        #print-figure { display:block; width:100%; height:95vh; object-fit:contain }
      }`;
    image.id = 'print-figure';
    document.head.append(style);
    document.body.append(image);
    try { window.print(); }
    finally { image.remove(); style.remove(); }
    return;
  }
  const surface = document.createElement('canvas');
  surface.width = 2400;
  surface.height = Math.round(2400 * image.height / image.width);
  surface.getContext('2d').drawImage(image, 0, 0, surface.width, surface.height);
  download(surface.toDataURL('image/png'), 'png');
}
