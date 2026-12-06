import { bar, line } from 'billboard.js'
import { pointerCursor } from '../lib/report_charts.js'

const GROUPS = [
  'Complete',
  'Missing / Null',
  "Don't Know / Refused",
  'Not Collected',
  'Partial',
  'Anonymous',
  'No Exit Interview Completed',
]

// Reports that predate the columns key always had this fixed set.
const DEFAULT_COLUMNS = [
  'name', 'dob', 'ssn', 'race', 'ethnicity', 'gender', 'veteran', 'disabling_condition',
  'prior_living_situation', 'income_at_entry', 'income_at_exit', 'destination',
]

const METRIC_PREFIXES = {
  'Missing / Null': 'missing',
  "Don't Know / Refused": 'refused',
  'No Exit Interview Completed': 'no_interview',
  'Not Collected': 'not_collected',
  Partial: 'partial',
  Complete: 'complete',
}

export function chartConfig(data, ctx) {
  return {
    size: { height: 300 },
    data: {
      json: data.data,
      type: bar(),
      order: 'asc',
      groups: [GROUPS],
      color: ctx.colors,
      types: {
        Complete: bar(),
        'No Exit Interview Completed': bar(),
        'Not Collected': bar(),
        Partial: bar(),
        "Don't Know / Refused": bar(),
        'Missing / Null': bar(),
        Target: line(),
      },
      ...pointerCursor,
    },
    point: { show: false },
    line: { classes: ['data-quality__target-line'] },
    axis: {
      x: { type: 'category', categories: data.labels, tick: { rotate: 60, multiline: false } },
      range: { min: { y: -100 } },
      y: { padding: 0, max: 100 },
    },
    grid: { y: { lines: { value: 0 } } },
    tooltip: { format: { value: (v) => `${v}%` } },
  }
}

export function drilldownUrl(supportUrl, point, data, ctx) {
  const prefix = METRIC_PREFIXES[point.id]
  if (!prefix) return null

  const columns = data.columns || DEFAULT_COLUMNS
  const column = columns[point.x]
  return supportUrl + `&selected_project_id=${encodeURIComponent(ctx.projectId)}&method=project_completeness&metric=${prefix}&column=${encodeURIComponent(column)}`
}
