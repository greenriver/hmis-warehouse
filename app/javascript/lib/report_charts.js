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

// Billboard's `resize` option. Its auto-resize redraws a chart while its panel is closed, at the
// wrong width, so resizing is left to resizeWhenVisible.
export const RESIZE_MANUAL = { auto: false }

// Resizes `chart` when `element`'s width changes while it is visible. The page's scrollbar can
// appear after a chart is drawn and narrow its column, and window resizes don't cover that.
// Returns a function that stops observing.
export function resizeWhenVisible(element, chart) {
  let lastWidth = element.offsetWidth
  const observer = new window.ResizeObserver(() => {
    const width = element.offsetWidth
    if (width > 0 && width !== lastWidth) chart.resize()
    if (width > 0) lastWidth = width
  })
  observer.observe(element)
  return () => observer.disconnect()
}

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
