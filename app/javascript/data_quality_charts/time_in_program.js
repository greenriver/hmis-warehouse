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
    },
    tooltip: { format: { name: (name) => escapeHtml(name) } },
  }
}

export function drilldownUrl(supportUrl, point, data) {
  const projectId = data.projects[point.name]
  if (projectId == null) return null

  const label = data.labels[point.index]
  const range = data.ranges[label]
  return supportUrl + `&selected_project_id=${encodeURIComponent(projectId)}&metric=${encodeURIComponent(range)}`
}
