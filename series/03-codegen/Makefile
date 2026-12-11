CA65 ?= ca65
LD65 ?= ld65
BUILD := build
SRCS  := $(wildcard src/*.s)
BINS  := $(patsubst src/%.s,$(BUILD)/%.bin,$(SRCS))

all: $(BINS)

$(BUILD):
	mkdir -p $(BUILD)

$(BUILD)/%.o: src/%.s | $(BUILD)
	$(CA65) --cpu 6502 -o $@ $<

$(BUILD)/%.bin: $(BUILD)/%.o oric.cfg
	$(LD65) -C oric.cfg -Ln $(BUILD)/$*.lbl -o $@ $<

test: all
	@for t in tests/test_*.py; do echo "== $$t"; python3 $$t || exit 1; done

clean:
	rm -rf $(BUILD)

.PHONY: all test clean
