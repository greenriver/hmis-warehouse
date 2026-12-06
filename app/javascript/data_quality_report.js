import DataQualityChartController from './controllers/data_quality_chart_controller.js'

// Entrypoint for the data quality report pages.
// It assumes that `window.Stimulus` has been initialized by `application_esbuild.js`
if (window.Stimulus) {
  window.Stimulus.register("data-quality-chart", DataQualityChartController)
}
