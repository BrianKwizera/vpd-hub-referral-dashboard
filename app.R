# =============================================================================
#  VPD HUB REFERRAL DASHBOARD  (R Shiny)
#
#  Page 1  District level  <- form "vpd_hub_district_tool"
#  Page 2  Facility level  <- form "vpd_hub_facility_tool"
#
#  -----------------------------------------------------------------------------
#  HOW THE DATA IS LOADED  (read this first)
#  -----------------------------------------------------------------------------
#  The app can read its data from TWO places. You choose with DATA_SOURCE below.
#
#  A) DATA_SOURCE <- "file"    (default - good for testing)
#     Reads the CSV exports you downloaded from ONA, from the data/ folder.
#     Put the file names in DISTRICT_FILE and FACILITY_FILE.
#     If you replace the file with a newer export (same name) the dashboard picks
#     it up within a minute - no restart needed.
#
#  B) DATA_SOURCE <- "server"  (live - pulls straight from ONA)
#     1. In ONA click your profile -> "API Token" and copy the token.
#     2. Copy .Renviron.example to  .Renviron  in the app folder and fill in:
#            ONA_API_TOKEN=paste_your_token_here
#        (Restart R / the app after saving. Never paste the token into this file.
#         If you prefer a login instead, use ONA_USER=... and ONA_PASSWORD=... .)
#     3. Put the two data links in .Renviron too (kept out of the code on purpose):
#            DISTRICT_URL=https://<server>/api/v1/data/<FORM_ID>.csv
#            FACILITY_URL=https://<server>/api/v1/data/<FORM_ID>.csv
#        The form id is the _xform_id column of each form's export.
#        Test a link: while logged in to ONA, paste it in the browser - a CSV
#        should download. If it does, the app can read it too.
#     4. Change DATA_SOURCE to "server" and run the app again.
#
#  REFRESH TIME  (REFRESH_MINUTES)
#     Advised: 10 minutes. These are assessment visits (a handful per day), so
#     data does not change second by second. Every 10 minutes keeps the
#     dashboard current, is gentle on the ONA server, and is quick for users.
#     Use 5 minutes during an active supervision week, 30 when things are quiet.
#     Avoid anything under 2 minutes. The server is called once per interval for
#     ALL users together (not once per user), and the "Refresh now" button in the
#     top bar forces an immediate pull when someone needs it.
#
#  If the server link fails (no internet, bad token), the app keeps showing the
#  last good data and displays a warning at the top of the page.
#
#  PACKAGES:  install.packages(c("shiny","bslib","dplyr","tidyr","readr",
#                                "stringr","plotly","DT","httr","readxl"))   (bslib >= 0.6)
# =============================================================================

suppressPackageStartupMessages({
  library(shiny); library(bslib); library(dplyr); library(tidyr); library(readr)
  library(stringr); library(plotly); library(DT); library(httr)
})

# ------------------------------- 1. SETTINGS ----------------------------------

DATA_SOURCE <- "server"          # "file"  or  "server"

# Read the ONA credentials from the .Renviron file in THIS app folder, whatever
# folder R itself was started in (R only reads .Renviron automatically at startup).
if (file.exists(".Renviron")) readRenviron(".Renviron")

# --- A) local export files (used when DATA_SOURCE == "file") ------------------
DISTRICT_FILE <- "data/vpd_hub_district_tool_2026_12_13_20_41_18_421025.csv"
FACILITY_FILE <- "data/vpd_hub_facility_tool_2026_12_13_20_42_43_685330.csv"

# --- B) ONA server links (used when DATA_SOURCE == "server") ------------------
DISTRICT_URL <- Sys.getenv("DISTRICT_URL", "PUT_DISTRICT_URL_IN_.Renviron")
FACILITY_URL <- Sys.getenv("FACILITY_URL", "PUT_FACILITY_URL_IN_.Renviron")

ONA_TOKEN    <- Sys.getenv("ONA_API_TOKEN")   # set in .Renviron (see guide above)
ONA_USER     <- Sys.getenv("ONA_USER")        # optional alternative to the token
ONA_PASSWORD <- Sys.getenv("ONA_PASSWORD")

REFRESH_MINUTES <- 10            # how often the server is called (server mode)

# --- Target number of facilities (EPI sites per district) ---------------------
# Excel file with two columns: "District" (e.g. "Abim District", "Gulu City") and
# "EPI Sites". Replace the file (same name) to update the targets; restart the app.
TARGET_FILE <- "data/epi_sites_ug.xlsx"

# Only these districts count towards the target (the supervision districts from
# "Final National Supervisor teaming.xlsx"). One district per line, column "District".
# Add or remove lines to change the denominator; restart the app.
TARGET_DISTRICTS_FILE <- "data/target_districts.csv"

# Region of each district (columns "District" and "Region", region written as in the
# form, e.g. "Moroto_reg"). Used so the Region filter narrows the target too.
REGION_FILE <- "data/region_districts.xlsx"

# The form splits Kampala and Wakiso into divisions; the target list has them as
# one district. Divisions listed here are counted under their parent district.
TARGET_PARENT <- c(
  Central = "Kampala", Kawempe = "Kampala", Makindye = "Kampala", Nakawa = "Kampala", Rubaga = "Kampala",
  BusiroEast = "Wakiso", BusiroNorth = "Wakiso", KyandondoEast = "Wakiso", KyandondoNorth = "Wakiso",
  NansanaMunicipality = "Wakiso", Kiira = "Wakiso", EntebbeMunicipality = "Wakiso",
  MakindyeSabagabo = "Wakiso")

TZ_LOCAL <- "Africa/Kampala"

# The maps use free OpenStreetMap tiles (no account needed). plotly just insists that
# some value exists in MAPBOX_TOKEN, so we set a placeholder if you have none.
if (!nzchar(Sys.getenv("MAPBOX_TOKEN"))) Sys.setenv(MAPBOX_TOKEN = "not-needed-for-open-street-map")

# ----------------------- 2. WHAT THE FORMS CONTAIN ---------------------------
# Yes/No items shown in the indicator chart of each tool.
# (code in the form  =  label shown on the dashboard). Edit freely.

DISTRICT_YN <- c(
  hubcoord = "Hub coordinator designated",
  dispatch_log = "Specimen dispatch log in use",
  restrack = "VPD samples moved through hub system",
  hub_meeting = "Restrack / tracking system used",
  Were_laboratory_results_received_back = "Lab results received back (last quarter)",
  Has_the_district_met_hub_riders_the_last_quarter = "Met hub riders last quarter",
  dsfp_designated = "District surveillance focal person designated",
  dsfp_trained = "Laboratory focal person designated",
  n_hsd_fp = "DSFP trained in last 12 months",
  DSFP_and_HSDSFPs_access_to_the_eidsr = "DSFP / HSD focal persons access eIDSR",
  DSFP_and_HSDSFPs_have_access_to_the_ODK_companion_app = "Access to ODK companion app",
  Is_surveillance_performance_presented_to_the_DHT_during_review_meetings = "Performance presented to DHT",
  data_review = "DHT reviews VPD data monthly",
  data_action = "Data-review actions followed up"
)

