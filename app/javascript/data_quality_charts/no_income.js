import { bar } from 'billboard.js'
import { escapeHtml, pointerCursor } from '../lib/report_charts.js'

export function chartConfig(data, ctx) {
  return {
    size: { height: 250 },
    data: {
      json: data.data,
      type: bar(),
      color: ctx.colors,
      ...pointerCursor,
    },
    axis: {
      x: { type: 'category', categories: data.labels },
      y: { padding: 0, min: 0, max: 100 },
    },
    tooltip: {
      contents: (d, _defaultTitleFormat, _defaultValueFormat, color) => tooltipHtml(d, color, data, ctx),
    },
    legend: { hide: true },
  }
}

function tooltipHtml(d, color, data, ctx) {
  let html = "<table class='bb-tooltip'><thead><tr><th>Percent</th><th>Clients</th></tr></thead><tbody>"
  for (let i = 0; i < d.length; i++) {
    const row = d[i]
    if (!row) continue

    const suffix = ctx.chart().internal.getTargetSelectorSuffix(row.id)
    html += `<tr class='bb-tooltip-name-${escapeHtml(suffix)}'>`
    html += `<td>${escapeHtml(row.value)}%</td>`
    html += `<td>${escapeHtml(data.counts[row.x])}</td>`
    html += '</tr>'
  }
  return html + '</tbody></table>'
}

export function drilldownUrl(supportUrl, point, _data, ctx) {
  const key = ctx.categories()[point.index]
  if (key == null) return null

  return supportUrl + `&metric=${encodeURIComponent(key.toLowerCase().replace(/ /g, '_').replace(/-/g, '_'))}`
}
