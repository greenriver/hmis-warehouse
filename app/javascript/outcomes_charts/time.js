import { line } from "billboard.js"
import { format } from "d3"
import { escapeHtml } from "../lib/report_charts.js"

const LEGEND_TEMPLATE = (title, color) =>
  "<div style='display: inline-block;'><div class='d-flex mr-4'>" +
  `<div class='mt-2 mr-2' style='min-width: 10px; height: 10px; background-color:${escapeHtml(color)};'></div>&nbsp;</div>` +
  `<div>${escapeHtml(title)}</div></div></div>`

export function chartConfig(data, ctx) {
  const config = {
    data: {
      x: "x",
      columns: data.data,
      type: line(),
      color: ctx.colors,
    },
    tooltip: {
      contents: (d, defaultTitleFormat, _defaultValueFormat, color) =>
        tooltipHtml(d, defaultTitleFormat, color, data, ctx),
    },
    axis: {
      x: { type: "category", tick: { culling: { max: 8 } } },
      y: {
        tick: { count: 7, format: format(",.0f") },
        padding: 0,
        min: calcMin(data.data),
      },
    },
    grid: {
      x: { show: true, ticks: 4 },
      y: { show: true, ticks: 4 },
    },
    legend: { show: true, position: "bottom" },
    size: { height: 250 },
  }
  if (ctx.legendSelector) {
    config.legend.contents = { bindto: ctx.legendSelector, template: LEGEND_TEMPLATE }
  }
  return config
}

// The smaller of 0 and the lowest numeric value, so the axis can drop below 0.
function calcMin(columns) {
  const numbers = columns.flat().filter((el) => !isNaN(parseFloat(el)) && isFinite(el))
  return Math.min(0, ...numbers.map(Number))
}

function tooltipHtml(d, defaultTitleFormat, color, data, ctx) {
  const title = defaultTitleFormat(d[0].x)
  let html = "<table class='bb-tooltip'><thead>"
  html += `<tr><th colspan='4'>${escapeHtml(title)}</th></tr>`
  html += "<tr><th>Project</th><th>Average Days</th><th>Client Count</th></tr>"
  html += "</thead><tbody>"
  for (let i = 0; i < d.length; i++) {
    const row = d[i]
    if (!row) continue

    const suffix = ctx.chart().internal.getTargetSelectorSuffix(row.id)
    const count = data.support?.[title]?.[row.id]?.count
    html += `<tr class='bb-tooltip-name-${escapeHtml(suffix)}'>`
    html += `<td class='name'><svg><rect style='fill:${escapeHtml(color(row.id))}' width='10' height='10'></rect></svg>${escapeHtml(row.name)}</td>`
    html += `<td>${escapeHtml(row.value)}</td>`
    html += `<td>${escapeHtml(count)}</td>`
    html += "</tr>"
  }
  return html + "</tbody></table>"
}

export function drilldownUrl(supportUrl, point, data) {
  const month = data.labels[point.index + 1]
  return supportUrl + `&selected_project=${encodeURIComponent(point.name)}&month=${encodeURIComponent(month)}`
}
