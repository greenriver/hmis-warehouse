import { bar } from "billboard.js"
import { escapeHtml } from "../lib/report_charts.js"

const PATTERN = ["#fb4d42", "#288be4", "#091f2f", "#58585b", "#9E788F", "#A4B494", "#F3B3A6", "#F18F01", "#E59F71", "#ACADBC", "#D0F1BF"]

export function chartConfig(data) {
  return {
    data: {
      columns: data.data,
      type: bar(),
    },
    axis: {
      x: { tick: { format: (i) => data.labels[i] } },
    },
    tooltip: {
      contents: (d, _defaultTitleFormat, _defaultValueFormat, color) => tooltipHtml(d, color, data),
    },
    padding: { left: 40 },
    color: { pattern: PATTERN },
  }
}

function tooltipHtml(d, color, data) {
  let html = "<table class='bb-tooltip'><thead>"
  html += "<tr><th>Time to Return</th><th>Clients</th><th>Destination prior to Return</th></tr>"
  html += "</thead><tbody>"
  for (let i = 0; i < d.length; i++) {
    const row = d[i]
    if (!row) continue

    html += "<tr>"
    html += `<td class='name'><svg><rect style='fill:${escapeHtml(color(row.id))}' width='10' height='10'></rect></svg>${escapeHtml(row.name)}</td>`
    html += `<td>${escapeHtml(row.value)}</td>`
    html += "<td class='text-left'>"
    for (const [name, count] of Object.entries(data.destinations?.[row.index] ?? {})) {
      html += `${escapeHtml(name)} (${escapeHtml(count)})<br />`
    }
    html += "</td></tr>"
  }
  return html + "</tbody></table>"
}

export function drilldownUrl(supportUrl, point, data) {
  const bucket = data.labels[point.index]
  return supportUrl + `&selected_project=${encodeURIComponent(point.name)}&bucket=${encodeURIComponent(bucket)}`
}
