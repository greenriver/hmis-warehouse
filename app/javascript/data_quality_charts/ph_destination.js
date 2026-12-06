import { bar, line } from 'billboard.js'
import { escapeHtml, pointerCursor } from '../lib/report_charts.js'

export function chartConfig(data, ctx) {
  return {
    size: { height: 250 },
    data: {
      json: data.data,
      type: bar(),
      color: ctx.colors,
      types: { Goal: line() },
      ...pointerCursor,
    },
    point: { show: false },
    line: { classes: ['data-quality__target-line'] },
    axis: {
      x: { type: 'category', categories: data.labels },
      y: { padding: 0, min: 0, max: 100 },
    },
    tooltip: { format: { name: (name) => escapeHtml(name), value: (v) => `${v}%` } },
  }
}

export function drilldownUrl(supportUrl, point, data) {
  const projectId = data.projects[point.name]
  return supportUrl + `&selected_project_id=${encodeURIComponent(projectId)}`
}