FACILITY_YN <- c(
  sfp_designated = "Surveillance focal person designated",
  sfp_trained = "Focal person trained (last 12 months)",
  rider_known = "Knows hub rider and pick-up schedule",
  dispatch_log = "Dispatch log / specimen register in use",
  restrack_tracking_system = "Restrack / tracking system used",
  emr_in_use = "EMR / e-register used for VPD cases",
  device_ok = "Working device and power",
  imm_review = "Monthly immunization data review"
)

KNOW_COL <- "On_a_scale_of_10_rate_hw_knowledge_on_the_use_of_eidsr_and_e-registers"

DISTRICT_CHALLENGES <- c(
  orient = "Limited orientation on hub procedures", tracking = "Inadequate specimen tracking",
  coord = "Poor coordination with hub riders", docs = "Incomplete documentation",
  terrain = "Difficult terrain", turnover = "Staff turnover among focal persons",
  supplies = "Stock-outs of kits / cold chain", fuel = "No fuel / funds for supervision",
  other = "Other", none = "None")
DISTRICT_TOPICS <- c(
  VPD_case_identification_and_notification = "VPD case identification and notification",
  Case_investigation = "Case investigation",
  Specimen_collection_and_packaging = "Specimen collection and packaging",
  Specimen_transportation_through_the_hub_system = "Specimen transportation (hub system)",
  Documentation_requirements = "Documentation requirements",
  Laboratory_results_tracking = "Laboratory results tracking",
  Electronic_surveillance_tools = "Electronic surveillance tools",
  Immunization_data_management = "Immunization data management")
DISTRICT_CADRES <- c(
  Hub_Cordinator = "Hub Coordinator", Assistant_District_Health_Officer = "ADHO",
  District_Biostatistician = "District Biostatistician",
  District_Surveillance_Focal_Person = "District Surveillance Focal Person")
HUBFREQ <- c(daily = "Daily", multi = "2-3 times a week", weekly = "Once a week",
             irregular = "Irregular", unknown = "Not known")
RESULTS_FB <- c(all = "Yes, all specimens", some = "Some specimens", none = "No feedback")

FACILITY_GAPS <- c(
  no_cases = "Suspected cases not identified / notified", no_linelist = "Line list / register not updated",
  collection = "Wrong specimen type / date missing", packaging = "Poor packaging",
  coldchain = "No cold box / ice packs / thermometer", no_hub = "No link to hub rider",
  hublog = "Hub dispatch log not used", restrack = "Restrack not used for tracking",
  emr = "EMR / e-register not in use", device = "No functional device or network",
  immdata = "Immunization data gaps", turnover = "Trained staff transferred", none = "No gaps found")
FACILITY_TOPICS <- c(
  casedef = "Case definitions", notif = "Notification and investigation", collect = "Specimen collection",
  pack = "Packaging and cold chain", hub = "Hub referral and dispatch log",
  restrack = "Restrack and results tracking", eidsr = "eIDSR", emr = "EMR / e-register use",
  imm = "Immunization data capture")
FACILITY_MATERIALS <- c(
  stool_containers = "Stool containers", Blood_collection_tubes = "Blood collection tubes / kits",
  Specimen_carrier = "Specimen carrier", Ice_packs_ = "Ice packs")
MENTORED_CADRES <- c(Midwife = "Midwives", Nurse = "Nurses", HIA = "HIAs", Incharge = "In-charges",
                     Clinician = "Clinicians", Doctor = "Doctors", Lab_Technician = "Lab technicians")
LEVELS <- c(hc2 = "HC II", hc3 = "HC III", hc4 = "HC IV", gh = "General hospital",
            rrh = "Regional referral hospital", other = "Other")
OWNERSHIP <- c(gov = "Government", pnfp = "PNFP", pfp = "Private for profit")

REGION_LABELS <- c(
  Gulu_reg = "Gulu", Mbarara = "Mbarara", Mbale_reg = "Mbale", Hoima = "Hoima", Jinja_reg = "Jinja",
  Moroto_reg = "Moroto", Kabale = "Kabale", Lira_reg = "Lira", Greater_Kampala = "North Central",
  Mubende = "South Central", Soroti_reg = "Soroti", Kabarole = "Kabarole", Arua_reg = "Arua",
  Kampala = "Kampala", Wakiso = "Wakiso")


# ------------------------------ 3. LOADING DATA -------------------------------

read_export_text <- function(x, is_file) {
  readr::read_csv(if (is_file) x else I(x),
                  col_types = readr::cols(.default = readr::col_character()),
                  na = c("", "NA", "n/a"), show_col_types = FALSE, progress = FALSE)
}

fetch_server <- function(url) {
  if (grepl("PUT_", url, fixed = TRUE))
    stop("The server link has not been set yet (set DISTRICT_URL and FACILITY_URL in .Renviron).")
  cfg <- list(httr::timeout(60))
  if (nzchar(ONA_TOKEN) && !grepl("paste_your", ONA_TOKEN, fixed = TRUE)) {
    cfg <- c(cfg, list(httr::add_headers(Authorization = paste("Token", ONA_TOKEN))))
  } else if (nzchar(ONA_USER)) {
    cfg <- c(cfg, list(httr::authenticate(ONA_USER, ONA_PASSWORD)))
  } else {
    stop("No ONA credentials found. Set ONA_API_TOKEN in the .Renviron file.")
  }
  # ONA answers with a redirect to a ready-made CSV export on its file storage.
  # Follow it ourselves so the ONA token is NOT forwarded to the storage server
  # (the redirect link already carries its own temporary access key).
  resp <- do.call(httr::GET, c(list(url), cfg, list(httr::config(followlocation = 0L))))
  code <- httr::status_code(resp)
  if (code %in% c(301, 302, 303, 307, 308)) {
    resp <- httr::GET(httr::headers(resp)[["location"]], httr::timeout(60))
    code <- httr::status_code(resp)
  }
  if (code == 401) stop("ONA rejected the credentials (HTTP 401). Check the token in .Renviron.")
  if (code == 404) stop("Form not found or no access (HTTP 404). Check the form id in the link and ",
                        "that this ONA account can view the form.")
  httr::stop_for_status(resp)
  read_export_text(httr::content(resp, as = "text", encoding = "UTF-8"), is_file = FALSE)
}

