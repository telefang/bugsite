.DEFAULT_GOAL := release
.PHONY: release debug all compare_completeness compare_correctness clean patch alpha beta

.SUFFIXES:
.SUFFIXES: .asm .o .gbc .png .wav .wikitext .atbl
.SECONDEXPANSION:

BASE_DIR := baseroms
OUTPUT_DIR := build_patch
DEBUG := 0
BUILD_DIR := $(OUTPUT_DIR)$(if $(filter 1,$(DEBUG)),/debug)
ROM_SUFFIX := $(if $(filter 1,$(DEBUG)),_debug)

ROMS_ALPHA := ${OUTPUT_DIR}/bugsite_alpha_en$(ROM_SUFFIX).gbc
BASEROM_ALPHA := ${BASE_DIR}/baserom_alpha.gbc
ROMS_BETA := ${OUTPUT_DIR}/bugsite_beta_en$(ROM_SUFFIX).gbc
BASEROM_BETA := ${BASE_DIR}/baserom_beta.gbc

OBJS := component/bugvm/decode.o component/bugvm/optable.o component/bugvm/vm_state.o \
        component/bugvm/datastack.o component/bugvm/predicate.o \
        component/windowmanager/contents_config.o component/windowmanager/drawframe.o \
        component/windowmanager/menu_config.o component/windowmanager/print_tools.o \
        component/windowmanager/cursor.o component/windowmanager/winclr.o \
        component/windowmanager/choices.o \
        component/mainscript/window.o component/mainscript/scene.o \
		  component/lcdc/poke.o component/lcdc/vmemcopy.o \
        component/system/banking.o component/system/version.o \
        component/bugfs/indexlinkage.o \
        component/mainscript/player_name.o \
        component/nameinput/string_temporary.o component/nameinput/nickname_datablock.o \
        component/mobilemenu/vars.o \
        component/patchsupport/patchtbl.o component/patchsupport/pointcut.o \
        component/patchsupport/readfile.o component/patchsupport/custom_opcode.o \
        component/windowmanager/vwf_advice.o
OBJS_ALPHA := 
OBJS_BETA := 
OBJS_ALL := ${OBJS} ${OBJS_ALPHA} ${OBJS_BETA}

#Directory objects have to be treated separately since this makefile would
#otherwise attempt to run it through rgbasm and wonder why there's no .asm file
OBJS_DIR_ALPHA := versions/alpha/component/bugfs/directory.bugfs.o
OBJS_DIR_BETA := versions/beta/component/bugfs/directory.bugfs.o
OBJS_DIR_ALL := ${OBJS_DIR_ALPHA} ${OBJS_DIR_BETA}

OBJS_EXTRA := versions/alpha/script/encounters.atbl.o versions/beta/script/encounters.atbl.o \
	versions/alpha/script/monsters.atbl.o versions/beta/script/monsters.atbl.o \
	script/chips.atbl.o script/keyitems.atbl.o script/moves.atbl.o

#Only Python 3 is supported this time.
PYTHON := utilities/find_python.sh
PRET := pokemon-reverse-engineering-tools/pokemontools

