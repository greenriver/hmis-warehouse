import { line } from 'billboard.js'
import { escapeHtml } from '../lib/report_charts.js'

export function chartConfig(data, ctx) {
  const labels = data.labels
  return {
    size: { height: 350 },
    data: {
      json: data.data,
      type: line(),
      color: ctx.colors,
    },
    axis: {
      x: {
        type: 'category',
        categories: data.labels,
        tick: {
          show: false,
          rotate: 90,
          width: 72,
          culling: { max: 10 },
          format: (x) => labels[Math.round(x)],
        },
      },
      y: { padding: 0, min: 0 },
    },
    tooltip: { format: { name: (name) => escapeHtml(name) } },
  }
}
