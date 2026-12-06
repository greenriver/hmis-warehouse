import { pie } from "billboard.js"
import { format } from "d3"
import { escapeHtml } from "../lib/report_charts.js"

const PATTERN = ["#fb4d42", "#288be4", "#091f2f", "#58585b", "#9E788F", "#A4B494", "#F3B3A6", "#F18F01", "#E59F71", "#ACADBC", "#D0F1BF"]
const percent = format(".0%")

export function chartConfig(data) {
  return {
    size: { width: 500, height: 500 },
    data: {
      columns: data.data,
      type: pie(),
    },
    tooltip: {
      contents: (d, _defaultTitleFormat, _defaultValueFormat, color) => tooltipHtml(d, color, data),
    },
    pie: {
      label: { format: (value, ratio) => `${value} (${percent(ratio)})` },
    },
    color: { pattern: PATTERN },
  }
}

function tooltipHtml(d, color, data) {
  let html = "<table class='bb-tooltip' style='white-space: normal'><thead>"
  html += "<colgroup><col style='width: 150px' /><col style='width: 100px' /><col style='width: 250px' /></colgroup>"
  html += "<tr><th>Destination Group</th><th>Clients</th><th>Destinations</th></tr>"
  html += "</thead><tbody>"
  for (let i = 0; i < d.length; i++) {
    const row = d[i]
    if (!row) continue

    html += "<tr>"
    html += `<td class='name'><svg><rect style='fill:${escapeHtml(color(row.id))}' width='10' height='10'></rect></svg>${escapeHtml(row.name)}</td>`
    html += `<td>${escapeHtml(row.value)} (${escapeHtml(percent(row.ratio))})</td>`
    html += `<td class='text-left'>${destinationList(data, row.name)}</td>`
    html += "</tr>"
  }
  return html + "</tbody></table>"
}

function destinationList(data, name) {
  const destinations = data.support?.[name]?.detailed_destinations
  if (destinations == null) return ""

  const items = Object.entries(destinations).map(([key, count]) => `<li>${escapeHtml(key)} (${escapeHtml(count)})</li>`)
  return `<ul>${items.join("")}</ul>`
}

export function drilldownUrl(supportUrl, point) {
  return supportUrl + `&destination=${encodeURIComponent(point.id)}`
}