load_dataset <- function(key) {
  if (DATA_SOURCE == "server") {
    fetch_server(if (key == "district") DISTRICT_URL else FACILITY_URL)
  } else {
    f <- if (key == "district") DISTRICT_FILE else FACILITY_FILE
    if (!file.exists(f)) stop(paste("File not found:", f))
    read_export_text(f, is_file = TRUE)
  }
}

# One cache shared by ALL users, so the server is hit once per interval.
.cache <- new.env()
refresh_every_min <- function() if (DATA_SOURCE == "server") REFRESH_MINUTES else 1

refresh_if_stale <- function(key, force = FALSE) {
  old <- .cache[[key]]
  wait <- if (!is.null(old) && !is.null(old$error)) 1 else refresh_every_min()   # retry failures after 1 min
  stale <- is.null(old) || force ||
    as.numeric(difftime(Sys.time(), old$attempt, units = "mins")) >= wait
  if (!stale) return(old)
  now <- Sys.time()
  res <- tryCatch(
    list(data = load_dataset(key), time = now, attempt = now, error = NULL),
    error = function(e) list(data = if (is.null(old)) NULL else old$data,
                             time = if (is.null(old)) NULL else old$time,
                             attempt = now, error = conditionMessage(e)))
  .cache[[key]] <- res
  res
}

# Matching key for district names: "Madi-Okollo District", "Madi_Okollo" -> "madiokollo"
dist_key <- function(x) sub("district$", "", gsub("[^a-z0-9]", "", tolower(x)))

load_targets <- function() {
  if (!file.exists(TARGET_FILE)) return(NULL)
  x <- readxl::read_excel(TARGET_FILE)
  out <- tibble(target_district = str_squish(sub("\\s*District$", "", x$District)),
         key = dist_key(x$District), epi_sites = suppressWarnings(as.numeric(x$`EPI Sites`))) |>
    filter(!is.na(key), key != "") |>
    group_by(key) |> summarise(target_district = first(target_district),
                               epi_sites = sum(epi_sites, na.rm = TRUE), .groups = "drop")
  if (file.exists(TARGET_DISTRICTS_FILE)) {
    keep <- dist_key(readr::read_csv(TARGET_DISTRICTS_FILE, show_col_types = FALSE)$District)
    missing <- setdiff(keep, out$key)
    if (length(missing)) warning("Target districts not found in the EPI sites file: ",
                                 paste(missing, collapse = ", "))
    out <- filter(out, key %in% keep)
  }
  out$region_lbl <- NA_character_
  if (file.exists(REGION_FILE)) {
    r <- readxl::read_excel(REGION_FILE)
    r <- tibble(key = dist_key(r$District), region = as.character(r$Region)) |>
      filter(!is.na(key), !is.na(region)) |> distinct(key, .keep_all = TRUE)
    out$region_lbl <- map_lbl(r$region[match(out$key, r$key)], REGION_LABELS)
    if (anyNA(out$region_lbl)) warning("No region found for: ",
                                       paste(out$target_district[is.na(out$region_lbl)], collapse = ", "))
  }
  out
}

# ----------------------------- 4. DATA PREPARATION ----------------------------

