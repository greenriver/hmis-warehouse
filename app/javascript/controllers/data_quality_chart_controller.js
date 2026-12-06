import { Controller } from "@hotwired/stimulus"
import { bb } from "billboard.js"
import { RESIZE_MANUAL, colorFor, drawWhenShown, openDrilldown, resizeWhenVisible } from "../lib/report_charts.js"
import * as bedCensus from "../data_quality_charts/bed_census.js"
import * as unitCensus from "../data_quality_charts/unit_census.js"
import * as completeness from "../data_quality_charts/completeness.js"
import * as income from "../data_quality_charts/income.js"
import * as noIncome from "../data_quality_charts/no_income.js"
import * as phDestination from "../data_quality_charts/ph_destination.js"
import * as timeToEnter from "../data_quality_charts/time_to_enter.js"
import * as timeToExit from "../data_quality_charts/time_to_exit.js"
import * as timeInProgram from "../data_quality_charts/time_in_program.js"

const KINDS = {
  bed_census: bedCensus,
  unit_census: unitCensus,
  completeness,
  income,
  no_income: noIncome,
  ph_destination: phDestination,
  time_to_enter: timeToEnter,
  time_to_exit: timeToExit,
  time_in_program: timeInProgram,
}

const GREY = 'rgb(228, 228, 228)'
const FIXED_COLORS = { Goal: GREY, Average: GREY, Target: GREY }

export default class extends Controller {
  static values = {
    kind: String,
    data: Object,
    supportUrl: String,
    projectId: Number,
  }

  connect() {
    this.kind = KINDS[this.kindValue]
    if (!this.kind) {
      console.warn(`Unknown data quality chart kind: ${this.kindValue}`)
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
      categories: () => (this.chart ? this.chart.categories() : []),
      projectId: this.hasProjectIdValue ? this.projectIdValue : undefined,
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
    const heading = document.createElement('h4')
    heading.className = 'text-center'
    heading.textContent = 'No Records Found'
    this.element.appendChild(heading)
    this.emptyState = heading
  }

  removeLoading() {
    this.element.querySelectorAll('.jLoading').forEach((el) => el.remove())
  }
}