BVM_DEFS := script/bugvm_strings_npc.csv script/bugvm_strings_story.csv script/bugvm_strings_system.csv
BVM_METRICS := component/mainscript/themes/normal/metrics.bfont
BVM_OPCODES := utilities/opcodes_bugsite_patch.json
BVM_DEPS := $(BVM_DEFS) $(BVM_METRICS) $(BVM_OPCODES) script/charmap.txt \
	utilities/bvmasm.py $(wildcard utilities/BugTools/bvm/*.py utilities/BugTools/bfont/*.py) \
	utilities/BugTools/util.py Makefile
BVM_ASSEMBLE = $(PYTHON) utilities/bvmasm.py $< $(addprefix --deffile ,$(BVM_DEFS)) --autobalance --metrics $(BVM_METRICS) --opcode_tbl $(BVM_OPCODES) --language English script/charmap.txt $@
C9_SOURCES := versions/alpha/script/unknown_bvm/c9.bvm versions/beta/script/unknown_bvm/c9.bvm

$(foreach obj, $(OBJS), \
	$(eval $(obj:.o=)_dep := $(addprefix ${BUILD_DIR}/,$(shell $(PYTHON) utilities/scan_includes.py $(obj:.o=.asm)))) \
)

$(foreach obj, $(OBJS_ALPHA), \
	$(eval $(obj:.o=)_dep := $(addprefix ${BUILD_DIR}/,$(shell $(PYTHON) utilities/scan_includes.py $(obj:.o=.asm)))) \
)

$(foreach obj, $(OBJS_BETA), \
	$(eval $(obj:.o=)_dep := $(addprefix ${BUILD_DIR}/,$(shell $(PYTHON) utilities/scan_includes.py $(obj:.o=.asm)))) \
)

$(foreach obj, $(OBJS_DIR_ALL), \
	$(eval $(obj:.bugfs.o=)_dep := $(shell $(PYTHON) utilities/bfsdeps.py $(obj:.bugfs.o=.bfs) --basedir=$(BUILD_DIR) --basedir=.)) \
)

# Link objects together to build a rom.
release: alpha beta

debug:
	+$(MAKE) DEBUG=1 release

all: release debug

alpha: $(ROMS_ALPHA)

beta: $(ROMS_BETA)

# Assemble source files into objects.
$(OBJS_ALL:%.o=${BUILD_DIR}/%.o): $(BUILD_DIR)/%.o : %.asm $$($$*_dep)
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@rgbasm -o $@ $<

$(OBJS_EXTRA:%.atbl.o=${BUILD_DIR}/%.atbl.o): $(BUILD_DIR)/%.atbl.o : $(BUILD_DIR)/%.atbl $$($$*_dep)
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@rgbasm -o $@ $<

# Assemble the BugFS directory...
$(OBJS_DIR_ALL:%.bugfs.o=${BUILD_DIR}/%.bugfs.o): $(BUILD_DIR)/%.bugfs.o : $(BUILD_DIR)/%.bfsasm $$($$*_dep)
	@echo "Assembling built BugFS filesystem" $<
	@mkdir -p $(dir $@)
	@rgbasm -o $@ $<

$(ROMS_ALPHA): $(OBJS:%.o=${BUILD_DIR}/%.o) $(OBJS_DIR_ALPHA:%.o=${BUILD_DIR}/%.o) $(OBJS_ALPHA:%.o=${BUILD_DIR}/%.o) $(OBJS_EXTRA:%.o=${BUILD_DIR}/%.o) $(BASEROM_ALPHA) Makefile
	rgblink -n $(ROMS_ALPHA:.gbc=.sym) -m $(ROMS_ALPHA:.gbc=.map) -O $(BASEROM_ALPHA) -o $@ $(filter %.o,$^)
	rgbfix -v -C -i BAUJ -k 2N -l 0x33 -m 0x1B -p 0 -r 3 -t "BUGSITE ALP" $@

$(ROMS_BETA): $(OBJS:%.o=${BUILD_DIR}/%.o) $(OBJS_DIR_BETA:%.o=${BUILD_DIR}/%.o) $(OBJS_BETA:%.o=${BUILD_DIR}/%.o) $(OBJS_EXTRA:%.o=${BUILD_DIR}/%.o) $(BASEROM_BETA) Makefile
	rgblink -n $(ROMS_BETA:.gbc=.sym) -m $(ROMS_BETA:.gbc=.map) -O $(BASEROM_BETA) -o $@ $(filter %.o,$^)
	rgbfix -v -C -i BBUJ -k 2N -l 0x33 -m 0x1B -p 0 -r 3 -t "BUGSITE BET" $@

# Remove files generated by the build process.
clean:
	rm -rf build_patch/*/ build_patch/*.inc build_patch/*.map build_patch/*.sym build_patch/*.gbc

#This rule is needed if we want make to not die. It expects to see .inc files in
#the build directory now that we moved all resources there. We DO want to see
#.inc files as dependencies but I can't be arsed to fiddle with any more arcane
#makefile bullshit to get it to not prefix .inc files.
$(BUILD_DIR)/%.inc: %.inc
	@mkdir -p $(dir $@)
	@cp $< $@

$(BUILD_DIR)/%.2bpp: %.png
	@echo "Building" $<
	@mkdir -p $(dir $@)
	@rgbgfx -d 2 -c hex:graphics/grayscale.pal -o $@ $<

$(BUILD_DIR)/%.1bpp: %.png
	@echo "Building" $<
	@mkdir -p $(dir $@)
	@rgbgfx -d 1 -o $@ $<

$(C9_SOURCES:%=$(BUILD_DIR)/%): $(BUILD_DIR)/%.bvm: %.bvm Makefile
	@mkdir -p $(dir $@)
	@$(PYTHON) -c 'import re, sys; from pathlib import Path; \
		source = Path(sys.argv[1]).read_text(encoding="utf-8"); \
		entry = re.compile(r"^(\.sub_c9_2b[ \t]*(?:;[^\n]*)?\n)" \
			r"(?:[ \t]+JAL[ \t]+\.sub_c9_671[ \t]*(?:;[^\n]*)?\n" \
			r"[ \t]+NPREF[ \t]+POPALL[ \t]*(?:;[^\n]*)?\n)?", re.MULTILINE); \
		call = "    JAL .sub_c9_671\n    NPREF POPALL\n" if sys.argv[3] == "0" else ""; \
		result, count = entry.subn(lambda match: match[1] + call, source); \
		count == 1 or sys.exit("Expected exactly one .sub_c9_2b entry in c9.bvm"); \
		Path(sys.argv[2]).write_text(result, encoding="utf-8")' "$<" "$@" "$(DEBUG)"

$(C9_SOURCES:%.bvm=$(BUILD_DIR)/%.bof): $(BUILD_DIR)/%.bof: $(BUILD_DIR)/%.bvm $(BVM_DEPS)
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@$(BVM_ASSEMBLE)

$(BUILD_DIR)/%.bof: %.bvm $(BVM_DEPS)
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@$(BVM_ASSEMBLE)

$(BUILD_DIR)/%.metrics: %.bfont
	@echo "Compiling font metrics from " $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/bfontmetrics.py $< script/charmap.txt $@

$(BUILD_DIR)/%.spranim.bof: %.banim
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/banimasm.py $< $@

$(BUILD_DIR)/%.tmap.bin: %.btmap.csv
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/btmapasm.py $< $@

$(BUILD_DIR)/%.metrics: %.bfont
	@echo "Compiling font metrics from " $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/bfontmetrics.py $< script/charmap.txt $@

$(BUILD_DIR)/%.palette.bin: %.bpal
	@echo "Assembling" $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/bpalasm.py $< $@

$(BUILD_DIR)/%.atbl: %.csv script/charmap.txt
	@echo "Building" $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/montable_compile.py --language=English $< script/charmap.txt $@

$(BUILD_DIR)/%.bfsasm: %.bfs $$($$*_dep)
	@echo "Building BugFS filesystem" $<
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/bfsbuild.py $< $@ --basedir=$(BUILD_DIR) --basedir=.

$(BUILD_DIR)/versions/%/component/accesspoint/salvage_names.bin: versions/%/script/monsters.csv $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt utilities/menu_bug_names.py
	@mkdir -p $(dir $@)
	@$(PYTHON) utilities/menu_bug_names.py $< $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt $@

$(BUILD_DIR)/versions/%/component/accesspoint/salvage_names_low.bin: $(BUILD_DIR)/versions/%/component/accesspoint/salvage_names.bin
	@$(PYTHON) -c 'import sys; from pathlib import Path; Path(sys.argv[2]).write_bytes(Path(sys.argv[1]).read_bytes()[:16384])' $< $@

$(BUILD_DIR)/versions/%/component/accesspoint/salvage_names_high.bin: $(BUILD_DIR)/versions/%/component/accesspoint/salvage_names.bin
	@$(PYTHON) -c 'import sys; from pathlib import Path; Path(sys.argv[2]).write_bytes(Path(sys.argv[1]).read_bytes()[16384:])' $< $@

$(BUILD_DIR)/component/mobilemenu/primary_screen/help.2bpp $(BUILD_DIR)/component/mobilemenu/primary_screen/help.tmap.bin &: script/bugvm_strings_system.csv $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt utilities/mobile_help_cache.py
	@mkdir -p $(BUILD_DIR)/component/mobilemenu/primary_screen
	@$(PYTHON) utilities/mobile_help_cache.py $< $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt $(BUILD_DIR)/component/mobilemenu/primary_screen/help.2bpp $(BUILD_DIR)/component/mobilemenu/primary_screen/help.tmap.bin

$(BUILD_DIR)/component/mobilemenu/static_text.2bpp $(BUILD_DIR)/component/mobilemenu/user/rendered.tmap.bin $(BUILD_DIR)/component/mobilemenu/options/rendered.tmap.bin $(BUILD_DIR)/component/mobilemenu/personal_zukan/rendered.tmap.bin $(BUILD_DIR)/component/mobilemenu/bug_list_numbers.2bpp &: script/bugvm_strings_system.csv $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt component/mobilemenu/user/tilemap.btmap.csv component/mobilemenu/options/tilemap.btmap.csv component/mobilemenu/personal_zukan/tilemap.btmap.csv $(BUILD_DIR)/component/mainscript/themes/normal/font.2bpp utilities/mobile_static_cache.py
	@mkdir -p $(BUILD_DIR)/component/mobilemenu
	@$(PYTHON) utilities/mobile_static_cache.py $< $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt component/mobilemenu/user/tilemap.btmap.csv component/mobilemenu/options/tilemap.btmap.csv $(BUILD_DIR)/component/mobilemenu/static_text.2bpp $(BUILD_DIR)/component/mobilemenu/user/rendered.tmap.bin $(BUILD_DIR)/component/mobilemenu/options/rendered.tmap.bin component/mobilemenu/personal_zukan/tilemap.btmap.csv $(BUILD_DIR)/component/mobilemenu/personal_zukan/rendered.tmap.bin $(BUILD_DIR)/component/mobilemenu/bug_list_numbers.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/font.2bpp

$(BUILD_DIR)/component/mobilemenu/items/footer.2bpp $(BUILD_DIR)/component/mobilemenu/items/vaccine.bin $(BUILD_DIR)/component/mobilemenu/items/chips.bin $(BUILD_DIR)/component/mobilemenu/items/keys.bin $(BUILD_DIR)/component/mobilemenu/items/vaccine.tmap.bin $(BUILD_DIR)/component/mobilemenu/items/chips.tmap.bin $(BUILD_DIR)/component/mobilemenu/items/keys.tmap.bin &: script/bugvm_strings_system.csv script/keyitems.csv script/chips.csv script/unknown_bvm/dc.bvm script/unknown_bvm/dd.bvm component/mobilemenu/vaccine_items/tilemap.btmap.csv component/mobilemenu/chip_items/tilemap.btmap.csv component/mobilemenu/password_items/tilemap.btmap.csv $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt utilities/item_menu_cache.py
	@$(PYTHON) utilities/item_menu_cache.py $< $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt script/keyitems.csv script/chips.csv script/unknown_bvm/dc.bvm script/unknown_bvm/dd.bvm component/mobilemenu/vaccine_items/tilemap.btmap.csv component/mobilemenu/chip_items/tilemap.btmap.csv component/mobilemenu/password_items/tilemap.btmap.csv $(BUILD_DIR)/component/mobilemenu/items

$(BUILD_DIR)/component/shopping/text.bin: script/bugvm_strings_system.csv script/bugvm_strings_npc.csv $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt utilities/shop_menu_cache.py versions/alpha/script/encounters.csv versions/beta/script/encounters.csv
	@$(PYTHON) utilities/shop_menu_cache.py $(BUILD_DIR)

$(addprefix $(BUILD_DIR)/component/mobilemenu/bugs/,formation.2bpp formation.tmap.bin formation_swap.tmap.bin formation_reserve.tmap.bin stats_hp.2bpp stats_parameters.2bpp stats_moves.2bpp stats_resistances.2bpp stats_hp.tmap.bin stats_parameters.tmap.bin stats_moves.tmap.bin stats_resistances.tmap.bin lineup.2bpp party.2bpp chip.2bpp moves.2bpp lineup.tmap.bin party.tmap.bin chip.tmap.bin moves.tmap.bin descriptions_0.bin descriptions_1.bin descriptions_2.bin descriptions_3.bin) &: script/bugvm_strings_system.csv script/unknown_bvm/de.bvm component/mobilemenu/bug_lineup/tilemap.btmap.csv component/mobilemenu/bug_party/tilemap.btmap.csv script/unknown_res/c0c.bin script/unknown_res/c0d.bin script/unknown_res/c0e.bin script/unknown_res/c01.bin script/unknown_res/c02.bin script/unknown_res/c03.bin script/unknown_res/c04.bin script/unknown_res/c05.bin script/unknown_res/c06.bin $(BUILD_DIR)/component/mainscript/themes/normal/font_vwf.2bpp $(BUILD_DIR)/component/mainscript/themes/normal/metrics.metrics script/charmap.txt utilities/bug_menu_cache.py
	@$(PYTHON) utilities/bug_menu_cache.py $(BUILD_DIR)
