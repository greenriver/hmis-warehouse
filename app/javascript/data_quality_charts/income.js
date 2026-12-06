import { bar, line } from 'billboard.js'
import { pointerCursor } from '../lib/report_charts.js'

export function chartConfig(data, ctx) {
  return {
    size: { height: 250 },
    data: {
      json: data.data,
      type: bar(),
      color: ctx.colors,
      types: { 'This Project': bar(), Goal: line() },
      ...pointerCursor,
    },
    point: { show: false },
    line: { classes: ['data-quality__target-line'] },
    axis: {
      x: { type: 'category', categories: data.labels },
      y: { padding: 0, min: 0, max: 100 },
    },
    tooltip: { format: { value: (v) => `${v}%` } },
  }
}

export function drilldownUrl(supportUrl, point, data) {
  const x = data.labels[point.x]
  const suffix = x === '20% Increase' ? ' 20' : ''
  const key = point.name + suffix
  return supportUrl + `&metric=${encodeURIComponent(key.toLowerCase().replace(/ /g, '_').replace(/-/g, '_'))}`
}
