// Maintained by hand: import and register each global controller here.

import { application } from "./application"

import DatepickerController from "./datepicker_controller.js"
application.register("datepicker", DatepickerController)

import StimulusSelectController from "./stimulus_select_controller.js"
application.register("stimulus-select", StimulusSelectController)

import InactiveSessionModalController from "./inactive_session_modal_controller.js"
application.register("inactive-session-modal", InactiveSessionModalController)

import BackgroundRenderController from "./background_render_controller.js"
application.register("background-render", BackgroundRenderController)

import FilterProjectsController from "./filter_projects_controller.js"
application.register("filter-projects", FilterProjectsController)

// TODO: this is only needed on some pages
import ChartLoaderController from "./chart_loader_controller.js"
application.register("chart-loader", ChartLoaderController)

import FormsController from "./forms_controller.js"
application.register("forms", FormsController)

import UnmergeFormController from "./unmerge_form_controller.js"
application.register("unmerge-form", UnmergeFormController)

import AjaxModalController from "./ajax_modal_controller.js"
application.register("ajax-modal", AjaxModalController)

import AjaxModalRedirectController from "./ajax_modal_redirect_controller.js"
application.register("ajax-modal-redirect", AjaxModalRedirectController)

import AjaxModalContentController from "./ajax_modal_content_controller.js"
application.register("ajax-modal-content", AjaxModalContentController)

import PollReplaceController from "./poll_replace_controller.js"
application.register("poll-replace", PollReplaceController)

import ClientLookupExportController from "./client_lookup_export_controller.js"
application.register("client-lookup-export", ClientLookupExportController)

import TableFilterController from "./table_filter_controller.js"
application.register("table-filter", TableFilterController)

import ClientTimelineChartController from "./client_timeline_chart_controller.js"
application.register("client-timeline-chart", ClientTimelineChartController)

import SiteMenuController from "./site_menu_controller.js"
application.register("site-menu", SiteMenuController)

import ConfirmChangeController from "./confirm_change_controller.js"
application.register("confirm-change", ConfirmChangeController)
