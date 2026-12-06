import OutcomesChartController from "./controllers/outcomes_chart_controller.js"

// Entrypoint for the outcomes report pages.
// It assumes that `window.Stimulus` has been initialized by `application_esbuild.js`
if (window.Stimulus) {
  window.Stimulus.register("outcomes-chart", OutcomesChartController)
}