strip_groups <- function(df) {                       # "g_hub/hubcoord" -> "hubcoord"
  names(df) <- make.unique(str_replace(names(df), "^g_[^/]+/", ""))
  df
}
ensure_cols <- function(df, cols) {
  for (m in setdiff(cols, names(df))) df[[m]] <- NA_character_
  df
}
num <- function(x) suppressWarnings(as.numeric(x))
to_yn <- function(x) {
  x <- tolower(trimws(as.character(x)))
  ifelse(x %in% c("yes", "true", "1"), 1, ifelse(x %in% c("no", "false", "0"), 0, NA_real_))
}
parse_time <- function(x) as.POSIXct(substr(x, 1, 19), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
parse_day  <- function(x) as.Date(substr(x, 1, 10), format = "%Y-%m-%d")
map_lbl <- function(x, map) { out <- unname(map[as.character(x)]); ifelse(is.na(out), as.character(x), out) }
pretty_district <- function(x) str_squish(str_replace_all(x, "_", " "))

# A select-multiple can arrive as split columns (field/choice = TRUE/FALSE, like your
# export) OR as one column with space-separated choices. Both are handled here.
multi_flag <- function(d, field, choice) {
  split_col <- paste0(field, "/", choice)
  if (split_col %in% names(d)) return(tolower(d[[split_col]]) %in% c("true", "1", "yes"))
  if (field %in% names(d))
    return(str_detect(paste0(" ", dplyr::coalesce(d[[field]], ""), " "), fixed(paste0(" ", choice, " "))))
  rep(FALSE, nrow(d))
}
multi_counts <- function(d, field, choices, drop = character()) {
  codes <- setdiff(names(choices), drop)
  n <- vapply(codes, function(cd) sum(multi_flag(d, field, cd)), numeric(1))
  tibble(label = unname(choices[codes]), n = unname(n),
         pct = if (nrow(d) > 0) 100 * unname(n) / nrow(d) else NA_real_)
}
multi_labels <- function(d, field, choices, drop = character()) {
  if (nrow(d) == 0) return(character())
  codes <- setdiff(names(choices), drop)
  m <- matrix(vapply(codes, function(cd) multi_flag(d, field, cd), logical(nrow(d))),
              nrow = nrow(d), ncol = length(codes))
  apply(m, 1, function(r) paste(unname(choices[codes])[r], collapse = "; "))
}

extract_actions <- function(d, base) {     # repeat group action_repeat[k]/action ...
  idx <- suppressWarnings(as.integer(str_match(names(d), "^action_repeat\\[(\\d+)\\]/action$")[, 2]))
  idx <- sort(unique(idx[!is.na(idx)]))
  if (!length(idx) || nrow(d) == 0) return(tibble())
  getc <- function(nm) if (nm %in% names(d)) d[[nm]] else rep(NA_character_, nrow(d))
  bind_rows(lapply(idx, function(k)
    bind_cols(base, tibble(Action = getc(sprintf("action_repeat[%d]/action", k)),
                           Owner  = getc(sprintf("action_repeat[%d]/action_owner", k)),
                           Due    = getc(sprintf("action_repeat[%d]/action_due", k)))))) |>
    filter(!is.na(Action), Action != "")
}

common_fields <- function(d) {
  d$.row <- seq_len(nrow(d))      # pointer back to the raw export row (for the Full dataset tab)
  d$submitted <- dplyr::coalesce(parse_time(d[["_submission_time"]]), parse_time(d$end))
  d$date <- dplyr::coalesce(parse_day(d$report_date), as.Date(d$submitted))
  d$region_lbl <- map_lbl(d$region, REGION_LABELS)
  d$district_lbl <- pretty_district(d$district)
  d
}

prep_district <- function(raw) {
  d <- strip_groups(raw)
  d <- ensure_cols(d, c("_submission_time", "end", "report_date", "region", "district", "assessor_name",
    "assessor_phone", "Number_of_participants", "HSDSFPs_trained", "sub_county_supervisors", "hubfreq",
    "results_fb", "number_hsds", "number_hsds_designatedsfp", "facilities_district", "facilities_with_SFP",
    "Number_of_AFP_cases_investigated", "Number_of_Measles_cases_investigated",
    "Number_of_AFP_cases__on_eidsr", "Number_of_Measles_cases_on_eidsr", KNOW_COL, "n_emr",
    "chal_detail", "_location_latitude", "_location_longitude", names(DISTRICT_YN)))
  d <- common_fields(d)
  for (cd in names(DISTRICT_YN)) d[[paste0("yn_", cd)]] <- to_yn(d[[cd]])
  d$participants <- num(d$Number_of_participants)
  d$afp_inv <- num(d$Number_of_AFP_cases_investigated);  d$afp_eidsr <- num(d$Number_of_AFP_cases__on_eidsr)
  d$mea_inv <- num(d$Number_of_Measles_cases_investigated); d$mea_eidsr <- num(d$Number_of_Measles_cases_on_eidsr)
  d$afp_pct <- ifelse(!is.na(d$afp_inv) & d$afp_inv > 0, 100 * d$afp_eidsr / d$afp_inv, NA_real_)
  d$mea_pct <- ifelse(!is.na(d$mea_inv) & d$mea_inv > 0, 100 * d$mea_eidsr / d$mea_inv, NA_real_)
  d$know <- num(d[[KNOW_COL]])
  d$n_hsd <- num(d$number_hsds); d$n_hsd_sfp <- num(d$number_hsds_designatedsfp)
  d$n_fac <- num(d$facilities_district); d$n_fac_sfp <- num(d$facilities_with_SFP); d$n_fac_emr <- num(d$n_emr)
  d$lat <- num(d[["_location_latitude"]]); d$lon <- num(d[["_location_longitude"]])
  d$hubfreq_lbl <- map_lbl(d$hubfreq, HUBFREQ); d$results_fb_lbl <- map_lbl(d$results_fb, RESULTS_FB)
  d
}

prep_facility <- function(raw) {
  d <- strip_groups(raw)
  d <- ensure_cols(d, c("_submission_time", "end", "report_date", "region", "district", "facility_name",
    "facility_other", "facility_label", "facility_level", "ownership", "gps_lat", "gps_lon", "gps_acc",
    "assessor_name", "n_staff", "n_oriented", "n_mentored", "challenges_related_to_hub_functionality",
    names(FACILITY_YN), names(MENTORED_CADRES)))
  d <- common_fields(d)
  d$facility_lbl <- dplyr::coalesce(d$facility_label, d$facility_other, d$facility_name)
  parent <- unname(TARGET_PARENT[as.character(d$district)])
  d$target_key <- dist_key(dplyr::coalesce(parent, d$district))
  if (!is.null(TARGETS)) {          # same district names as the target list (e.g. "MasakaCity" -> "Masaka City")
    i <- match(d$target_key, TARGETS$key)
    d$district_lbl <- ifelse(is.na(i) | !is.na(parent), d$district_lbl, TARGETS$target_district[i])
  }
  d$level_lbl <- map_lbl(d$facility_level, LEVELS); d$own_lbl <- map_lbl(d$ownership, OWNERSHIP)
  for (cd in names(FACILITY_YN)) d[[paste0("yn_", cd)]] <- to_yn(d[[cd]])
  d$n_staff_n <- num(d$n_staff); d$n_oriented_n <- num(d$n_oriented); d$n_mentored_n <- num(d$n_mentored)
  d$lat <- num(d$gps_lat); d$lon <- num(d$gps_lon)
  for (cd in names(MENTORED_CADRES)) d[[paste0("men_", cd)]] <- num(d[[cd]])
  d
}

# Target list, read once at start-up (after the helpers above are defined)
TARGETS <- tryCatch(load_targets(), error = function(e) {
  warning("Could not read the target files: ", conditionMessage(e)); NULL })

# ------------------------------ 5. SMALL HELPERS ------------------------------

latest_per <- function(d, key)
  d |> arrange(desc(submitted)) |> group_by(across(all_of(key))) |> slice(1) |> ungroup()

period_filter <- function(d, period) {
  period <- if (is.null(period)) "all" else period
  cutoff <- switch(period, "7" = Sys.Date() - 7, "30" = Sys.Date() - 30, "90" = Sys.Date() - 90,
                   "year" = as.Date(format(Sys.Date(), "%Y-01-01")), NULL)
  if (is.null(cutoff)) d else filter(d, !is.na(date), date >= cutoff)
}
PERIODS <- c("All time" = "all", "Last 7 days" = "7", "Last 30 days" = "30",
             "Last 90 days" = "90", "This year" = "year")

yes_pct <- function(d, col) {
  v <- d[[col]]; if (is.null(v) || sum(!is.na(v)) == 0) NA_real_ else 100 * mean(v == 1, na.rm = TRUE)
}
ratio_pct <- function(a, b) { a <- sum(a, na.rm = TRUE); b <- sum(b, na.rm = TRUE); if (b > 0) 100 * a / b else NA_real_ }
fmt_pct <- function(x) if (length(x) == 0 || !is.finite(x)) "n/a" else paste0(round(x), "%")
fmt_num <- function(x, digits = 1) if (length(x) == 0 || !is.finite(x)) "n/a" else format(round(x, digits), big.mark = ",")
local_time <- function(x, fmt = "%d %b %Y %H:%M") format(x, fmt, tz = TZ_LOCAL)

indicator_summary <- function(d, items) {
  tibble(label = unname(items),
         pct = vapply(names(items), function(cd) yes_pct(d, paste0("yn_", cd)), numeric(1)),
         n = vapply(names(items), function(cd) sum(!is.na(d[[paste0("yn_", cd)]])), numeric(1)))
}

empty_plot <- function(msg = "No data for the current selection")
  plotly_empty(type = "scatter", mode = "markers") |>
  layout(title = list(text = msg, y = 0.5, font = list(size = 13, color = "#888")))

hbar <- function(labels, values, xlab = "", suffix = "%", color = "#1F4E78", colors = NULL, xmax = 118,
                 text = NULL) {
  keep <- !is.na(values)
  if (!any(keep)) return(empty_plot())
  if (is.null(text)) text <- paste0(round(values, 1), suffix)
  labels <- labels[keep]; values <- values[keep]; text <- text[keep]; if (!is.null(colors)) colors <- colors[keep]
  o <- order(values)        # smallest at the bottom, so the bars read largest -> smallest from the top
  labels <- labels[o]; values <- values[o]; text <- text[o]; if (!is.null(colors)) colors <- colors[o]
  plot_ly(x = values, y = factor(labels, levels = unique(labels)), type = "bar", orientation = "h",
          marker = list(color = if (is.null(colors)) color else colors),
          text = text, textposition = "outside", hoverinfo = "text",
          cliponaxis = FALSE) |>
    layout(xaxis = list(title = xlab, range = if (is.null(xmax)) NULL else c(0, xmax)),
           yaxis = list(title = "", automargin = TRUE), showlegend = FALSE,
           margin = list(l = 10, r = 30, t = 10, b = 40)) |>
    plotly::config(displayModeBar = FALSE)
}

plot_indicators <- function(d, items) {
  a <- indicator_summary(d, items); hbar(a$label, a$pct, xlab = "% answering yes")
}
plot_multi <- function(d, field, choices, drop = character(), color = "#1F4E78", pct = TRUE) {
  a <- multi_counts(d, field, choices, drop)
  if (pct) hbar(a$label, a$pct, xlab = "% of assessments", color = color)
  else hbar(a$label, a$n, xlab = "Count", suffix = "", color = color, xmax = NULL)
}
plot_counts <- function(labels, color = "#1F4E78") {
  labels <- labels[!is.na(labels)]
  if (!length(labels)) return(empty_plot())
  a <- as.data.frame(table(labels), stringsAsFactors = FALSE)
  hbar(a$labels, a$Freq, xlab = "Assessments", suffix = "", color = color, xmax = NULL)
}
plot_map <- function(d, name_col) {
  m <- d |> filter(is.finite(lat), is.finite(lon), lat > -2, lat < 5, lon > 29, lon < 36)   # Uganda box
  if (!nrow(m)) return(empty_plot("No GPS points to show"))
  m$hover <- paste0("<b>", m[[name_col]], "</b><br>Assessed: ", format(m$date, "%d %b %Y"),
                    "<br>Supervisor: ", dplyr::coalesce(m$assessor_name, "n/a"))
  plot_mapbox(m, lat = ~lat, lon = ~lon, text = ~hover, hoverinfo = "text", mode = "markers",
              marker = list(size = 13, color = "#1F4E78")) |>
    layout(mapbox = list(style = "open-street-map", zoom = 5.6, center = list(lon = 32.4, lat = 1.4)),
           margin = list(l = 0, r = 0, t = 0, b = 0), showlegend = FALSE) |>
    plotly::config(displayModeBar = FALSE)
}

# ---- facilities reached vs target (EPI sites) ----------------------------------
# f = filtered facility data; sel_keys = target keys of the districts picked in the
# District filter (empty = all districts in the target list).
coverage <- function(f, sel_keys = character(), sel_regions = character()) {
  if (is.null(TARGETS)) return(NULL)
  t <- TARGETS
  if (length(sel_regions)) t <- filter(t, region_lbl %in% sel_regions)
  if (length(sel_keys))    t <- filter(t, key %in% sel_keys)
  reached <- f |> filter(!is.na(facility_lbl), facility_lbl != "") |>
    distinct(target_key, facility_lbl) |> count(target_key, name = "reached")
  by_dist <- t |> left_join(reached, by = c(key = "target_key")) |>
    mutate(reached = dplyr::coalesce(reached, 0L),
           pct = ifelse(epi_sites > 0, 100 * reached / epi_sites, NA_real_))
  list(by_dist = by_dist, reached = sum(by_dist$reached), target = sum(by_dist$epi_sites),
       unmatched = sum(reached$reached[!reached$target_key %in% TARGETS$key]),
       all = !length(sel_keys) && !length(sel_regions), regions = sel_regions)
}

plot_coverage_donut <- function(cv) {
  if (is.null(cv)) return(empty_plot(paste("Target file not found:", TARGET_FILE)))
  if (cv$target <= 0) return(empty_plot("No target for the selected districts"))
  left <- max(cv$target - cv$reached, 0)
  plot_ly(labels = c("Reached", "Not yet reached"), values = c(cv$reached, left),
          type = "pie", hole = 0.68, sort = FALSE, direction = "clockwise",
          marker = list(colors = c("#2E7D32", "#E0E0E0")),
          textinfo = "value", textposition = "outside",
          hovertemplate = "%{label}: %{value:,} facilities<extra></extra>") |>
    layout(showlegend = TRUE, legend = list(orientation = "h", x = 0.5, xanchor = "center", y = -0.05),
           margin = list(l = 20, r = 20, t = 20, b = 20),
           annotations = list(list(
             text = sprintf("<b style='font-size:30px'>%s</b><br>%s of %s<br>EPI sites",
                            fmt_pct_1(100 * cv$reached / cv$target),
                            format(cv$reached, big.mark = ","), format(cv$target, big.mark = ",")),
             showarrow = FALSE, x = 0.5, y = 0.5, font = list(size = 13)))) |>
    plotly::config(displayModeBar = FALSE)
}

plot_coverage_by_district <- function(cv) {
  if (is.null(cv)) return(empty_plot(paste("Target file not found:", TARGET_FILE)))
  a <- cv$by_dist |> filter(!is.na(pct))                 # every target district, 0% included
  if (!nrow(a)) return(empty_plot("None of the selected districts is a target district"))
  hbar(a$target_district, a$pct, xlab = "% of EPI sites reached", color = "#2E7D32",
       xmax = max(110, max(a$pct) * 1.25),
       text = sprintf("%s (%d/%s)", fmt_pct_1v(a$pct), a$reached, format(a$epi_sites, big.mark = ",")))
}
fmt_pct_1  <- function(x) if (length(x) == 0 || !is.finite(x)) "n/a" else paste0(format(round(x, 1), nsmall = 1), "%")
fmt_pct_1v <- function(x) ifelse(is.finite(x), paste0(format(round(x, 1), nsmall = 1, trim = TRUE), "%"), "n/a")

plain_dt <- function(df)
  datatable(df, rownames = FALSE, filter = "top", options = list(pageLength = 10, scrollX = TRUE))

# ----------------------------------- 6. UI ------------------------------------

vb <- function(id, title, theme = "primary") value_box(title = title, value = textOutput(id), theme = theme)
plot_card <- function(title, id, height = "300px", width_note = NULL)
  card(card_header(title), plotlyOutput(id, height = height), full_screen = TRUE)
sel <- function(id, label) selectizeInput(id, label, choices = NULL, multiple = TRUE,
                                          options = list(placeholder = "All"))

ui <- page_navbar(
  title = "VPD Hub Referral Dashboard",
  theme = bs_theme(version = 5, primary = "#1F4E78"),
  fillable = FALSE,

  # ------------------------------ PAGE 1: DISTRICT ----------------------------
  nav_panel("District level",
    uiOutput("d_banner"),
    card(card_body(layout_columns(col_widths = c(3, 3, 3, 3),
      sel("d_region", "Region"), sel("d_district", "District"),
      selectInput("d_period", "Assessment period", PERIODS),
      div(checkboxInput("d_latest", "Latest assessment per district only", TRUE),
          downloadButton("d_download", "Download summary table", class = "btn-sm"))))),
    layout_columns(col_widths = c(3, 3, 3, 3),
      vb("d_refreshed", "Last refreshed", "light"), vb("d_vb1", "Districts assessed"),
      vb("d_vb3", "Hub coordinator designated"), vb("d_vb4", "Specimen dispatch log in use")),
    layout_columns(col_widths = c(3, 3, 3, 3),
      vb("d_vb5", "AFP cases on eIDSR", "secondary"), vb("d_vb6", "Measles cases on eIDSR", "secondary"),
      vb("d_vb7", "Health-worker eIDSR knowledge (/10)", "secondary"), vb("d_vb8", "Participants trained", "secondary")),
    layout_columns(col_widths = c(6, 6),
      plot_card("Yes/No indicators: % of assessments answering yes", "d_ind", "420px"),
      plot_card("Main challenges with specimen referral", "d_chal", "420px")),
    layout_columns(col_widths = c(4, 4, 4),
      plot_card("Capacity coverage across selected districts", "d_cap"),
      plot_card("AFP and measles cases: investigated vs on eIDSR", "d_eidsr"),
      plot_card("Training topics covered", "d_topics")),
    layout_columns(col_widths = c(4, 4, 4),
      plot_card("How often the reference lab collects samples", "d_freq"),
      plot_card("Lab result feedback to the district", "d_fb"),
      plot_card("Cadres of participants trained", "d_cadres")),
    plot_card("Districts assessed", "d_map", "450px"),
    navset_card_tab(title = "Records",
      nav_panel("Submissions (latest first)", DTOutput("d_table")),
      nav_panel("Priority actions agreed with DHT", DTOutput("d_actions")),
      nav_panel("Challenge details", DTOutput("d_chal_tbl")),
      nav_panel("Full dataset",
        div(class = "mb-2",
          downloadButton("d_dl_filtered", "Download filtered dataset (CSV)", class = "btn-sm btn-primary"),
          downloadButton("d_dl_all", "Download all data (CSV)", class = "btn-sm")),
        p(class = "text-muted small", "Every column of the district export for the records matching the filters above. ",
          "'Download all data' ignores the filters and exports everything on the server."),
        DTOutput("d_raw")))
  ),

  # ------------------------------ PAGE 2: FACILITY ----------------------------
  nav_panel("Facility level",
    uiOutput("f_banner"),
    card(card_body(layout_columns(col_widths = c(2, 2, 2, 2, 2, 2),
      sel("f_region", "Region"), sel("f_district", "District"), sel("f_level", "Facility level"),
      sel("f_own", "Ownership"), selectInput("f_period", "Assessment period", PERIODS),
      div(checkboxInput("f_latest", "Latest assessment per facility only", TRUE),
          downloadButton("f_download", "Download summary table", class = "btn-sm"))))),
    layout_columns(col_widths = c(3, 3, 3, 3),
      vb("f_refreshed", "Last refreshed", "light"), vb("f_vb1", "Facilities assessed"),
      vb("f_vb3", "Health workers oriented on hub procedures"), vb("f_vb4", "Health workers mentored")),
    layout_columns(col_widths = c(3, 3, 3, 3),
      vb("f_vb5", "Surveillance focal person designated", "secondary"),
      vb("f_vb6", "Dispatch log / register in use", "secondary"),
      vb("f_vb7", "Knows hub rider and schedule", "secondary"), vb("f_vb8", "EMR / e-register in use", "secondary")),
    layout_columns(col_widths = c(5, 7),
      card(card_header("Facilities reached (target = EPI sites)"),
           plotlyOutput("f_cov_donut", height = "380px"), uiOutput("f_cov_note"), full_screen = TRUE),
      card(card_header("% of EPI sites reached by district"),
           div(style = "max-height:420px; overflow-y:auto;", uiOutput("f_cov_dist_ui")), full_screen = TRUE)),
    layout_columns(col_widths = c(6, 6),
      plot_card("Yes/No indicators: % of facilities answering yes", "f_ind", "420px"),
      plot_card("Gaps found", "f_gaps", "420px")),
    layout_columns(col_widths = c(6, 6),
      plot_card("Specimen collection materials available", "f_mat"),
      plot_card("Topics mentored", "f_topics")),
    layout_columns(col_widths = c(4, 8),
      plot_card("Health workers mentored by cadre", "f_cadres", "420px"),
      plot_card("Facilities assessed", "f_map", "420px")),
    navset_card_tab(title = "Records",
      nav_panel("Submissions (latest first)", DTOutput("f_table")),
      nav_panel("Actions agreed with facility", DTOutput("f_actions")),
      nav_panel("Hub functionality challenges", DTOutput("f_chal_tbl")),
      nav_panel("Full dataset",
        div(class = "mb-2",
          downloadButton("f_dl_filtered", "Download filtered dataset (CSV)", class = "btn-sm btn-primary"),
          downloadButton("f_dl_all", "Download all data (CSV)", class = "btn-sm")),
        p(class = "text-muted small", "Every column of the facility export for the records matching the filters above. ",
          "'Download all data' ignores the filters and exports everything on the server."),
        DTOutput("f_raw")))
  ),

  nav_spacer(),
  nav_item(actionButton("refresh_now", "Refresh now", class = "btn-sm btn-light"))
)

# --------------------------------- 7. SERVER ----------------------------------

server <- function(input, output, session) {

  # ---- shared data store: filled from the cache every minute ------------------
  store <- reactiveValues(district = NULL, facility = NULL)
  sync_store <- function(force = FALSE) {
    for (key in c("district", "facility")) {
      e <- refresh_if_stale(key, force)
      cur <- isolate(store[[key]])
      if (is.null(cur) || !identical(cur$time, e$time) || !identical(cur$error, e$error)) store[[key]] <- e
    }
  }
  observe({ invalidateLater(60 * 1000); sync_store() })   # cheap local check; server only called when stale
  observeEvent(input$refresh_now, {
    sync_store(force = TRUE)
    showNotification("Data refreshed.", type = "message", duration = 3)
  }, ignoreInit = TRUE)

  banner <- function(key, what) {
    e <- store[[key]]
    if (is.null(e)) return(div(class = "text-muted small mb-2", "Loading data..."))
    if (!is.null(e$error)) div(class = "alert alert-warning py-2 mb-2",
      strong(paste("Could not load", what, "data: ")), e$error,
      if (!is.null(e$data)) " Showing the last successful load.")
  }
  output$d_banner <- renderUI(banner("district", "district"))
  output$f_banner <- renderUI(banner("facility", "facility"))

  last_refreshed <- function(key) {
    e <- store[[key]]
    if (is.null(e) || is.null(e$time)) "Loading..." else local_time(e$time, "%d %b %Y, %H:%M")
  }
  output$d_refreshed <- renderText(last_refreshed("district"))
  output$f_refreshed <- renderText(last_refreshed("facility"))

  district_df <- reactive({ e <- store$district; req(e, e$data); prep_district(e$data) })
  facility_df <- reactive({ e <- store$facility; req(e, e$data); prep_facility(e$data) })

  # ---- filter choices ----------------------------------------------------------
  upd <- function(id, values) updateSelectizeInput(session, id, choices = sort(unique(na.omit(values))),
                                                   selected = isolate(input[[id]]))
  observe({ upd("d_region", district_df()$region_lbl) })
  observe({ d <- district_df(); if (length(input$d_region)) d <- filter(d, region_lbl %in% input$d_region)
            upd("d_district", d$district_lbl) })
  # facility filters also list the supervision districts/regions not yet visited
  observe({ f <- facility_df(); upd("f_region", c(f$region_lbl, TARGETS$region_lbl))
            upd("f_level", f$level_lbl); upd("f_own", f$own_lbl) })
  observe({ f <- facility_df(); t <- TARGETS
            if (length(input$f_region)) { f <- filter(f, region_lbl %in% input$f_region)
                                          if (!is.null(t)) t <- filter(t, region_lbl %in% input$f_region) }
            upd("f_district", c(f$district_lbl, t$target_district)) })

  d_f <- reactive({
    d <- district_df()
    if (length(input$d_region))   d <- filter(d, region_lbl %in% input$d_region)
    if (length(input$d_district)) d <- filter(d, district_lbl %in% input$d_district)
    d <- period_filter(d, input$d_period)
    if (isTRUE(input$d_latest)) d <- latest_per(d, "district_lbl")
    d
  })
  f_f <- reactive({
    f <- facility_df()
    if (length(input$f_region))   f <- filter(f, region_lbl %in% input$f_region)
    if (length(input$f_district)) f <- filter(f, district_lbl %in% input$f_district)
    if (length(input$f_level))    f <- filter(f, level_lbl %in% input$f_level)
    if (length(input$f_own))      f <- filter(f, own_lbl %in% input$f_own)
    f <- period_filter(f, input$f_period)
    if (isTRUE(input$f_latest)) f <- latest_per(f, c("district_lbl", "facility_lbl"))
    f
  })

  # ============================ PAGE 1: DISTRICT ================================
  output$d_vb1 <- renderText(n_distinct(d_f()$district_lbl))
  output$d_vb3 <- renderText(fmt_pct(yes_pct(d_f(), "yn_hubcoord")))
  output$d_vb4 <- renderText(fmt_pct(yes_pct(d_f(), "yn_dispatch_log")))
  output$d_vb5 <- renderText({ d <- d_f(); fmt_pct(ratio_pct(d$afp_eidsr, d$afp_inv)) })
  output$d_vb6 <- renderText({ d <- d_f(); fmt_pct(ratio_pct(d$mea_eidsr, d$mea_inv)) })
  output$d_vb7 <- renderText(fmt_num(mean(d_f()$know, na.rm = TRUE)))
  output$d_vb8 <- renderText(fmt_num(sum(d_f()$participants, na.rm = TRUE), 0))

  output$d_ind   <- renderPlotly(plot_indicators(d_f(), DISTRICT_YN))
  output$d_chal  <- renderPlotly(plot_multi(d_f(), "challenges", DISTRICT_CHALLENGES, drop = "none", color = "#C62828"))
  output$d_topics <- renderPlotly(plot_multi(d_f(), "Topics_covered", DISTRICT_TOPICS, color = "#00796B"))
  output$d_cadres <- renderPlotly(plot_multi(d_f(), "Cadres_of_participants_trained", DISTRICT_CADRES, color = "#6A1B9A"))
  output$d_freq <- renderPlotly(plot_counts(d_f()$hubfreq_lbl, "#1F4E78"))
  output$d_fb   <- renderPlotly(plot_counts(d_f()$results_fb_lbl, "#EF6C00"))
  output$d_map  <- renderPlotly(plot_map(d_f(), "district_lbl"))

  output$d_cap <- renderPlotly({
    d <- d_f()
    hbar(c("Health sub-districts with focal person", "Facilities with focal person", "Facilities using EMR / e-registers"),
         c(ratio_pct(d$n_hsd_sfp, d$n_hsd), ratio_pct(d$n_fac_sfp, d$n_fac), ratio_pct(d$n_fac_emr, d$n_fac)),
         xlab = "% (sum across selected districts)", color = "#00796B")
  })
  output$d_eidsr <- renderPlotly({
    d <- d_f()
    if (nrow(d) == 0) return(empty_plot())
    a <- tibble(disease = c("AFP", "Measles"),
                inv = c(sum(d$afp_inv, na.rm = TRUE), sum(d$mea_inv, na.rm = TRUE)),
                eidsr = c(sum(d$afp_eidsr, na.rm = TRUE), sum(d$mea_eidsr, na.rm = TRUE)))
    plot_ly(a, x = ~disease, y = ~inv, type = "bar", name = "Investigated", marker = list(color = "#1F4E78")) |>
      add_trace(y = ~eidsr, name = "On eIDSR", marker = list(color = "#2E7D32")) |>
      layout(barmode = "group", xaxis = list(title = ""), yaxis = list(title = "Cases"),
             legend = list(orientation = "h"), margin = list(t = 10)) |> plotly::config(displayModeBar = FALSE)
  })

  d_table_df <- reactive({
    d_f() |> arrange(desc(submitted)) |>
      transmute(Submitted = local_time(submitted), Region = region_lbl, District = district_lbl,
                Supervisor = assessor_name, Participants = participants,
                `eIDSR knowledge /10` = know,
                `AFP on eIDSR %` = round(afp_pct), `Measles on eIDSR %` = round(mea_pct))
  })
  output$d_table <- renderDT(plain_dt(d_table_df()))
  output$d_download <- downloadHandler(
    filename = function() paste0("district_assessments_", Sys.Date(), ".csv"),
    content = function(file) readr::write_csv(d_table_df(), file))
  output$d_actions <- renderDT({
    d <- d_f() |> arrange(desc(submitted))
    a <- extract_actions(d, tibble(Date = d$date, District = d$district_lbl))
    if (!nrow(a)) a <- tibble(Message = "No priority actions recorded for this selection")
    datatable(a, rownames = FALSE, filter = "top", options = list(pageLength = 10, scrollX = TRUE))
  })
  output$d_chal_tbl <- renderDT({
    d <- d_f() |> arrange(desc(submitted))
    datatable(tibble(Date = d$date, District = d$district_lbl,
                     Challenges = multi_labels(d, "challenges", DISTRICT_CHALLENGES, drop = "none"),
                     Details = d$chal_detail, `Other challenges (3.9)` = d$Any_challanges),
              rownames = FALSE, filter = "top", options = list(pageLength = 10, scrollX = TRUE))
  })

  # ---- full dataset (all export columns) + downloads ----------------------------
  raw_view <- function(key, prepared) {
    p <- prepared |> arrange(desc(submitted))
    store[[key]]$data[p$.row, , drop = FALSE]
  }
  d_raw_df <- reactive(raw_view("district", d_f()))
  output$d_raw <- renderDT(datatable(d_raw_df(), rownames = FALSE, filter = "top",
                                     options = list(pageLength = 10, scrollX = TRUE)))
  output$d_dl_filtered <- downloadHandler(
    filename = function() paste0("district_dataset_filtered_", Sys.Date(), ".csv"),
    content = function(file) readr::write_csv(d_raw_df(), file, na = ""))
  output$d_dl_all <- downloadHandler(
    filename = function() paste0("district_dataset_all_", Sys.Date(), ".csv"),
    content = function(file) readr::write_csv(store$district$data, file, na = ""))

  # ============================ PAGE 2: FACILITY ================================
  output$f_vb1 <- renderText(nrow(f_f()))
  output$f_vb3 <- renderText({ f <- f_f(); fmt_pct(ratio_pct(f$n_oriented_n, f$n_staff_n)) })
  output$f_vb4 <- renderText(fmt_num(sum(f_f()$n_mentored_n, na.rm = TRUE), 0))
  output$f_vb5 <- renderText(fmt_pct(yes_pct(f_f(), "yn_sfp_designated")))
  output$f_vb6 <- renderText(fmt_pct(yes_pct(f_f(), "yn_dispatch_log")))
  output$f_vb7 <- renderText(fmt_pct(yes_pct(f_f(), "yn_rider_known")))
  output$f_vb8 <- renderText(fmt_pct(yes_pct(f_f(), "yn_emr_in_use")))

  # ---- facilities reached vs EPI-site target -------------------------------------
  f_cov <- reactive({
    keys <- if (length(input$f_district))
      unique(c(dist_key(input$f_district),
               facility_df()$target_key[facility_df()$district_lbl %in% input$f_district])) else character()
    coverage(f_f(), keys, input$f_region)
  })
  output$f_cov_donut <- renderPlotly(plot_coverage_donut(f_cov()))
  output$f_cov_note <- renderUI({
    cv <- f_cov(); if (is.null(cv)) return(NULL)
    div(class = "text-muted small px-3 pb-2",
      if (cv$all) sprintf("Target: EPI sites in the %d supervision districts.", nrow(cv$by_dist))
      else sprintf("Target: EPI sites in %d supervision district(s) matching the Region/District filter.",
                   nrow(cv$by_dist)),
      if (cv$unmatched > 0) sprintf(" %d facilities assessed outside these districts are not counted.",
                                    cv$unmatched))
  })
  output$f_cov_dist_ui <- renderUI({
    cv <- f_cov()
    n <- if (is.null(cv)) 1 else nrow(cv$by_dist)
    plotlyOutput("f_cov_dist", height = paste0(max(300, 28 * n), "px"))
  })
  output$f_cov_dist <- renderPlotly(plot_coverage_by_district(f_cov()))

  output$f_ind   <- renderPlotly(plot_indicators(f_f(), FACILITY_YN))
  output$f_gaps  <- renderPlotly(plot_multi(f_f(), "gaps", FACILITY_GAPS, drop = "none", color = "#C62828"))
  output$f_mat   <- renderPlotly(plot_multi(f_f(), "k_stool", FACILITY_MATERIALS, color = "#00796B"))
  output$f_topics <- renderPlotly(plot_multi(f_f(), "topics_mentored", FACILITY_TOPICS, color = "#6A1B9A"))
  output$f_map <- renderPlotly(plot_map(f_f(), "facility_lbl"))
  output$f_cadres <- renderPlotly({
    f <- f_f()
    tot <- vapply(names(MENTORED_CADRES), function(cd) sum(f[[paste0("men_", cd)]], na.rm = TRUE), numeric(1))
    hbar(unname(MENTORED_CADRES), unname(tot), xlab = "Health workers mentored", suffix = "",
         color = "#1F4E78", xmax = NULL)
  })

  f_table_df <- reactive({
    f_f() |> arrange(desc(submitted)) |>
      transmute(Submitted = local_time(submitted), Region = region_lbl, District = district_lbl,
                Facility = facility_lbl, Level = level_lbl, Ownership = own_lbl,
                `Staff today` = n_staff_n, `Oriented on hub` = n_oriented_n, `Mentored` = n_mentored_n,
                Supervisor = assessor_name)
  })
  output$f_table <- renderDT(plain_dt(f_table_df()))
  output$f_download <- downloadHandler(
    filename = function() paste0("facility_assessments_", Sys.Date(), ".csv"),
    content = function(file) readr::write_csv(f_table_df(), file))
  output$f_actions <- renderDT({
    f <- f_f() |> arrange(desc(submitted))
    a <- extract_actions(f, tibble(Date = f$date, District = f$district_lbl, Facility = f$facility_lbl))
    if (!nrow(a)) a <- tibble(Message = "No actions recorded for this selection")
    datatable(a, rownames = FALSE, filter = "top", options = list(pageLength = 10, scrollX = TRUE))
  })
  f_raw_df <- reactive(raw_view("facility", f_f()))
  output$f_raw <- renderDT(datatable(f_raw_df(), rownames = FALSE, filter = "top",
                                     options = list(pageLength = 10, scrollX = TRUE)))
  output$f_dl_filtered <- downloadHandler(
    filename = function() paste0("facility_dataset_filtered_", Sys.Date(), ".csv"),
    content = function(file) readr::write_csv(f_raw_df(), file, na = ""))
  output$f_dl_all <- downloadHandler(
    filename = function() paste0("facility_dataset_all_", Sys.Date(), ".csv"),
    content = function(file) readr::write_csv(store$facility$data, file, na = ""))
  output$f_chal_tbl <- renderDT({
    f <- f_f() |> arrange(desc(submitted)) |>
      filter(!is.na(challenges_related_to_hub_functionality), challenges_related_to_hub_functionality != "")
    datatable(tibble(Date = f$date, District = f$district_lbl, Facility = f$facility_lbl,
                     Challenge = f$challenges_related_to_hub_functionality),
              rownames = FALSE, filter = "top", options = list(pageLength = 10, scrollX = TRUE))
  })
}

shinyApp(ui, server)
