#!/usr/bin/env python3
# publish_sheets.py — push the pipeline's CSVs into the Google Sheet that Tableau reads.
#
# Tableau Public only schedules refreshes for Google Sheets sources (every ~24 h),
# so the Action mirrors data/ into one spreadsheet after the HuggingFace upload.
# HuggingFace stays canonical; the sheet is a dumb Tableau feed.
#
# Env (set as Actions secrets/variables):
#   GSHEETS_SA_JSON        — service-account key JSON (the sheet must be shared
#                            with the service account's client_email as Editor)
#   GSHEETS_SPREADSHEET_ID — id from the sheet URL

import csv
import json
import os
import sys

import gspread

# (csv path, tab name, required) — food_insecurity is absent when IPC_API_KEY is unset
TABLES = [
    ("data/weather_daily.csv", "weather_daily", True),
    ("data/prices_monthly.csv", "prices_monthly", True),
    ("data/hungermap.csv", "hungermap", True),
    ("data/food_insecurity.csv", "food_insecurity", False),
    ("reference/country_reference.csv", "country_reference", True),
]


def log_msg(msg):
    print(f"[publish_sheets] {msg}", file=sys.stderr)


def emit_error(msg, **ctx):
    print(json.dumps({"error": msg, "step": "publish_sheets", **ctx}), file=sys.stderr)
    sys.exit(1)


def main():
    sa_json = os.environ.get("GSHEETS_SA_JSON")
    sheet_id = os.environ.get("GSHEETS_SPREADSHEET_ID")
    if not sa_json or not sheet_id:
        emit_error("GSHEETS_SA_JSON and GSHEETS_SPREADSHEET_ID must be set")

    try:
        gc = gspread.service_account_from_dict(json.loads(sa_json))
        book = gc.open_by_key(sheet_id)
    except Exception as e:
        emit_error("could not open spreadsheet", detail=str(e))

    for path, tab, required in TABLES:
        if not os.path.exists(path):
            if required:
                emit_error("required table missing", table=path)
            log_msg(f"skipping {tab}: {path} not present (IPC key unset?)")
            continue

        with open(path, newline="") as f:
            rows = list(csv.reader(f))
        if len(rows) < 2 and required:
            emit_error("table has no data rows", table=path)

        try:
            ws = book.worksheet(tab)
        except gspread.WorksheetNotFound:
            ws = book.add_worksheet(tab, rows=len(rows), cols=len(rows[0]))
        ws.clear()
        ws.resize(rows=len(rows), cols=len(rows[0]))
        # USER_ENTERED so Sheets types numbers/dates/booleans for Tableau
        ws.update(range_name="A1", values=rows, value_input_option="USER_ENTERED")
        log_msg(f"wrote {tab}: {len(rows) - 1} rows")

    log_msg("done")


if __name__ == "__main__":
    main()
