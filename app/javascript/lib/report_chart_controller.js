import { Controller } from "@hotwired/stimulus"
import { bb } from "billboard.js"
import { RESIZE_MANUAL, colorFor, drawWhenShown, openDrilldown, resizeWhenVisible } from "./report_charts.js"

// Base class for report chart controllers. A subclass sets `static kinds` (kind name to chart
// module) and `static fixedColors`, and may add values and `extraContext()` keys.
export default class ReportChartController extends Controller {
  static values = {
    kind: String,
    data: Object,
    supportUrl: String,
  }

  static kinds = {}

  static fixedColors = {}

  connect() {
    this.kind = this.constructor.kinds[this.kindValue]
    if (!this.kind) {
      console.warn(`Unknown ${this.identifier} kind: ${this.kindValue}`)
      return
    }

    const data = this.chartData()
    if (data.data == null) {
      this.showEmptyState()
    } else {
      this.drawChart(data)
    }
    this.removeLoading()
  }

  disconnect() {
    this.stopResizing?.()
    this.stopResizing = null
    this.cancelDraw?.()
    this.cancelDraw = null
    this.chart?.destroy()
    this.chart = null
    this.emptyState?.remove()
    this.emptyState = null
  }

  // Public so specs can click through the Stimulus API.
  followLink(point) {
    if (!this.supportUrlValue || !this.kind?.drilldownUrl) return

    const url = this.kind.drilldownUrl(this.supportUrlValue, point, this.chartData(), this.kindContext())
    if (url == null) return

    openDrilldown(url)
  }

  chartData() {
    if (!this.hasDataValue) return {}

    try {
      return this.dataValue
    } catch (error) {
      // Stimulus throws for a value that isn't a JSON object, such as null or an array.
      if (error instanceof TypeError) return {}
      throw error
    }
  }

  // `context` is taken by Stimulus.
  kindContext() {
    return {
      colors: this.colors,
      chart: () => this.chart,
      ...this.extraContext(),
    }
  }

  extraContext() {
    return {}
  }

  drawChart(data) {
    this.colors = colorFor({}, this.constructor.fixedColors)
    const config = this.kind.chartConfig(data, this.kindContext())
    this.cancelDraw = drawWhenShown(this.element, () => {
      this.chart = bb.generate({
        ...config,
        bindto: this.element,
        resize: RESIZE_MANUAL,
        data: { ...config.data, onclick: (point) => this.followLink(point) },
      })
      this.stopResizing = resizeWhenVisible(this.element, this.chart)
    })
  }

  showEmptyState() {
    const heading = document.createElement("h4")
    heading.className = "text-center"
    heading.textContent = "No Records Found"
    this.element.appendChild(heading)
    this.emptyState = heading
  }

  removeLoading() {
    this.element.querySelectorAll(".jLoading").forEach((el) => el.remove())
  }
}
