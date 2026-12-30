# VPD Hub Referral Dashboard

R Shiny dashboard for supportive supervision of VPD (vaccine-preventable disease) hub
sample referral in Uganda. Two pages: **District level** and **Facility level**.

## Run it
1. Install packages:
   `install.packages(c("shiny","bslib","dplyr","tidyr","readr","stringr","plotly","DT","httr","readxl"))`
2. Copy `.Renviron.example` to `.Renviron` and fill in your ONA API token and the two
   form data links (`DISTRICT_URL`, `FACILITY_URL`). `.Renviron` is git-ignored: never commit it.
3. `shiny::runApp(".")`

## Data files
- `data/epi_sites_ug.xlsx`: EPI sites per district (the target).
- `data/target_districts.csv`: the supervision districts counted in the target.
- `data/region_districts.xlsx`: district to region.

Raw ONA exports are not included (they hold personal data).
