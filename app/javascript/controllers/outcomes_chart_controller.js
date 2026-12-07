import ReportChartController from "../lib/report_chart_controller.js"
import * as time from "../outcomes_charts/time.js"
import * as destination from "../outcomes_charts/destination.js"
import * as returns from "../outcomes_charts/returns.js"
import * as makeup from "../outcomes_charts/makeup.js"

export default class extends ReportChartController {
  static values = {
    legendSelector: String,
  }

  static kinds = { time, destination, returns, makeup }

  static fixedColors = { All: "#288BEE" }

  extraContext() {
    return {
      legendSelector: this.hasLegendSelectorValue ? this.legendSelectorValue : undefined,
    }
  }
}
