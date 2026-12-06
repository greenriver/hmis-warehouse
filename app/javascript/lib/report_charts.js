const DEFAULT_PALETTE = ['#091f2f', '#fb4d42', '#288be4', '#d2d2d2']

// Returns a (series, d) => color function. Series named in `specials` get the fixed
// color given there; any other series takes the next palette color, in order of first use.
export function colorFor(colorMap = {}, specials = {}, palette = DEFAULT_PALETTE) {
  let nextColor = 0
  return (_series, d) => {
    const key = d !== null && typeof d === 'object' && d.id != null ? d.id : d
    if (Object.prototype.hasOwnProperty.call(specials, key)) return specials[key]

    if (colorMap[key] == null) {
      colorMap[key] = palette[nextColor]
      nextColor = (nextColor + 1) % palette.length
    }
    return colorMap[key]
  }
}

const ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }

export function escapeHtml(value) {
  return String(value ?? '').replace(/[&<>"']/g, (char) => ESCAPES[char])
}

export const pointerCursor = {
  onover: () => { setCursor('pointer') },
  onout: () => { setCursor('auto') },
}

function setCursor(cursor) {
  document.documentElement.style.cursor = cursor
  document.body.style.cursor = cursor
}

// Billboard's `resize` option. The default redraws only on window resize, which doesn't fire when
// the page's scrollbar appears after a chart is drawn and narrows its column; "parent" watches the
// chart's parent element with a ResizeObserver instead.
export const RESIZE_WITH_PARENT = { auto: 'parent' }

export function openDrilldown(url) {
  window.ajaxModalInstance.loadUrl(url)
}

// Calls `draw` once `element` is not inside a closed collapse panel. Billboard measures the
// container and caches legend text sizes when it generates a chart, and a hidden chart measures
// zero; flush() and window resizes don't re-measure either. Returns a function that cancels a
// pending draw.
export function drawWhenShown(element, draw) {
  const collapse = element.closest('.collapse:not(.show)')
  if (!collapse) {
    draw()
    return () => {}
  }

  let cancelNested = () => {}
  const handler = (event) => {
    if (event.target !== collapse) return

    collapse.removeEventListener('shown.bs.collapse', handler)
    cancelNested = drawWhenShown(element, draw)
  }
  collapse.addEventListener('shown.bs.collapse', handler)
  return () => {
    collapse.removeEventListener('shown.bs.collapse', handler)
    cancelNested()
  }
}
