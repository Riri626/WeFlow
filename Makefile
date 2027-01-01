.PHONY: app install run test clean

app:            ## Build build/WeFlow.app
	@scripts/build-app.sh

install:        ## Build, copy to /Applications, and launch
	@scripts/build-app.sh --install

run: app        ## Build and launch from build/
	@pkill -x WeFlow 2>/dev/null || true
	@open build/WeFlow.app

test:           ## Text-rule self-test
	@swift build -q && .build/debug/WeFlow --selftest

clean:
	@rm -rf .build build
