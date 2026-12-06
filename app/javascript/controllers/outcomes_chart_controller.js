import { Controller } from "@hotwired/stimulus"
import { bb } from "billboard.js"
import { RESIZE_MANUAL, colorFor, drawWhenShown, openDrilldown, resizeWhenVisible } from "../lib/report_charts.js"
import * as time from "../outcomes_charts/time.js"
import * as destination from "../outcomes_charts/destination.js"
import * as returns from "../outcomes_charts/returns.js"
import * as makeup from "../outcomes_charts/makeup.js"

const KINDS = { time, destination, returns, makeup }

const FIXED_COLORS = { All: "#288BEE" }

export default class extends Controller {
  static values = {
    kind: String,
    data: Object,
    supportUrl: String,
    legendSelector: String,
  }

  connect() {
    this.kind = KINDS[this.kindValue]
    if (!this.kind) {
      console.warn(`Unknown outcomes chart kind: ${this.kindValue}`)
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
    this.emptyHeading?.remove()
    this.emptyHeading = null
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
      legendSelector: this.hasLegendSelectorValue ? this.legendSelectorValue : undefined,
    }
  }

  drawChart(data) {
    this.colors = colorFor({}, FIXED_COLORS)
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
    this.emptyHeading = heading
  }

  removeLoading() {
    this.element.querySelectorAll(".jLoading").forEach((el) => el.remove())
  }
}
