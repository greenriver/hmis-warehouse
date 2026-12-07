import ReportChartController from "../lib/report_chart_controller.js"
import * as bedCensus from "../data_quality_charts/bed_census.js"
import * as completeness from "../data_quality_charts/completeness.js"
import * as income from "../data_quality_charts/income.js"
import * as noIncome from "../data_quality_charts/no_income.js"
import * as phDestination from "../data_quality_charts/ph_destination.js"
import * as timeToEnter from "../data_quality_charts/time_to_enter.js"
import * as timeInProgram from "../data_quality_charts/time_in_program.js"

const GREY = 'rgb(228, 228, 228)'

export default class extends ReportChartController {
  static values = {
    projectId: Number,
  }

  static kinds = {
    bed_census: bedCensus,
    unit_census: bedCensus,
    completeness,
    income,
    no_income: noIncome,
    ph_destination: phDestination,
    time_to_enter: timeToEnter,
    time_to_exit: timeToEnter,
    time_in_program: timeInProgram,
  }

  static fixedColors = { Goal: GREY, Average: GREY, Target: GREY }

  extraContext() {
    return {
      categories: () => (this.chart ? this.chart.categories() : []),
      projectId: this.hasProjectIdValue ? this.projectIdValue : undefined,
    }
  }
}
