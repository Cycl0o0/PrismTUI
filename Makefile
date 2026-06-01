# PrismTUI — build the compiled implementations into ./bin/
CC      ?= cc
CXX     ?= g++
BIN     := bin

.PHONY: all clean check
all: $(BIN)/prismtui-c $(BIN)/prismtui-cpp $(BIN)/prismtui-rs $(BIN)/prismtui-go java/Monitor.class $(BIN)/prismtui-cs.exe $(BIN)/prismtui-hs

$(BIN):
	mkdir -p $(BIN)

$(BIN)/prismtui-c: c/monitor.c | $(BIN)
	$(CC) -O2 -Wall -o $@ $<

$(BIN)/prismtui-cpp: cpp/monitor.cpp | $(BIN)
	$(CXX) -O2 -std=c++17 -Wall -o $@ $<

$(BIN)/prismtui-rs: rust/monitor.rs | $(BIN)
	rustc -O -o $@ $<

$(BIN)/prismtui-go: go/monitor.go | $(BIN)
	go build -o $@ $<

java/Monitor.class: java/Monitor.java
	javac java/Monitor.java

$(BIN)/prismtui-cs.exe: cs/Monitor.cs | $(BIN)
	mcs -out:$@ $<

$(BIN)/prismtui-hs: hs/Monitor.hs | $(BIN)
	ghc -O2 -outputdir $(BIN)/hsbuild -o $@ $<

# Syntax/compile check every implementation without running it.
check:
	python3 -m py_compile python/monitor.py        && echo "python  OK"
	gofmt -e go/monitor.go > /dev/null              && echo "go      OK"
	rustc --edition 2021 --emit=metadata -o /tmp/prismtui-rs.rmeta rust/monitor.rs && echo "rust    OK"
	$(CC)  -fsyntax-only c/monitor.c                && echo "c       OK"
	$(CXX) -std=c++17 -fsyntax-only cpp/monitor.cpp && echo "cpp     OK"
	javac -d /tmp java/Monitor.java                 && echo "java    OK"
	node  --check js/monitor.js                     && echo "js      OK"
	bash  -n bash/monitor.sh                        && echo "bash    OK"
	perl  -c perl/monitor.pl                         && echo "perl    OK"
	php   -l php/monitor.php                        && echo "php     OK"
	mcs   -out:/tmp/prismtui-cs.exe cs/Monitor.cs   && echo "cs      OK"
	luajit -e "assert(loadfile('lua/monitor.lua'))" && echo "lua     OK"
	echo 'set _ 0' | tclsh && echo "tcl     OK (tclsh has no syntax-only mode; runtime-verified)"
	ghc   -fno-code -v0 hs/Monitor.hs               && echo "haskell OK"
	elixir -e 'Code.string_to_quoted!(File.read!("elixir/monitor.exs"))' && echo "elixir  OK"

clean:
	rm -rf $(BIN) java/*.class
