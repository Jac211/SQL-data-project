PYTHON ?= python3

.PHONY: all setup data build test analysis clean rebuild

## all: build the warehouse, run the tests, refresh the analysis outputs
all: build test analysis

## setup: install the one Python dependency
setup:
	$(PYTHON) -m pip install -r requirements.txt

## data: regenerate the source CSVs from the seed (they are committed already)
data:
	$(PYTHON) scripts/generate_data.py

## build: load the raw extracts and rebuild staging and marts
build:
	$(PYTHON) scripts/run_pipeline.py

## test: run the data quality assertions in sql/05_tests
test:
	$(PYTHON) scripts/run_tests.py

## analysis: run every query in sql/04_analysis and write results to analysis/output
analysis:
	$(PYTHON) scripts/run_analysis.py

## rebuild: regenerate the data as well as the warehouse
rebuild: data all

## clean: remove the warehouse and generated results
clean:
	rm -f warehouse.duckdb
	rm -f analysis/output/*.csv

help:
	@grep -E '^## ' $(MAKEFILE_LIST) | sed 's/## //'
