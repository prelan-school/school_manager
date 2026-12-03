/**
 * Opens the browser's print dialog for a full HTML document using a hidden
 * iframe (no pop-up blockers). "Save as PDF" in that dialog produces a
 * vector PDF with selectable text, which is better than raster html2canvas.
 */
export function printHtmlDocument(html: string): void {
  const iframe = document.createElement('iframe');
  iframe.setAttribute('aria-hidden', 'true');
  iframe.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0;';
  document.body.appendChild(iframe);

  const cleanup = () => setTimeout(() => iframe.remove(), 1000);
  iframe.onload = () => {
    const win = iframe.contentWindow;
    if (!win) return cleanup();
    win.addEventListener('afterprint', cleanup);
    win.focus();
    win.print();
  };
  iframe.srcdoc = html;
}
