PY ?= python3

.PHONY: build list clean

# make build            -> every mod
# make build MOD=my-mod -> just one
build:
	$(PY) scripts/build.py $(MOD)

list:
	$(PY) scripts/build.py --list

clean:
	rm -rf dist
