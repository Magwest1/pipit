.PHONY: test build run clean
test:
	swift test
build:
	scripts/build-app.sh
run: build
	open build/Pipit.app
clean:
	rm -rf .build build
