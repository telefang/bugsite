INCLUDE "bugsite.inc"

SECTION "WindowManager VWF Advice Memory", WRAMX[$DFC1], BANK[$2]
;VRAM for variable-width font tiles is stored into a ring buffer.
;Each print operation draws tiles into the buffer, overwriting previous tiles
;if ring space is exhausted. This is a good strategy for dialogue windows, but
;text heavy windows may instead want to switch between multiple rings for
;different purposes. All rings are specified as background tile indicies in
;VRAM bank zero.
W_WindowManager_SourceWRAMBank: ds 1
W_WindowManager_VWFRingStart: ds 2 ;tiles from $8800
W_WindowManager_VWFRingEnd: ds 2
W_WindowManager_VWFRingWriteHead: ds 2
W_WindowManager_CompositionState: ds 1
W_WindowManager_CompositionShift: ds 1
W_WindowManager_CompositionFont: ds 2
W_WindowManager_CompositionMetrics: ds 2
W_WindowManager_CompositionBackground: ds 2
W_WindowManager_CompositionArea: ds $20 ;two tiles, identical to VRAM

SECTION "WindowManager VWF Advice", ROMX[$6200], BANK[$3]

;Flush composition area into the VWF ring.
WindowManager_ADVICE_FlushCompositionArea::
    push hl
    push de
    push bc
    push af
    
    ld a, [W_WindowManager_CompositionState]
    cp M_WindowManager_CompositionStateUninitialized
    jp z, .emptyTile
    
    ld de, $8800
    ld a, [W_WindowManager_VWFRingWriteHead]
    push af
    and $F0
    swap a
    add d
    ld d, a
    pop af
    and $0F
    swap a
    add e
    ld e, a
    
    ;Check if either of the two compo tiles are dirty.
.dirtyLoop
    ld a, [W_WindowManager_CompositionState]
    bit 3, a
    jr nz, .inverseCheckOrder
    
.properCheckOrder
    bit 1, a
    jr nz, .selectFirstCompoTile
    bit 2, a
    jr nz, .selectSecondCompoTile
    jr .emptyTile
    
    ;We invert the check order if TileOrderReverse is set so that the drawing
    ;function can treat the composition area as a 2-tile ring buffer. Dirty
    ;bits tell us what to copy and reverse bits tell us in what order.
.inverseCheckOrder
    bit 2, a
    jr nz, .selectSecondCompoTile
    bit 1, a
    jr nz, .selectFirstCompoTile
    jr .emptyTile
    
.selectFirstCompoTile
    ld hl, W_WindowManager_CompositionArea
    res 1, a
    jr .doVmemcpy
    
.selectSecondCompoTile
    ld hl, W_WindowManager_CompositionArea + $10
    res 2, a
    
.doVmemcpy
    ld [W_WindowManager_CompositionState], a
    
    ld a, [W_WindowManager_CompositionState]
    bit 7, a
    jp nz, .stagedTile
    bit 4, a
    jr nz, .cachedTile
    ld a, [W_WindowManager_VWFRingWriteHead + 1]
    ldh [REG_VBK], a
    ld bc, $10
    call LCDC_vmemcopy
    jr .tileFlushed
.stagedTile
    call WindowManager_ADVICE_StageTile
    jr .tileFlushed

.cachedTile
    call WindowManager_ADVICE_CacheTile
.tileFlushed
    
    ;Move up the target pointer in case both tiles are dirty.
    ld a, [W_WindowManager_VWFRingWriteHead]
    ld d, a
    ld a, [W_WindowManager_VWFRingEnd]
    cp d
    jr z, .headOverflow
    
.noHeadOverflow
    inc d
    ld a, d
    jr .nextTilePtrCalc
    
.headOverflow
    ld a, [W_WindowManager_VWFRingStart]

.nextTilePtrCalc
    ld de, $8800
    push af
    and $F0
    swap a
    add d
    ld d, a
    pop af
    and $0F
    swap a
    add e
    ld e, a
    
    jr .dirtyLoop
    
.emptyTile
    pop af
    pop bc
    pop de
    pop hl
    ret
    
;Increment the ring buffer and composition area by a certain number of pixels.
;Also clears previous composition area tiles for further use.
;Returns a = zero if tile was not incremented, nonzero if it was.
;NOTE: Do not call if there are dirty tiles in the composition area.
;They may be lost, flipped around, etc.
; ARGUMENTS: (A) The width of the last character drawn.
WindowManager_ADVICE_IncrementRingByPixels::
    push bc
    push de
    push hl
    
    ld l, a
    ld a, [W_WindowManager_CompositionShift]
    add l
    ld [W_WindowManager_CompositionShift], a
    
    ;Update the reverse bit.
    ld b, a
    ld a, [W_WindowManager_CompositionState]
    bit 3, b
    jr z, .shouldNotBeReverseMode
    
.shouldBeReverseMode
    ld b, a
    set 3, a
    bit 3, b
    jr z, .setStateAndIncrementRing ;If it wasn't set before, and now it is...
    jr .setState
    
.shouldNotBeReverseMode
    ld b, a
    res 3, a
    bit 3, b
    jr nz, .setStateAndIncrementRing ;If it was set before, and now it isn't...
    
.setState
    ld [W_WindowManager_CompositionState], a
    jr .noStateChangeNeeded
    
.setStateAndIncrementRing
    ld [W_WindowManager_CompositionState], a
    
    ;Clear the previous "first" composition area, which is now the second one,
    ;so that composing onto it doesn't bring garbage in
    ld a, [W_WindowManager_CompositionState]
    bit 3, a
    jr nz, .eraseFirstTile
    
.eraseSecondTile
    ld hl, W_WindowManager_CompositionArea + $10
    jr .eraseTileLoop
    
.eraseFirstTile
    ld hl, W_WindowManager_CompositionArea
    
.eraseTileLoop
    ld a, [W_WindowManager_CompositionBackground]
    ld d, a
    ld a, [W_WindowManager_CompositionBackground + 1]
    ld e, a
    
    REPT $8
    ld a, d
    ld [hli], a
    ld a, e
    ld [hli], a
    ENDR
    
    ;If we flipped the reverse bit, we crossed a tile boundary, so we need to
    ;move onto the next tile in the ring.
    ld a, [W_WindowManager_VWFRingWriteHead]
    ld l, a
    ld a, [W_WindowManager_VWFRingEnd]
    cp l
    
    jr z, .headOverflow
    
.noHeadOverflow
    inc l
    ld a, l
    jr .setRingHead
    
.headOverflow
    ld a, [W_WindowManager_VWFRingStart]

.setRingHead
    ld [W_WindowManager_VWFRingWriteHead], a
    
    ld a, 1
    jr .ret
    
.noStateChangeNeeded
    ld a, 0
    
.ret
    pop hl
    pop de
    pop bc
    ret
    
;Draw a letter into the current composition area.
;Argument A: Character being drawn.
WindowManager_ADVICE_ComposeCharacter::
    push hl
    push de
    push bc
    push af
    ld a, [W_WindowManager_CompositionState]
    bit 6, a
    jr z, .variableFont
    ld bc, $202
    jr .fontReady
.variableFont
    ld a, [W_WindowManager_CompositionFont]
    ld c, a
    ld a, [W_WindowManager_CompositionFont + 1]
    ld b, a
.fontReady
    
    pop af
    add $80 ;tiles are stored 'backwards', for the sake of tile text mode
    ld d, 0
    ld e, a
    sla e
    rl d
    sla e
    rl d
    sla e
    rl d
    sla e
    rl d
    
    call PatchSupport_ReadBugFSFile
    
    ld hl, W_PatchUtils_FileBuffer
    
    ld a, [W_WindowManager_CompositionShift]
    and $07
    ld b, a
    
    ld a, $ff
    bit 0, b
    jr z, .secondBitMask
    srl a
    
.secondBitMask
    bit 1, b
    jr z, .thirdBitMask
    srl a
    srl a
    
.thirdBitMask
    bit 2, b
    jr z, .charaMaskMade
    srl a
    srl a
    srl a
    srl a
    
.charaMaskMade
    cpl
    ld c, a
    push bc ;shift count and bitmask
    
    ;Check which composition area to start from.
    ld a, [W_WindowManager_CompositionState]
    bit 3, a
    jr nz, .reverseFirstTile
    
.noReverseFirstTile
    ld de, W_WindowManager_CompositionArea
    jr .startCompositionFirst
    
.reverseFirstTile
    ld de, W_WindowManager_CompositionArea + $10
    
.startCompositionFirst
    ld hl, W_PatchUtils_FileBuffer
    ld a, 16
    
.compoLoopFirst
    push af
    push bc ;b = shift count, c = mask
    
    ;Mask off the existing composition data.
    ld a, [de]
    and c
    ld c, a
    
    ;Shift in the new composition data.
    ld a, [hli]
    
    bit 0, b
    jr z, .secondBitFirst
    srl a
    
.secondBitFirst
    bit 1, b
    jr z, .thirdBitFirst
    srl a
    srl a
    
.thirdBitFirst
    bit 2, b
    jr z, .composeLineFirst
    srl a
    srl a
    srl a
    srl a
    
    ;Mix both characters and store the composed data.
.composeLineFirst
    or c
    ld [de], a
    inc de
    
    pop bc
    pop af
    dec a
    jr nz, .compoLoopFirst
    
    ;First tile's composed. Move onto the second tile, if necessary, and then
    ;set the dirty bit.
    ld a, [W_WindowManager_CompositionState]
    bit 3, a
    jr nz, .reverseSecondTile
    
.noReverseSecondTile
    set 1, a ;Dirty first tile
    
    ld de, W_WindowManager_CompositionArea + $10
    jr .startCompositionSecond

.reverseSecondTile
    set 2, a ;Dirty second tile
    
    ld de, W_WindowManager_CompositionArea
    
.startCompositionSecond
    ld [W_WindowManager_CompositionState], a
    
    ;Determine if we even need to write the second tile...
    ld a, b
    and a
    jr z, .cleanupAndReturn
    
    ;Ok, we do need to compose the second tile.
    ;Invert the mask and shiftcount
    ld a, 8
    sub b
    ld b, a
    ld a, c
    cpl
    ld c, a
    
    ;Actually recompose the second tile...
    ld hl, W_PatchUtils_FileBuffer
    ld a, 16
    
.compoLoopSecond
    push af
    push bc ;b = shift count, c = mask
    
    ;Mask off the existing composition data.
    ld a, [de]
    and c
    ld c, a
    
    ;Shift in the new composition data.
    ld a, [hli]
    
    bit 0, b
    jr z, .secondBitSecond
    sla a
    
.secondBitSecond
    bit 1, b
    jr z, .thirdBitSecond
    sla a
    sla a
    
.thirdBitSecond
    bit 2, b
    jr z, .composeLineSecond
    sla a
    sla a
    sla a
    sla a
    
    ;Mix both characters and store the composed data.
.composeLineSecond
    or c
    ld [de], a
    inc de
    
    pop bc
    pop af
    dec a
    jr nz, .compoLoopSecond
    
    ;Second tile's composed. Write more bits...
    ld a, [W_WindowManager_CompositionState]
    bit 3, a
    jr nz, .reverseEndingWriteback
    
.noReverseEndingWriteback
    set 2, a ;Dirty second tile
    jr .finalizeCompoState

.reverseEndingWriteback
    set 1, a ;Dirty first tile
    
.finalizeCompoState
    ld [W_WindowManager_CompositionState], a

.cleanupAndReturn
    pop af
    pop bc
    pop de
    pop hl
    
    ret
    
WindowManager_ADVICE_NewlineSegment::
    push af
    push bc
    call WindowManager_ADVICE_FlushCompositionArea
    
    ;Reset the pixel shift.
    ;Adding 8 - (shift & 7) means that the normal ring maintenance routines can
    ;run, the next line gets a fresh tile with a shift of zero.
    ld a, [W_WindowManager_CompositionShift]
    and $07
    jr z, .flatEdgeTile
    
.mixedTile
    ld b, a
    ld a, 8
    sub b
    and $07
    jr .doIncrement
    
.flatEdgeTile
    ld a, 8 ;Add a tile, even though we technically don't need the space.
            ;It's possible that we may have already drawn the next tile in
            ;sequence anyway.
            
.doIncrement
    call WindowManager_ADVICE_IncrementRingByPixels
    pop bc
    pop af
    ret

;Get the width of a particular character.
;ARGUMENTS:
; A = Encoded character to get the width of.
;RETURNS:
; A = Pixel width of character.
WindowManager_ADVICE_GetMetricsWidth::
    push af
    ld a, [W_WindowManager_CompositionState]
    bit 6, a
    jr z, .variableWidth
    pop af
    ld a, 8
    ret
.variableWidth
    pop af
    push de
    push bc
    push af
    
    ld a, [W_WindowManager_CompositionMetrics]
    ld c, a
    ld a, [W_WindowManager_CompositionMetrics + 1]
    ld b, a
    
    pop af
    
    ld d, 0
    ld e, a
    call PatchSupport_ReadBugFSFile
    
    ;TODO: We need only one byte of data but ReadBugFSFile returns 16.
    ;Can we add a length limit?
    ld a, [W_PatchUtils_FileBuffer]
    
    pop bc
    pop de
    
    ret
    
;ADVICE code for PrintText, called when printing a normal character.
WindowManager_ADVICE_PrintChara::
    ldh a, [REG_SVBK]
    push af
    
    ;Determine if VWF is active
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    pop af
    ld [W_WindowManager_SourceWRAMBank], a
    push af
    
    ld a, [W_WindowManager_CompositionState]
    and a ;equiv to cp M_WindowManager_CompositionStateUninitialized
    jp nz, .useVwf
    
.useTiletext
    ld a, [W_LCDC_SetAttrVal]
    and $F7
    ld [W_LCDC_SetAttrVal], a
    call WindowManager_ADVICE_PokeVWFField
    
    ld a, [W_LCDC_PokeTileX]
    inc a
    ld [W_LCDC_PokeTileX], a
    
    pop af
    ldh [REG_SVBK], a
    
    ret
    
.useVwf
    ld a, [W_WindowManager_CompositionState]
    bit 5, a
    jr z, .drawVwfCharacter
    pop af
    ldh [REG_SVBK], a
    ret
.drawVwfCharacter
    ld a, [W_WindowManager_VWFRingWriteHead]
    add $80
    ldh [H_LCDC_SetTileVal], a
    
    push bc
    
    ld a, [W_WindowManager_VWFRingWriteHead + 1]
    rla
    rla
    rla
    and $08
    ld b, a
    ld a, [W_LCDC_SetAttrVal]
    or b
    ld [W_LCDC_SetAttrVal], a
    call WindowManager_ADVICE_PokeVWFField
    
    pop bc
    
    dec bc
    
    ;ONE function hands us banked pointers, so we have to do this silly juggling
    ;act for all pointers...
    ld a, [W_WindowManager_SourceWRAMBank]
    ldh [REG_SVBK], a
    
    ld a, [bc]
    push af
    
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    pop af
    push af
    call WindowManager_ADVICE_ComposeCharacter
    call WindowManager_ADVICE_FlushCompositionArea
    
    pop af
    call WindowManager_ADVICE_GetMetricsWidth
    inc bc
    
    call WindowManager_ADVICE_IncrementRingByPixels
    and a
    jr z, .noNewVwfTile
    
.newVwfTile
    ld a, [W_LCDC_PokeTileX]
    inc a
    ld [W_LCDC_PokeTileX], a
    
    ;Don't poke the next tile in sequence if we didn't shift onto it...
    ld a, [W_WindowManager_CompositionShift]
    and $07
    jr z, .noNewVwfTile
    
    ld a, [W_WindowManager_VWFRingWriteHead]
    add $80
    ldh [H_LCDC_SetTileVal], a
    
    push bc
    
    ld a, [W_WindowManager_VWFRingWriteHead + 1]
    rla
    rla
    rla
    and $08
    ld b, a
    ld a, [W_LCDC_SetAttrVal]
    or b
    ld [W_LCDC_SetAttrVal], a
    call WindowManager_ADVICE_PokeVWFField
    
    pop bc
    
.noNewVwfTile
    ld a, [W_LCDC_SetAttrVal]
    and $F7
    ld [W_LCDC_SetAttrVal], a
    
    pop af
    ldh [REG_SVBK], a
    
    ret
    
;ADVICE code for PrintText, called when printing a newline.
WindowManager_ADVICE_PrintNewline::
    ldh a, [REG_SVBK]
    push af
    
    ;Determine if VWF is active
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ld a, [W_WindowManager_CompositionState]
    and a ;equiv to cp M_WindowManager_CompositionStateUninitialized
    jp z, .useTiletext
    
.useVwf
    call WindowManager_ADVICE_NewlineSegment
    
.useTiletext
    pop af
    ldh [REG_SVBK], a
    
    ret
    
;ADVICE code for WindowManager_AutoNewline, called when the text box overflows.
WindowManager_ADVICE_AutoNewline::
    ldh a, [REG_SVBK]
    push af
    
    ;Determine if VWF is active
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ld a, [W_WindowManager_CompositionState]
    and a ;equiv to cp M_WindowManager_CompositionStateUninitialized
    jp z, .useTiletext
    
.useVwf
    call WindowManager_ADVICE_NewlineSegment
    
.useTiletext
    ld a, [W_WindowManager_ContentsXMin]
    ld [W_LCDC_PokeTileX], a
    ld a, [W_WindowManager_ContentsYMax]
    ld d, a
    
    ld a, [W_LCDC_PokeTileY]
    inc a
    cp d
    jr c, .noScrollupContents
    
.scrollupContents
    push bc
    
    call WindowManager_ScrollUpContents
    call WindowManager_ScrollUpContents
    
    pop bc
    jr .ret
    
.noScrollupContents
    ld a, [W_LCDC_PokeTileY]
    inc a
    inc a
    ld [W_LCDC_PokeTileY], a
    
.ret
    pop af
    ldh [REG_SVBK], a
    
    ret
    
;ADVICE code for PrintText, called when printing a newline.
WindowManager_ADVICE_ClearRegion::
    ;TODO: Does real hardware let you do this?
    ldh a, [REG_SVBK]
    push af
    
    ;Determine if VWF is active
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ld a, [W_WindowManager_CompositionState]
    and a ;equiv to cp M_WindowManager_CompositionStateUninitialized
    jp z, .useTiletext
    
.useVwf
    call WindowManager_ADVICE_NewlineSegment
    
.useTiletext
    ld a, [W_LCDC_PokeTileX]
    ld b, a
    ld a, [W_LCDC_PokeTileY]
    ld c, a
    
    pop af
    ldh [REG_SVBK], a
    
    ret
    
;Configure the current VWF font.
;This does not actually enable VWF usage. Use VWFENABLE to configure the
;drawing ring.
;
;ARGUMENTS: (Via Datastack)
; Composition Font (File ID)
; Font Metrics (File ID)
; Background Color (16 bits of graphics data, to be repeated across all lines)
; --- TOP OF STACK ---
WindowManager_ADVICE_OpVWFCONFIG::
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ;Configure the background. These 16 bits are repeated to clear tiles.
    call BugVM_PopTypedData
    ld a, c
    ld [W_WindowManager_CompositionBackground], a
    ld a, b
    ld [W_WindowManager_CompositionBackground + 1], a
    
    ;Initialize the composition area with the new background.
    ld hl, W_WindowManager_CompositionArea
    REPT 16
    ld a, c
    ld [hli], a
    ld a, b
    ld [hli], a
    ENDR
    
    ;Set the font metrics file ID
    call BugVM_PopTypedData
    ld a, c
    ld [W_WindowManager_CompositionMetrics], a
    ld a, b
    ld [W_WindowManager_CompositionMetrics + 1], a
    
    ;Set the font from datastack args.
    call BugVM_PopTypedData
    ld a, c
    ld [W_WindowManager_CompositionFont], a
    ld a, b
    ld [W_WindowManager_CompositionFont + 1], a
    
    ret
    
;Enable use of the VWF.
;By default, VWFCONFIG sets specific variables relating to the current font,
;but it does not turn on VWF rendering. Screens need to opt-in to VWF.
;VWFENABLE should not be used if tile text already exists on screen.
;
;You must configure a VWF ring buffer for text. Usually, a screen will either
;use VWF or tiletext exclusively. In that case, you may configure the ring
;buffer to overlap the tile text area so long as you do not overlap the theme's
;window tiles. If you plan to have long-lasting text, then you should manually
;allocate areas of text and draw them once, using VWFENABLE to specify a
;different ring for each string. If you plan to have both tile text and VWF
;text, then you must have VRAM1 space available to store VWF tiles, otherwise
;there is not enough space for both to coexist.
;
;This opcode implicitly resets internal VWF state (e.g. which tile has been
;drawn.)
;
;ARGUMENTS: (Via Datastack)
; VWF Ring Start   (Tile index from $8800)
; VWF Ring End     (Tile index from $8800)
WindowManager_ADVICE_OpVWFENABLE::
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ;Configure the ring buffer from arguments.
    call BugVM_PopTypedData
    ld a, c
    ld [W_WindowManager_VWFRingEnd], a
    ld a, b
    ld [W_WindowManager_VWFRingEnd + 1], a
    
    call BugVM_PopTypedData
    ld a, c
    ld [W_WindowManager_VWFRingStart], a
    ld [W_WindowManager_VWFRingWriteHead], a
    ld a, b
    ld [W_WindowManager_VWFRingStart + 1], a
    ld [W_WindowManager_VWFRingWriteHead + 1], a
    
    ld a, b
    cp 4
    jr nz, .notChoices
    ld a, 5
    ldh [REG_SVBK], a
    ld a, 1
    ld [W_Bug_ChoicePending], a
    ld a, 2
    ldh [REG_SVBK], a
    ld a, $21
    jr .ready
.notChoices
    ld a, b
    cp 5
    jr nz, .ordinaryStage
    xor a
    ld [W_WindowManager_VWFRingStart + 1], a
    ld [W_WindowManager_VWFRingWriteHead + 1], a
    ld [W_WindowManager_VWFRingEnd + 1], a
    jr .staged
.ordinaryStage
    ld a, b
    cp 3
    ld a, M_WindowManager_CompositionStateInitialized
    jr nz, .ready
    ld a, 1
    ld [W_WindowManager_VWFRingStart + 1], a
    ld [W_WindowManager_VWFRingWriteHead + 1], a
    ld [W_WindowManager_VWFRingEnd + 1], a
    ld a, c
    cp $C0
    jr nz, .staged
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $D000
    ld bc, $400
.clearStage
    ld a, $FF
    ld [hli], a
    dec bc
    ld a, b
    or c
    jr nz, .clearStage
    ld a, 2
    ldh [REG_SVBK], a
.staged
    ld a, $81
.ready
    ld [W_WindowManager_CompositionState], a
    
    xor a
    ld [W_WindowManager_CompositionShift], a
    
    ret
    
WindowManager_ADVICE_OpFWFENABLE::
    call WindowManager_ADVICE_OpVWFENABLE
    ld a, [W_WindowManager_CompositionState]
    or $40
    ld [W_WindowManager_CompositionState], a
    ret

;Disable use of the VWF.
;If the user of this opcode plans to use tiletext soon, and has used a VWF ring
;buffer overlapping the tiletext tile range, then they must reload the FWF font
;or tile output won't make sense.
;
;This opcode implicitly resets internal VWF state (e.g. which tile has been
;drawn.)
WindowManager_ADVICE_OpVWFDISABLE::
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ;Mark the VWF as initialized and ready to use.
    ld a, M_WindowManager_CompositionStateUninitialized
    ld [W_WindowManager_CompositionState], a
    
    xor a
    ld [W_WindowManager_CompositionShift], a
    
    ret
    
;Segment VWF output when we move the screen cursor, as if we had printed a new
;line.
WindowManager_ADVICE_OpSCRCURS::
    call BugVM_PopTypedData
    ld a, c
    ld [W_LCDC_PokeTileY], a
    
    call BugVM_PopTypedData
    ld a, c
    ld [W_LCDC_PokeTileX], a
    
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ld a, [W_WindowManager_CompositionState]
    cp M_WindowManager_CompositionStateUninitialized
    jr z, .usingFWF
    
.usingVWF
    jp WindowManager_ADVICE_NewlineSegment
    
.usingFWF
    ret
    
;Same for window cursor
WindowManager_ADVICE_OpWINCURS::
    call BugVM_PopTypedData
    ld a, [W_WindowManager_ContentsYMin]
    add a, c
    ld [W_LCDC_PokeTileY], a
    
    call BugVM_PopTypedData
    ld a, [W_WindowManager_ContentsXMin]
    add a, c
    ld [W_LCDC_PokeTileX], a
    
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ld a, [W_WindowManager_CompositionState]
    cp M_WindowManager_CompositionStateUninitialized
    jr z, .usingFWF
    
.usingVWF
    jp WindowManager_ADVICE_NewlineSegment
    
.usingFWF
    ret

WindowManager_ADVICE_PrintChoices::
    ld a, [W_WindowManager_ChoiceYCoord]
    inc a
    ld [W_WindowManager_ChoiceYCoord], a
    
    call WindowManager_PrintText
    
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    
    ld a, [W_WindowManager_CompositionState]
    cp M_WindowManager_CompositionStateUninitialized
    jr z, .usingFWF
    
.usingVWF
    call WindowManager_ADVICE_NewlineSegment
    
.usingFWF
    ld a, BANK(W_WindowManager_ChoiceStringStorage)
    ldh [REG_SVBK], a
    
    ret

WindowManager_ADVICE_OpTMAPCOPY::
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    pop hl
    call .tileAddress
    ld d, h
    ld e, l
    pop bc
    pop hl
    call .tileAddress
    push hl
    ld h, d
    ld l, e
    pop de
    pop bc
    ld a, c
    pop bc
    ld b, c
    ld c, a
    ldh a, [REG_VBK]
    push af
    di
    ld a, b
    cp 1
    jr nz, .waitVisible
    ld a, c
    cp 15
    jr nc, .waitVisible
    push bc
    ld a, d
    and 3
    rrca
    rrca
    ld b, a
    ld a, e
    and $E0
    rrca
    rrca
    or b
    cp 32
    jr c, .useVBlank
    cp 129
    jr nc, .useVBlank
    ld b, a
    ld a, c
    cp 7
    jr c, .waitOutsideRow
    push hl
    add a
    add 4
    ld c, a
    add 8
    ld h, a
.waitOutsideWideRow
    ldh a, [REG_LY]
    sub b
    add c
    cp h
    jr c, .waitOutsideWideRow
    pop hl
    jr .outsideRowReady
.waitOutsideRow
    ldh a, [REG_LY]
    sub b
    add 16
    cp 24
    jr c, .waitOutsideRow
.outsideRowReady
    pop bc
    xor a
.smallBankLoop
    ldh [REG_VBK], a
    push af
    push bc
    push hl
    push de
.smallColumnLoop
.waitTransfer
    ldh a, [REG_STAT]
    and 2
    jr z, .waitTransfer
.waitHBlank
    ldh a, [REG_STAT]
    and 2
    jr nz, .waitHBlank
    ld a, [hli]
    ld [de], a
    inc de
    dec c
    jr nz, .smallColumnLoop
    pop de
    pop hl
    pop bc
    pop af
    inc a
    cp 2
    jr nz, .smallBankLoop
    jr .copyDone
.useVBlank
    pop bc
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    xor a
.bankLoop
    ldh [REG_VBK], a
    push af
    push bc
    push hl
    push de
.rowLoop
    push bc
    push hl
    push de
.columnLoop
    ld a, [hli]
    ld [de], a
    inc de
    dec c
    jr nz, .columnLoop
    pop de
    pop hl
    pop bc
    ld a, l
    add 32
    ld l, a
    jr nc, .sourceRowReady
    inc h
.sourceRowReady
    ld a, e
    add 32
    ld e, a
    jr nc, .destinationRowReady
    inc d
.destinationRowReady
    dec b
    jr nz, .rowLoop
    pop de
    pop hl
    pop bc
    pop af
    inc a
    cp 2
    jr nz, .bankLoop
.copyDone
    pop af
    ldh [REG_VBK], a
    ei
    ret

.tileAddress
    ld h, 0
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    add hl, hl
    ld a, l
    add c
    ld l, a
    ld a, h
    adc $98
    ld h, a
    ret

WindowManager_ADVICE_PokeVWFField::
    push af
    ld a, [W_WindowManager_CompositionState]
    bit 4, a
    jr nz, .cached
    pop af
    jp LCDC_PokeTilemap
.cached
    pop af
    ret

WindowManager_ADVICE_CacheTile::
    push hl
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_WindowManager_CacheVRAMBase]
    ld c, a
    ld a, [W_WindowManager_CacheVRAMBase + 1]
    ld b, a
    ld a, e
    sub c
    ld e, a
    ld a, d
    sbc b
    ld d, a
    jp nz, .guard
    ld a, [W_WindowManager_CacheSize]
    cp e
    jp z, .guard
    jp c, .guard
    ld a, [W_WindowManager_CacheTarget]
    ld c, a
    ld a, [W_WindowManager_CacheTarget + 1]
    ld b, a
    ld h, d
    ld l, e
    add hl, bc
    ld d, h
    ld e, l
    pop hl
    ld a, 2
    ldh [REG_SVBK], a
    ld a, l
    add 15
    ld l, a
    ld a, h
    adc 0
    ld h, a
    REPT 8
        ld a, [hld]
        ld b, a
        ld a, [hld]
        ld c, a
        push bc
    ENDR
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_WindowManager_CacheBank]
    ldh [REG_SVBK], a
    REPT 8
        pop bc
        ld a, c
        ld [de], a
        inc de
        ld a, b
        ld [de], a
        inc de
    ENDR
    ld a, 2
    ldh [REG_SVBK], a
    ret
.guard
    pop hl
    ld a, 2
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_PrepareCachedField::
    push bc
    push de
    push hl
    xor a
    ld [W_WindowManager_CacheSkip], a
    ld a, h
    cp $D0
    jr nz, .canReuse
    ld a, l
    and a
    jr z, .compare
.canReuse
    ld a, $20
    ld [W_WindowManager_CacheSkip], a
.compare
    ld a, d
    cp 4
    jr nz, .levelKey
    ld hl, W_WindowManager_CacheLastName
    ld de, $CBF0
    ld b, $10
    jr .compareKey
.levelKey
    ld hl, W_WindowManager_CacheLastLevel
    ld de, $CBC4
    ld b, 1
.compareKey
    ld a, [de]
    cp [hl]
    jr z, .keyByteEqual
    push af
    xor a
    ld [W_WindowManager_CacheSkip], a
    pop af
.keyByteEqual
    ld [hli], a
    inc de
    dec b
    jr nz, .compareKey
    pop hl
    pop de
    pop bc
    ld a, [W_WindowManager_CacheSkip]
    and a
    jr z, .newField
    push bc
    push de
    push hl
    ld a, d
    ldh [REG_SVBK], a
    ld d, h
    ld e, l
    ld a, l
    sub c
    ld l, a
    ld a, h
    sbc 0
    ld h, a
    ld b, c
.copyField
    ld a, [hli]
    ld [de], a
    inc de
    dec b
    jr nz, .copyField
    pop hl
    pop de
    pop bc
    ld a, $20
    ret
.newField
    push bc
    push de
    push hl
    ld a, d
    ldh [REG_SVBK], a
    ld b, c
    ld a, $FF
.clearField
    ld [hli], a
    dec b
    jr nz, .clearField
    pop hl
    pop de
    pop bc
    xor a
    ret

WindowManager_ADVICE_OpVWFCACHE::
    call BugVM_PopTypedData
    ld a, b
    cp 2
    jp nc, WindowManager_ADVICE_ShopField
    push bc
    call BugVM_PopTypedData
    ld h, 0
    ld l, c
    pop bc
    ld a, c
    and a
    jr nz, .level
    REPT 7
        add hl, hl
    ENDR
    ld d, 4
    ld e, $30
    ld c, $80
    jr .configured
.level
    REPT 6
        add hl, hl
    ENDR
    ld d, 5
    ld e, $66
    ld c, $40
.configured
    ld a, h
    add $D0
    ld h, a
    ld a, 5
    ldh [REG_SVBK], a
    ld a, l
    ld [W_WindowManager_CacheTarget], a
    ld a, h
    ld [W_WindowManager_CacheTarget + 1], a
    ld a, d
    ld [W_WindowManager_CacheBank], a
    ld a, c
    ld [W_WindowManager_CacheSize], a
    ld a, e
    swap a
    and $F0
    ld [W_WindowManager_CacheVRAMBase], a
    ld a, e
    swap a
    and $0F
    add $88
    ld [W_WindowManager_CacheVRAMBase + 1], a
    call WindowManager_ADVICE_PrepareCachedField
    push af
    ld a, 2
    ldh [REG_SVBK], a
    ld a, e
    ld [W_WindowManager_VWFRingStart], a
    ld [W_WindowManager_VWFRingWriteHead], a
    ld a, c
    cp $80
    ld a, 8
    jr z, .endReady
    ld a, 3
.endReady
    add e
    ld [W_WindowManager_VWFRingEnd], a
    xor a
    ld [W_WindowManager_VWFRingStart + 1], a
    ld [W_WindowManager_VWFRingWriteHead + 1], a
    ld [W_WindowManager_VWFRingEnd + 1], a
    ld [W_WindowManager_CompositionShift], a
    pop af
    or $11
    ld b, a
    ld a, c
    cp $40
    ld a, b
    jr nz, .cacheFontReady
    or $40
.cacheFontReady
    ld [W_WindowManager_CompositionState], a
    ld hl, W_WindowManager_CompositionArea
    ld b, $20
    ld a, $FF
.clearComposition
    ld [hli], a
    dec b
    jr nz, .clearComposition
    ret

WindowManager_ADVICE_OpVWFLOAD::
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    REPT 4
        sla c
        rl b
    ENDR
    push bc
    call BugVM_PopTypedData
    ld a, 5
    ldh [REG_SVBK], a
    xor a
    ld [W_Item_FooterPending], a
    ld a, b
    cp $0F
    jr nz, .fileReady
    ld a, c
    cp $F5
    jr nz, .fileReady
    ld a, 1
    ld [W_Item_FooterPending], a
.fileReady
    ld a, b
    cp $0F
    jr nz, .regularFile
    ld a, c
    cp $E0
    jr c, .regularFile
    cp $E5
    jr c, .stageBugFile
    cp $E9
    jr c, .regularFile
    cp $ED
    jr nc, .regularFile
.stageBugFile
    pop de
    pop hl
    ld a, 5
    ldh [REG_SVBK], a
    xor a
    ld [W_Bug_DescriptionPending], a
    ld [W_Bug_ChoicePending], a
    ld [W_Bug_EquipCount], a
    ld [W_Bug_PortraitPending], a
    ld a, l
    ld [W_Bug_StaticCount], a
    pop hl
    ld a, l
    ld [W_Bug_StaticTarget], a
    ld a, h
    ld [W_Bug_StaticTarget + 1], a
    pop af
    ld a, [W_Bug_StaticCount]
    ld hl, $D400
    call PatchSupport_ReadTileStrip
    ld a, [W_MobileMenu_ActiveScreen]
    cp 8
    jr nz, .staticStaged
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Bug_StaticCount]
    dec a
    push af
    xor a
    ld [W_Bug_StaticCount], a
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $8C00
    ld de, $D400
    di
.staticWaitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .staticWaitVisible
.staticWaitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .staticWaitVBlank
    pop af
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ei
.staticStaged
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret
.regularFile
    ld a, 1
    ldh [REG_SVBK], a
    ld de, $D000
    call PatchSupport_ReadWholeFile
    call .prepareItemMap
    pop hl
    ld a, h
    add $D0
    ld h, a
    pop bc
    ld a, c
    pop de
    pop bc
    push af
    ld a, c
    ldh [REG_VBK], a
    pop af
    ld b, a
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, h
    ldh [$FF51], a
    ld a, l
    ldh [$FF52], a
    ld a, d
    and $1F
    ldh [$FF53], a
    ld a, e
    ldh [$FF54], a
    ld a, b
    dec a
    ldh [$FF55], a
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Item_FooterPending]
    and a
    jr z, .copyDone
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $D000
    ld hl, $9800
    xor a
    ldh [REG_VBK], a
    ld a, 35
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld de, $D240
    ld a, 1
    ldh [REG_VBK], a
    ld a, 35
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ldh a, [REG_LCDC]
    and $F7
    ldh [REG_LCDC], a
.copyDone
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ei
    ret

.prepareItemMap
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Item_FooterPending]
    and a
    jp z, .mapReady
    ld hl, $D300
    ld a, [W_MobileMenu_ActiveScreen]
    cp $37
    jr c, .mobileItemMap
    sub $2C
.mobileItemMap
    sub $0B
    jr z, .mapSourceReady
    ld b, a
    ld de, 720
.mapSource
    add hl, de
    dec b
    jr nz, .mapSource
.mapSourceReady
    ld de, $D000
    ld b, 18
.prepareRow
    push bc
    push de
    ld a, 1
    ldh [REG_SVBK], a
    ld de, $C300
    ld c, 40
.readRow
    ld a, [hli]
    ld [de], a
    inc de
    dec c
    jr nz, .readRow
    pop de
    push hl
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $C300
    ld c, 20
.tileIDs
    ld a, [hli]
    ld [de], a
    inc de
    inc hl
    dec c
    jr nz, .tileIDs
    ld c, 12
    ld a, $20
.padIDs
    ld [de], a
    inc de
    dec c
    jr nz, .padIDs
    push de
    ld a, e
    add $20
    ld e, a
    ld a, d
    adc 2
    ld d, a
    ld hl, $C301
    ld c, 20
.tileAttributes
    ld a, [hli]
    ld [de], a
    inc de
    inc hl
    dec c
    jr nz, .tileAttributes
    ld c, 12
    ld a, 7
.padAttributes
    ld [de], a
    inc de
    dec c
    jr nz, .padAttributes
    pop de
    pop hl
    pop bc
    dec b
    jr nz, .prepareRow
.mapReady
    ld a, 1
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_OpVWFCENTER::
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    ld h, b
    ld l, c
    pop de
    pop bc
    ldh a, [REG_SVBK]
    push af
    push bc
    push hl
    push de
    ld a, 2
    ldh [REG_SVBK], a
    ld h, b
    ld l, c
    ld b, 0
.measure
    ld a, [hli]
    and a
    jr z, .measured
    call WindowManager_ADVICE_GetMetricsWidth
    add b
    ld b, a
    jr .measure
.measured
    pop de
    ld a, e
    sub b
    jr nc, .fits
    xor a
.fits
    srl a
    ld e, a
    pop hl
    ld a, l
    add e
    ld b, a
    and 7
    ld [W_WindowManager_CompositionShift], a
    ld a, [W_WindowManager_CompositionState]
    and $F1
    ld [W_WindowManager_CompositionState], a
    ld a, b
    srl a
    srl a
    srl a
    ld [W_LCDC_PokeTileX], a
    ld a, [W_WindowManager_CompositionBackground]
    ld d, a
    ld a, [W_WindowManager_CompositionBackground + 1]
    ld e, a
    ld hl, W_WindowManager_CompositionArea
    ld b, 16
.clear
    ld a, d
    ld [hli], a
    ld a, e
    ld [hli], a
    dec b
    jr nz, .clear
    pop bc
    call PatchSupport_PrintText
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_OpTMAPPAIR::
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    pop hl
    call WindowManager_ADVICE_OpTMAPCOPY.tileAddress
    push hl
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    pop hl
    call WindowManager_ADVICE_OpTMAPCOPY.tileAddress
    pop de
    pop bc
    ldh a, [REG_VBK]
    push af
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    xor a
.bankLoop
    ldh [REG_VBK], a
    push af
    push bc
    push hl
    push de
    ld b, 2
.rowLoop
    push bc
    push hl
    push de
.columnLoop
    ld a, [hli]
    ld [de], a
    inc de
    dec c
    jr nz, .columnLoop
    pop de
    pop hl
    pop bc
    ld a, l
    add 16
    ld l, a
    jr nc, .sourceReady
    inc h
.sourceReady
    ld a, e
    add 64
    ld e, a
    jr nc, .destinationReady
    inc d
.destinationReady
    dec b
    jr nz, .rowLoop
    pop de
    pop hl
    pop bc
    pop af
    inc a
    cp 2
    jr nz, .bankLoop
.copyDone
    pop af
    ldh [REG_VBK], a
    ei
    ret

WindowManager_ADVICE_OpVWFNUMR::
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    ld d, b
    ld e, c
    ld hl, $C300
    call $0E0E
    ldh a, [REG_SVBK]
    push af
    ld a, BANK(W_WindowManager_CompositionState)
    ldh [REG_SVBK], a
    ld hl, $C300
.skipPadding
    ld a, [hli]
    cp $20
    jr z, .skipPadding
    dec hl
    push hl
    ld b, 0
.measure
    ld a, [hli]
    and a
    jr z, .measured
    call WindowManager_ADVICE_GetMetricsWidth
    add b
    ld b, a
    jr .measure
.measured
    ld d, b
    pop bc
    pop af
    pop hl
    push af
    push bc
    ld a, l
    sub d
    ld b, a
    and 7
    ld [W_WindowManager_CompositionShift], a
    ld a, b
    srl a
    srl a
    srl a
    ld [W_LCDC_PokeTileX], a
    ld a, [W_WindowManager_CompositionBackground]
    ld d, a
    ld a, [W_WindowManager_CompositionBackground + 1]
    ld e, a
    ld hl, W_WindowManager_CompositionArea
    REPT 16
        ld a, d
        ld [hli], a
        ld a, e
        ld [hli], a
    ENDR
    pop bc
    call WindowManager_PrintText
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_OpVWFBUG::
    ld a, [W_MobileMenu_ActiveScreen]
    sub 3
    cp 4
    jp c, WindowManager_ADVICE_StatsPortrait
    ld a, [W_MobileMenu_ActiveScreen]
    cp 7
    jp z, WindowManager_ADVICE_ChipName
    ld a, [W_MobileMenu_ActiveScreen]
    cp 8
    jp z, WindowManager_ADVICE_MoveDescription
    ld a, [W_MobileMenu_ActiveScreen]
    sub $0B
    cp 3
    jp c, WindowManager_ADVICE_ItemDescription
    ld a, [W_MobileMenu_ActiveScreen]
    sub $37
    cp 2
    jp c, WindowManager_ADVICE_ItemDescription
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    ld h, 0
    ld l, c
    add hl, hl
    ld a, h
    add $D0
    ld h, a
    pop bc
    ld b, c
    ld c, 0
    ld a, b
    and a
    ret z
.copyName
    ld a, 3
    ldh [REG_SVBK], a
    ld a, [hl]
    push bc
    push hl
    push af
    ld h, 0
    ld l, c
    REPT 7
        add hl, hl
    ENDR
    ld a, h
    add $D0
    ld h, a
    pop af
    push hl
    ld l, a
    and $80
    rlca
    add LOW(M_AccessPoint_SalvageNames)
    ld c, a
    ld a, l
    and $7F
    ld h, 0
    ld l, a
    REPT 7
        add hl, hl
    ENDR
    ld d, h
    ld e, l
    pop hl
    ld b, HIGH(M_AccessPoint_SalvageNames)
    call PatchSupport_CacheBugName
    pop hl
    inc hl
    inc hl
    pop bc
    inc c
    dec b
    jr nz, .copyName
    ret

WindowManager_ADVICE_OpVWFPAGE::
    ld a, [W_MobileMenu_ActiveScreen]
    sub $26
    cp 2
    jp c, WindowManager_ADVICE_BugTextCommit
    ld a, [W_MobileMenu_ActiveScreen]
    sub $0E
    cp 3
    jp c, WindowManager_ADVICE_BugTextCommit
    ld a, [W_MobileMenu_ActiveScreen]
    dec a
    cp 8
    jp c, WindowManager_ADVICE_BugTextCommit
    ld a, [W_MobileMenu_ActiveScreen]
    sub $0B
    cp 3
    jp c, WindowManager_ADVICE_ItemPage
    ld a, [W_MobileMenu_ActiveScreen]
    sub $37
    cp 3
    jp c, WindowManager_ADVICE_ItemPage
    ld a, [W_MobileMenu_ActiveScreen]
    cp 9
    jp z, WindowManager_ADVICE_BugListPage
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    ld a, c
    pop bc
    ld b, c
    ld c, a
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    push bc
    ld a, 5
    ldh [REG_SVBK], a
    ld hl, W_WindowManager_CacheWhite
    ld b, $80
    ld a, $FF
.white
    ld [hli], a
    dec b
    jr nz, .white
    pop bc
    push bc
    ld d, 0
    ld e, c
    REPT 7
        sla e
        rl d
    ENDR
    ld a, d
    add $D0
    ld d, a
    ld hl, $8B00
    xor a
    ldh [REG_VBK], a
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, 4
    ldh [REG_SVBK], a
    ld a, b
    and a
    jr z, .namesDone
.names
    ld a, 7
    call .dma
    ld a, e
    add $80
    ld e, a
    ld a, d
    adc 0
    ld d, a
    ld a, l
    add $90
    ld l, a
    ld a, h
    adc 0
    ld h, a
    dec b
    jr nz, .names
.namesDone
    pop bc
    push bc
    ld a, [$CC40]
    cp $20
    ld a, 6
    jr nz, .nameRowCountReady
    dec a
.nameRowCountReady
    sub b
    jr z, .levelsReady
    ld b, a
    ld de, W_WindowManager_CacheWhite
    ld a, 5
    ldh [REG_SVBK], a
.blankNames
    ld a, 7
    call .dma
    ld a, l
    add $90
    ld l, a
    ld a, h
    adc 0
    ld h, a
    dec b
    jr nz, .blankNames
.levelsReady
    ld a, [$CC40]
    cp $20
    jr z, .cursorReady
    pop bc
    push bc
    ld d, 0
    ld e, c
    REPT 6
        sla e
        rl d
    ENDR
    ld a, d
    add $D0
    ld d, a
    ld hl, $8E60
    ld a, 5
    ldh [REG_SVBK], a
    ld a, b
    and a
    jr z, .levelsDone
.levels
    ld a, 3
    call .dma
    ld a, e
    add $40
    ld e, a
    ld a, d
    adc 0
    ld d, a
    ld a, l
    add $40
    ld l, a
    ld a, h
    adc 0
    ld h, a
    dec b
    jr nz, .levels
.levelsDone
    pop bc
    push bc
    ld a, 6
    sub b
    jr z, .cursorReady
    ld b, a
    ld de, W_WindowManager_CacheWhite
.blankLevels
    ld a, 3
    call .dma
    ld a, l
    add $40
    ld l, a
    ld a, h
    adc 0
    ld h, a
    dec b
    jr nz, .blankLevels
.cursorReady
    pop bc
    ld a, b
    and a
    ld a, $FE
    jr z, .cursorSelectedReady
    ld a, [$C6BA]
.cursorSelectedReady
    ld c, a
    ld b, 6
    ld hl, $9907
    ld a, [$CC40]
    cp $20
    jr nz, .cursorOriginReady
    dec b
    ld hl, $9887
.cursorOriginReady
    ld de, $20
.cursorRow
    xor a
    ldh [REG_VBK], a
    ld a, [$CC40]
    cp $20
    ld a, 6
    jr nz, .cursorRowCountReady
    dec a
.cursorRowCountReady
    sub b
    cp c
    ld a, $20
    jr nz, .cursorTileReady
    ld a, $FF
.cursorTileReady
    ld [hl], a
    ld a, 1
    ldh [REG_VBK], a
    ld [hl], 7
    add hl, de
    dec b
    jr nz, .cursorRow
.pageDone
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ei
    ret
.dma
    push bc
    ld c, a
    ld a, d
    ldh [$FF51], a
    ld a, e
    ldh [$FF52], a
    ld a, h
    and $1F
    ldh [$FF53], a
    ld a, l
    ldh [$FF54], a
    ld a, c
    ldh [$FF55], a
    pop bc
    ret

WindowManager_ADVICE_BugListPage::
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    ld d, c
    pop bc
    ld e, c
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, 5
    ldh [REG_SVBK], a
    ld a, d
    ld [W_BugList_Page], a
    ld a, e
    ld [W_BugList_Count], a
    xor a
    ld [W_BugList_Row], a
.row
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_BugList_Count]
    ld b, a
    ld a, [W_BugList_Row]
    cp b
    jp nc, .blank
    ld b, a
    ld a, [W_BugList_Page]
    add b
    ld h, 0
    ld l, a
    add hl, hl
    ld a, h
    add $D0
    ld h, a
    ld a, 3
    ldh [REG_SVBK], a
    ld a, [hl]
    ld c, a
    ld a, 5
    ldh [REG_SVBK], a
    ld a, c
    ld [W_BugList_Species], a
    ld h, 0
    ld l, a
    REPT 6
        add hl, hl
    ENDR
    ld d, h
    ld e, l
    ld hl, $C300
    ld a, 4
.numberPart
    push af
    push de
    push hl
    ld bc, M_MobileMenu_BugListNumbers
    call PatchSupport_ReadBugFSFile
    pop de
    ld hl, W_PatchUtils_FileBuffer
    ld b, 16
.numberBytes
    ld a, [hli]
    ld [de], a
    inc de
    dec b
    jr nz, .numberBytes
    ld h, d
    ld l, e
    pop de
    ld a, e
    add 16
    ld e, a
    jr nc, .numberOffsetReady
    inc d
.numberOffsetReady
    pop af
    dec a
    jr nz, .numberPart
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $C300
    ld de, $D000
    ld b, 64
.numberCopy
    ld a, [hli]
    ld [de], a
    inc de
    dec b
    jr nz, .numberCopy
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_BugList_Species]
    ld c, a
    ld b, 0
    ld hl, $3CF0
    add hl, bc
    ld b, h
    ld c, l
    call BugVM_ReadPredicateArray
    ld a, b
    or c
    jr nz, .markerReady
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $D030
    ld b, 16
    ld a, $FF
.blankMarker
    ld [hli], a
    dec b
    jr nz, .blankMarker
.markerReady
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_BugList_Species]
    ld l, a
    and $80
    rlca
    add LOW(M_AccessPoint_SalvageNames)
    ld c, a
    ld b, HIGH(M_AccessPoint_SalvageNames)
    ld a, l
    and $7F
    ld h, 0
    ld l, a
    REPT 7
        add hl, hl
    ENDR
    ld d, h
    ld e, l
    ld hl, $D080
    call PatchSupport_CacheBugName
    jr .upload
.blank
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $D000
    ld b, 0
    ld a, $FF
.blankBytes
    ld [hli], a
    dec b
    jr nz, .blankBytes
.upload
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_BugList_Row]
    add $8B
    ld h, a
    ld l, $80
    xor a
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $D000
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, 3
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld l, 0
    ld de, $D080
    ld a, 7
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_BugList_Row]
    ld c, a
    add 9
    ld h, 0
    ld l, a
    REPT 5
        add hl, hl
    ENDR
    ld a, h
    add $98
    ld h, a
    ld a, l
    add 2
    ld l, a
    ld a, c
    swap a
    add $B8
    ld b, a
    push hl
    ld c, 3
.numberTiles
    ld a, b
    ld [hli], a
    inc b
    dec c
    jr nz, .numberTiles
    ld a, b
    sub 11
    ld b, a
    ld c, 8
.nameTiles
    ld a, b
    ld [hli], a
    inc b
    dec c
    jr nz, .nameTiles
    ld a, l
    add 3
    ld l, a
    ld a, b
    add 3
    ld [hl], a
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld a, 7
    ld b, 11
.textAttributes
    ld [hli], a
    dec b
    jr nz, .textAttributes
    ld a, l
    add 3
    ld l, a
    ld a, 7
    ld [hl], a
    ld a, [W_BugList_Row]
    and a
    jr nz, .rowDone
    ld hl, $9921
    ld de, 32
    ld b, 5
.clearCursors
    xor a
    ldh [REG_VBK], a
    ld [hl], $D6
    inc a
    ldh [REG_VBK], a
    ld [hl], $0C
    add hl, de
    dec b
    jr nz, .clearCursors
.rowDone
    ei
    ld a, 5
    ldh [REG_SVBK], a
    ld hl, W_BugList_Row
    inc [hl]
    ld a, [hl]
    cp 5
    jp c, .row
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ItemRecord::
    ld e, a
    ld a, 5
    ldh [REG_SVBK], a
    ld a, e
    ld [W_Item_ID], a
    ld bc, M_MobileMenu_ItemTools
    ld a, [W_MobileMenu_ActiveScreen]
    cp $0C
    jr z, .chipRecord
    cp $38
    jr nz, .checkKeys
.chipRecord
    ld bc, M_MobileMenu_ItemChips
.checkKeys
    cp $0D
    jr nz, .offset
    ld bc, M_MobileMenu_ItemPasswords
    ld a, e
    sub 51
    ld e, a
.offset
    ld h, 0
    ld l, e
    REPT 10
        add hl, hl
    ENDR
    ld d, h
    ld e, l
    ret

WindowManager_ADVICE_ItemPage::
    ld a, [W_MobileMenu_ActiveScreen]
    cp $39
    jp z, WindowManager_ADVICE_ShopBugPage
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    ld d, c
    pop bc
    ld e, c
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, 5
    ldh [REG_SVBK], a
    ld a, d
    ld [W_Item_Page], a
    ld a, e
    ld [W_Item_Count], a
    xor a
    ld [W_Item_Row], a
.row
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Item_Count]
    ld b, a
    ld a, [W_Item_Row]
    cp b
    jp nc, .blank
    ld a, [$CC90]
    cp 5
    jp z, .partyRow
    ld a, [W_Item_Row]
    ld b, a
    ld a, [W_Item_Page]
    add b
    ld h, 0
    ld l, a
    add hl, hl
    ld a, h
    add $D0
    ld h, a
    ld a, 3
    ldh [REG_SVBK], a
    ld a, [hl]
    push af
    ld l, a
    ld h, 0
    add hl, hl
    ld de, $CE60
    ld a, [W_MobileMenu_ActiveScreen]
    cp $0C
    jr z, .chipQuantity
    cp $38
    jr nz, .quantityAddress
.chipQuantity
    ld de, $CE00
.quantityAddress
    add hl, de
    ld a, [hli]
    ld b, a
    ld a, [hl]
    and a
    ld a, b
    jr nz, .maximumQuantity
    cp 100
    jr c, .quantityReady
.maximumQuantity
    ld a, 99
.quantityReady
    ld b, a
    ld a, 5
    ldh [REG_SVBK], a
    ld a, b
    ld [W_Item_Quantity], a
    pop af
    call WindowManager_ADVICE_ItemRecord
    ld hl, $D000
    ld a, 13
    call PatchSupport_ReadTileStrip
    jr .upload
.partyRow
    ld a, [W_Item_Row]
    ld h, 0
    ld l, a
    REPT 7
        add hl, hl
    ENDR
    ld a, h
    add $D0
    ld h, a
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $D800
    ld b, 128
.partyCopy
    ld a, [hli]
    ld [de], a
    inc de
    dec b
    jr nz, .partyCopy
    ld b, 80
    ld a, $FF
.partyBlank
    ld [de], a
    inc de
    dec b
    jr nz, .partyBlank
    jr .upload
.blank
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $D000
    ld a, [$CC90]
    cp 5
    jr nz, .blankDestination
    ld h, $D8
.blankDestination
    ld b, 208
    ld a, $FF
.blankBytes
    ld [hli], a
    dec b
    jr nz, .blankBytes
.upload
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Item_Row]
    add $88
    ld h, a
    ld l, 0
    cp $89
    jr z, .preserveAlias
    cp $8A
    jr nz, .destinationReady
.preserveAlias
    ld l, $10
.destinationReady
    xor a
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $D000
    ld a, [$CC90]
    cp 5
    jr nz, .sourceReady
    ld d, $D8
.sourceReady
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, 12
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Item_Row]
    ld c, a
    inc a
    ld h, 0
    ld l, a
    REPT 5
        add hl, hl
    ENDR
    ld a, h
    add $98
    ld h, a
    ld a, l
    add 2
    ld l, a
    ld a, c
    swap a
    add $80
    ld b, a
    ld a, c
    cp 1
    jr z, .aliasTile
    cp 2
    jr nz, .tileReady
.aliasTile
    inc b
.tileReady
    push hl
    ld c, 13
.nameTiles
    ld a, b
    ld [hli], a
    inc b
    dec c
    jr nz, .nameTiles
    ld a, [W_Item_Count]
    ld b, a
    ld a, [W_Item_Row]
    cp b
    jr nc, .noQuantity
    ld a, [$CC90]
    cp 5
    jr z, .noQuantity
    ld a, [W_MobileMenu_ActiveScreen]
    cp $0D
    jr z, .noQuantity
    ld a, [W_Item_Quantity]
    ld b, 0
.tens
    cp 10
    jr c, .digits
    sub 10
    inc b
    jr .tens
.digits
    add $30
    ld c, a
    ld a, b
    and a
    ld a, $20
    jr z, .tensReady
    ld a, b
    add $30
.tensReady
    ld [hli], a
    ld a, c
    ld [hli], a
    ld [hl], $2A
    jr .attributes
.noQuantity
    ld a, $20
    ld [hli], a
    ld [hli], a
    ld [hl], a
.attributes
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld a, 7
    ld b, 16
.textAttributes
    ld [hli], a
    dec b
    jr nz, .textAttributes
    ld a, [W_Item_Row]
    and a
    jr nz, .finishRow
    ld hl, $9821
    ld de, 32
    ld b, 7
.clearCursors
    xor a
    ldh [REG_VBK], a
    ld [hl], $D6
    inc a
    ldh [REG_VBK], a
    ld [hl], $0C
    add hl, de
    dec b
    jr nz, .clearCursors
    xor a
    ldh [REG_VBK], a
    ld hl, $9832
    ld [hl], $D6
    ld l, $F2
    ld [hl], $D6
    ld a, 1
    ldh [REG_VBK], a
    ld [hl], $0C
    ld l, $32
    ld [hl], $0C
.finishRow
    ld a, [W_Item_Row]
    cp 6
    jr nz, .rowDone
    ld a, [$CC90]
    cp 3
    jr nc, .rowDone
    ld a, [$CCA0]
    cp 8
    jr c, .noScrollArrows
    ld b, a
    ld a, [W_Item_Page]
    and a
    jr z, .arrowModeReady
    ld c, a
    ld a, b
    sub c
    cp 8
    ld a, 1
    jr nc, .arrowModeReady
    ld a, [$C4F2]
.arrowModeReady
    ld [$C4F0], a
    ld d, a
    ld b, $20
    and a
    jr z, .upArrowReady
    ld b, 9
.upArrowReady
    ld a, [$C4F2]
    ld c, a
    ld a, d
    cp c
    ld c, $20
    jr nc, .drawScrollArrows
    ld c, 10
    jr .drawScrollArrows
.noScrollArrows
    xor a
    ld [$C4F0], a
    ld b, $20
    ld c, b
.drawScrollArrows
    xor a
    ldh [REG_VBK], a
    ld hl, $9832
    ld [hl], b
    ld l, $F2
    ld [hl], c
    ld a, 1
    ldh [REG_VBK], a
    ld [hl], 7
    ld l, $32
    ld [hl], 7
.rowDone
    ei
    ld a, 5
    ldh [REG_SVBK], a
    ld hl, W_Item_Row
    inc [hl]
    ld a, [hl]
    cp 7
    jp c, .row
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ItemDescription::
    call BugVM_PopTypedData
    ld e, c
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, e
    call WindowManager_ADVICE_ItemRecord
    inc d
    ld hl, $D000
    ld a, 36
    call PatchSupport_ReadTileStrip
    ld hl, $8800
    ld de, $D000
    ld a, 1
    ldh [REG_VBK], a
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, 35
    call WindowManager_ADVICE_OpVWFPAGE.dma
    xor a
    ldh [REG_VBK], a
    ld hl, $9941
    ld d, $80
    ld b, 2
.row
    ld c, 18
.tiles
    ld a, d
    ld [hli], a
    inc d
    dec c
    jr nz, .tiles
    ld a, l
    add 46
    ld l, a
    jr nc, .rowAddress
    inc h
.rowAddress
    dec b
    jr nz, .row
    ld hl, $9941
    ld a, 1
    ldh [REG_VBK], a
    ld b, 2
.attributeRow
    ld c, 18
.attribute
    ld [hl], $0F
    inc hl
    dec c
    jr nz, .attribute
    ld a, l
    add 46
    ld l, a
    jr nc, .attributeAddress
    inc h
.attributeAddress
    dec b
    jr nz, .attributeRow
.copyDone
    ei
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_MoveDescription::
    call BugVM_PopTypedData
    ld a, c
    ldh a, [REG_SVBK]
    push af
    ld a, c
    and $C0
    rlca
    rlca
    ld b, a
    ld a, $E8
    sub b
    ld b, $0F
    push af
    ld a, c
    and $3F
    ld d, 0
    ld e, a
    REPT 10
        sla e
        rl d
    ENDR
    pop af
    ld c, a
    ld hl, $DA00
    ld a, 54
    call PatchSupport_ReadTileStrip
    ld a, 5
    ldh [REG_SVBK], a
    ld a, 1
    ld [W_Bug_DescriptionPending], a
    ld a, [W_LCDC_SetAttrVal]
    push af
    ld a, 7
    ld [W_LCDC_SetAttrVal], a
    ld a, 2
    ld [W_LCDC_PokeTileX], a
    ld a, 7
    ld [W_LCDC_PokeTileY], a
    ld a, $CF
    ld b, 5
    call .field
    ld a, 2
    ld [W_LCDC_PokeTileX], a
    ld a, 8
    ld [W_LCDC_PokeTileY], a
    ld a, $D4
    ld b, 5
    call .field
    ld a, 1
    ld [W_LCDC_PokeTileX], a
    ld a, 10
    ld [W_LCDC_PokeTileY], a
    ld a, $80
    ld b, 18
    call .field
    ld a, 1
    ld [W_LCDC_PokeTileX], a
    ld a, 11
    ld [W_LCDC_PokeTileY], a
    ld a, $92
    ld b, 18
    call .field
    ld a, 1
    ld [W_LCDC_PokeTileX], a
    ld a, 12
    ld [W_LCDC_PokeTileY], a
    ld a, $A4
    ld b, 18
    call .field
    pop af
    ld [W_LCDC_SetAttrVal], a
    pop af
    ldh [REG_SVBK], a
    ret
.field
    push af
    ldh [H_LCDC_SetTileVal], a
    push bc
    call LCDC_PokeTilemap
    ld a, [W_LCDC_PokeTileX]
    inc a
    ld [W_LCDC_PokeTileX], a
    pop bc
    pop af
    inc a
    dec b
    jr nz, .field
    ret

WindowManager_ADVICE_BugTextCommit::
    ldh a, [REG_SVBK]
    push af
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Bug_ChoicePending]
    and a
    jr z, .normalText
    xor a
    ld [W_Bug_ChoicePending], a
    pop af
    ldh [REG_SVBK], a
    jp WindowManager_ADVICE_BugChoices
.normalText
    pop af
    ldh [REG_SVBK], a
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, 4
    ldh [REG_SVBK], a
    ld a, 1
    ldh [REG_VBK], a
    ld de, $D000
    ld hl, $9400
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, [W_MobileMenu_ActiveScreen]
    ld b, 50
    cp $26
    jr z, .nameCount
    cp $10
    jr z, .nameCount
    ld b, 30
    cp $27
    jr z, .nameCount
    cp $0E
    jr z, .nameCount
    cp $0F
    jr z, .nameCount
    cp 1
    jr z, .nameCount
    ld b, 50
    cp 2
    jr z, .nameCount
    ld b, 44
    cp 7
    jr z, .nameCount
    ld b, 58
    cp 8
    jr z, .nameCount
    ld b, 59
    cp 5
    jr z, .nameCount
    ld b, 23
.nameCount
    ld a, b
    dec a
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Bug_StaticCount]
    and a
    jr z, .noStatic
    dec a
    push af
    ld a, [W_Bug_StaticTarget]
    ld l, a
    ld a, [W_Bug_StaticTarget + 1]
    ld h, a
    xor a
    ld [W_Bug_StaticCount], a
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $D400
    pop af
    call WindowManager_ADVICE_OpVWFPAGE.dma
.noStatic
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Bug_DescriptionPending]
    and a
    jr z, .ready
    xor a
    ld [W_Bug_DescriptionPending], a
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $DA00
    ld hl, $8800
    ld a, 53
    call WindowManager_ADVICE_OpVWFPAGE.dma
.ready
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Bug_PortraitPending]
    and a
    jr z, .noPortrait
    xor a
    ld [W_Bug_PortraitPending], a
    ld a, 1
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    ld de, $DB00
    ld hl, $9200
    ld a, 31
    call WindowManager_ADVICE_OpVWFPAGE.dma
.noPortrait
    ld a, [W_MobileMenu_ActiveScreen]
    cp 7
    call z, WindowManager_ADVICE_ChipNamesMap
    ldh a, [REG_LCDC]
    and $F7
    ldh [REG_LCDC], a
    ei
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret


WindowManager_ADVICE_StageTile::
    push de
    ld a, l
    add 15
    ld l, a
    ld a, h
    adc 0
    ld h, a
    REPT 8
        ld a, [hld]
        ld b, a
        ld a, [hld]
        ld c, a
        push bc
    ENDR
    ld a, [W_WindowManager_VWFRingWriteHead + 1]
    and a
    ld a, $3C
    jr nz, .stageOffset
    ld a, $48
.stageOffset
    push af
    ld a, 4
    ldh [REG_SVBK], a
    pop af
    add d
    ld d, a
    REPT 8
        pop bc
        ld a, c
        ld [de], a
        inc de
        ld a, b
        ld [de], a
        inc de
    ENDR
    ld a, 2
    ldh [REG_SVBK], a
    pop de
    ret

WindowManager_ADVICE_BugChoices::
    ldh a, [REG_VBK]
    push af
    ld e, 4
    ld a, [W_MobileMenu_ActiveScreen]
    cp $0E
    jr nz, .otherChoices
    ld hl, $992D
    ld d, $87
    ld e, 6
    ld b, 5
    ld a, [W_WindowManager_ChoiceCounter]
    cp 3
    jr nz, .prepared
    ld hl, $996E
    ld d, $A5
    ld e, 5
    ld b, 3
    jr .prepared
.otherChoices
    ld a, [W_MobileMenu_ActiveScreen]
    ld hl, $994E
    ld d, $A5
    ld b, 4
    cp 1
    jr z, .prepared
    ld d, $8B
    cp 2
    jr z, .prepared
    ld hl, $9827
    ld d, $B2
    ld b, 3
.prepared
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    xor a
.row
    ldh [REG_VBK], a
    push hl
    ld c, e
.tiles
    ld a, d
    ld [hli], a
    inc d
    dec c
    jr nz, .tiles
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld c, e
.attributes
    ld [hl], 7
    inc hl
    dec c
    jr nz, .attributes
    ld a, 32
    sub e
    add l
    ld l, a
    jr nc, .nextRow
    inc h
.nextRow
    xor a
    dec b
    jr nz, .row
    ei
    pop af
    ldh [REG_VBK], a
    ret

WindowManager_ADVICE_ChipName::
    ldh a, [REG_SVBK]
    push af
    call BugVM_PopTypedData
    ld a, 5
    ldh [REG_SVBK], a
    ld a, c
    inc a
    ld [W_Bug_EquipCount], a
    ld h, 0
    ld l, c
    REPT 7
        add hl, hl
    ENDR
    ld bc, $D140
    add hl, bc
    push hl
    call BugVM_PopTypedData
    ld d, 0
    ld e, c
    REPT 10
        sla e
        rl d
    ENDR
    ld bc, M_MobileMenu_ItemChips
    pop hl
    ld a, 8
    call PatchSupport_ReadTileStrip
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ChipNamesMap::
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Bug_EquipCount]
    and a
    ret z
    ld b, a
    ld d, $54
    ld hl, $99C2
    xor a
.row
    ldh [REG_VBK], a
    push hl
    ld c, 8
.tiles
    ld a, d
    ld [hli], a
    inc d
    dec c
    jr nz, .tiles
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld c, 8
.attributes
    ld [hl], $0F
    inc hl
    dec c
    jr nz, .attributes
    ld a, l
    add 24
    ld l, a
    jr nc, .nextRow
    inc h
.nextRow
    xor a
    dec b
    jr nz, .row
    ret

WindowManager_ADVICE_StatsPortrait::
    ldh a, [REG_SVBK]
    push af
    call BugVM_PopTypedData
    ld hl, $226
    add hl, bc
    ld b, h
    ld c, l
    ld hl, $DB00
    ld de, 0
    ld a, 32
    call PatchSupport_ReadTileStrip
    ld a, 5
    ldh [REG_SVBK], a
    ld a, 1
    ld [W_Bug_PortraitPending], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ShopBugPage::
    call BugVM_PopTypedData
    push bc
    call BugVM_PopTypedData
    pop bc
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $D000
    ld a, c
    cp 6
    jr nc, .prepared
    REPT 7
        add a
    ENDR
    ld l, a
    ld a, c
    srl a
    add $D0
    ld h, a
    ld de, $D300
    ld a, $FF
.blank
    ld [hli], a
    ld a, h
    cp d
    jr c, .fill
    jr nz, .prepared
    ld a, l
    cp e
    jr nc, .prepared
.fill
    ld a, $FF
    jr .blank
.prepared
    ld de, $D000
    ld hl, $8B00
    xor a
    ldh [REG_VBK], a
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, 47
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld hl, $9908
    ld d, $B0
    ld b, 6
.row
    xor a
    ldh [REG_VBK], a
    push hl
    dec hl
    ld [hl], $20
    inc hl
    ld c, 8
.tiles
    ld a, d
    ld [hli], a
    inc d
    dec c
    jr nz, .tiles
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    dec hl
    ld [hl], 7
    inc hl
    ld c, 8
.attributes
    ld [hl], 7
    inc hl
    dec c
    jr nz, .attributes
    ld a, l
    add 24
    ld l, a
    jr nc, .nextRow
    inc h
.nextRow
    dec b
    jr nz, .row
    ld hl, $C5A0
    ld de, $C520
    ld b, 8
    ld a, $A0
    ldh [REG_BGPI], a
.restoreBorderPalette
    ld a, [hli]
    ld [de], a
    ldh [REG_BGPD], a
    inc de
    dec b
    jr nz, .restoreBorderPalette
    ldh a, [REG_LCDC]
    and $F7
    ldh [REG_LCDC], a
    ei
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ShopField::
    ld a, b
    cp $F0
    jp z, WindowManager_ADVICE_ShopBatch
    push bc
    call BugVM_PopTypedData
    pop de
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_MobileMenu_ActiveScreen]
    cp $39
    ld a, e
    jr nz, .targetReady
    add 4
.targetReady
    ld [W_Shop_Target], a
    ld a, d
    rlca
    and 1
    ld [W_Shop_Bank], a
    ld a, d
    and $7F
    cp 8
    jr z, .mapOnly
    cp 5
    jr z, .logTarget
    cp 6
    jr nz, .fieldType
.logTarget
    push af
    ld a, [W_Auction_LogSlot]
    swap a
    add $21
    ld [W_Shop_Target], a
    ld a, [W_Auction_LogSlot]
    inc a
    cp 3
    jr c, .logSlotReady
    xor a
.logSlotReady
    ld [W_Auction_LogSlot], a
    pop af
    sub 1
.fieldType
    cp 4
    jr z, .player
    cp 5
    jr z, .static
    cp 2
    jp nz, .name
.static
    ld d, c
    ld e, 0
    sla d
    ld bc, $FDF
    push de
    ld hl, $D000
    ld a, 1
    call PatchSupport_ReadTileStrip
    ld a, [$D000]
    ld b, a
    ld a, 5
    ldh [REG_SVBK], a
    ld a, b
    ld [W_Shop_Width], a
    pop de
    ld e, 16
    ld bc, $FDF
    jp .read
.mapOnly
    ld a, c
    ld [W_Shop_Width], a
    jp .queuedMap
.player
    ld a, [W_Auction_NameX]
    ld [W_LCDC_PokeTileX], a
    ld a, [W_Auction_NameY]
    ld [W_LCDC_PokeTileY], a
    ld a, 8
    ld [W_Shop_Width], a
    jp .loaded
.name
    ld a, [W_MobileMenu_ActiveScreen]
    cp $39
    ld a, 11
    jr nz, .nameWidthReady
    ld a, 8
.nameWidthReady
    ld [W_Shop_Width], a
    ld h, 0
    ld l, c
    push hl
    ld a, [W_MobileMenu_ActiveScreen]
    cp $37
    jr z, .key
    cp $38
    jr z, .chip
    cp $39
    jr z, .bug
    cp $3A
    jr z, .key
    cp $3B
    jr z, .chip
    cp $3C
    jr z, .bug
    ld a, [$CC8E]
    cp $18
    jr z, .key
    cp $19
    jr z, .chip
    cp 8
    jr c, .key
    cp $10
    jr c, .chip
.bug
    pop hl
    ld a, l
    and $80
    rlca
    add LOW(M_AccessPoint_SalvageNames)
    ld c, a
    ld b, HIGH(M_AccessPoint_SalvageNames)
    res 7, l
    REPT 7
        add hl, hl
    ENDR
    ld d, h
    ld e, l
    ld hl, $D000
    ld a, 8
    call PatchSupport_ReadTileStrip
    ld hl, $D080
    ld b, 48
    ld a, $FF
.blankName
    ld [hli], a
    dec b
    jr nz, .blankName
    jr .loaded
.key
    ld bc, M_MobileMenu_ItemTools
    jr .item
.chip
    ld bc, M_MobileMenu_ItemChips
.item
    pop hl
    REPT 10
        add hl, hl
    ENDR
    ld d, h
    ld e, l
    ld a, 11
.read
    ld hl, $D000
    call PatchSupport_ReadTileStrip
.loaded
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Shop_Batch]
    and a
    jp nz, .queued
    ld a, [W_Shop_Target]
    ld l, a
    ld h, 0
    REPT 4
        add hl, hl
    ENDR
    ld a, h
    add $88
    ld h, a
    ld de, $D000
    ld a, [W_Shop_Width]
    push af
    ld a, [W_Shop_Bank]
    ldh [REG_VBK], a
    ld a, 4
    ldh [REG_SVBK], a
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    pop af
    dec a
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_LCDC_PokeTileY]
    ld h, 0
    ld l, a
    REPT 5
        add hl, hl
    ENDR
    ld a, h
    add $98
    ld h, a
    ld a, [W_LCDC_PokeTileX]
    add l
    ld l, a
    ld a, [W_Shop_Target]
    add $80
    ld d, a
    ld a, [W_Shop_Width]
    ld b, a
    ld c, a
    xor a
    ldh [REG_VBK], a
    push hl
.tiles
    ld a, d
    ld [hli], a
    inc d
    dec b
    jr nz, .tiles
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld a, [W_LCDC_SetAttrVal]
    and $F7
    ld b, a
    ld a, [W_Shop_Bank]
    rlca
    rlca
    rlca
    or b
.attributes
    ld [hli], a
    dec c
    jr nz, .attributes
    ld a, [W_Shop_Width]
    ld b, a
    ld a, [W_LCDC_PokeTileX]
    add b
    ld [W_LCDC_PokeTileX], a
    xor a
    ld [W_Bug_ChoicePending], a
    ei
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

.queued
    ld a, [W_Shop_QueueEnd]
    ld e, a
    ld a, [W_Shop_QueueEnd + 1]
    ld d, a
    push de
    ld a, [W_Shop_Target]
    ld b, a
    ld a, [W_Shop_Bank]
    ld c, a
    ld a, [W_Shop_Width]
    ld h, a
    push hl
    ld a, 4
    ldh [REG_SVBK], a
    ld a, b
    ld [de], a
    inc de
    ld a, c
    ld [de], a
    inc de
    ld a, h
    ld [de], a
    pop bc
    pop de
    ld a, e
    add 16
    ld e, a
    jr nc, .queueData
    inc d
.queueData
    ld h, 0
    ld l, b
    REPT 4
        add hl, hl
    ENDR
    ld b, h
    ld c, l
    ld hl, $D000
.queueCopy
    ld a, [hli]
    ld [de], a
    inc de
    dec bc
    ld a, b
    or c
    jr nz, .queueCopy
    ld a, 5
    ldh [REG_SVBK], a
    ld a, e
    ld [W_Shop_QueueEnd], a
    ld a, d
    ld [W_Shop_QueueEnd + 1], a
.queuedMap
    ld a, [W_LCDC_SetAttrVal]
    push af
    and $F7
    ld b, a
    ld a, [W_Shop_Bank]
    REPT 3
        rlca
    ENDR
    or b
    ld [W_LCDC_SetAttrVal], a
    ld a, [W_Shop_Target]
    add $80
    ld d, a
    ld a, [W_Shop_Width]
    ld e, a
.queueTiles
    ld a, d
    ldh [H_LCDC_SetTileVal], a
    call LCDC_PokeTilemap
    ld hl, W_LCDC_PokeTileX
    inc [hl]
    inc d
    dec e
    jr nz, .queueTiles
    pop af
    ld [W_LCDC_SetAttrVal], a
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ShopBatch::
    call BugVM_PopTypedData
    ld e, c
    ldh a, [REG_SVBK]
    push af
    ldh a, [REG_VBK]
    push af
    ld a, 5
    ldh [REG_SVBK], a
    ld a, e
    cp 23
    jr nz, .linkRestoreReady
    call WindowManager_ADVICE_LinkRestore
    jp .done
.linkRestoreReady
    cp 20
    jr c, .linkCommandReady
    cp 23
    jr nc, .linkCommandReady
    call WindowManager_ADVICE_LinkStatus
    jp .done
.linkCommandReady
    cp 12
    jr c, .tradeCommandReady
    cp 20
    jr nc, .tradeCommandReady
    call WindowManager_ADVICE_TradeDescription
    jp .done
.tradeCommandReady
    cp 8
    jp z, .tradeMessage
    cp 9
    jp z, .tradeList
    cp 10
    jp z, .tradeChoices
    cp 11
    jp z, .tradeMenu
    cp 7
    jp z, .nameCursor
    cp 6
    jr z, .auctionLabels
    cp 4
    jr z, .marquee
    cp 5
    jr z, .newline
    cp 2
    jp z, .reset
    cp 3
    jp z, .hideBuy
    and a
    jr nz, .commit
    ld a, [W_Shop_Batch]
    and a
    jp nz, .done
    call WindowManager_ADVICE_ShopSnapshot
    ld a, 5
    ldh [REG_SVBK], a
    ld a, 1
    ld [W_Shop_Batch], a
    xor a
    ld [W_Shop_QueueEnd], a
    ld a, $D4
    ld [W_Shop_QueueEnd + 1], a
    jp .done
.tradeMessage
.tradeList
.tradeChoices
.tradeMenu
    call WindowManager_ADVICE_TradeCommit
    jp .done
.nameCursor
    ld a, [W_LCDC_PokeTileX]
    ld [W_Auction_NameX], a
    ld a, [W_LCDC_PokeTileY]
    ld [W_Auction_NameY], a
    jp .done
.auctionLabels
    call WindowManager_ADVICE_AuctionLabels
    jp .done
.marquee
    ld a, 5
    ldh [REG_SVBK], a
    ld a, $50
    ld [W_Shop_Target], a
    ld a, 13
    ld [W_Shop_Width], a
    xor a
    ld [W_Shop_Bank], a
    jp WindowManager_ADVICE_ShopField.queuedMap
.newline
    call WindowManager_ADVICE_AutoNewline
    jp .done
.hideBuy
    call WindowManager_ADVICE_ShopHideBuy
    jp .done
.commit
    ld a, [W_Shop_Batch]
    and a
    jp z, .done
    ld a, [W_Shop_QueueEnd]
    ld c, a
    ld a, [W_Shop_QueueEnd + 1]
    ld b, a
    ld de, $D400
    ld a, 4
    ldh [REG_SVBK], a
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
.field
    ld a, d
    cp b
    jr nz, .nextField
    ld a, e
    cp c
    jr z, .ready
.nextField
    ld a, [de]
    ld h, 0
    ld l, a
    REPT 4
        add hl, hl
    ENDR
    ld a, h
    add $88
    ld h, a
    inc de
    ld a, [de]
    ldh [REG_VBK], a
    inc de
    ld a, [de]
    dec a
    push af
    push hl
    ld a, e
    add 14
    ld e, a
    jr nc, .sourceReady
    inc d
.sourceReady
    pop hl
    pop af
    push af
    call WindowManager_ADVICE_OpVWFPAGE.dma
    pop af
    inc a
    push bc
    ld h, 0
    ld l, a
    REPT 4
        add hl, hl
    ENDR
    add hl, de
    ld d, h
    ld e, l
    pop bc
    jr .field
.ready
    ldh a, [REG_LCDC]
    and $F7
    ldh [REG_LCDC], a
    ei
    ld a, 5
    ldh [REG_SVBK], a
    xor a
    ld [W_Shop_Batch], a
    ld [W_Bug_ChoicePending], a
    jr .done
.reset
    xor a
    ld [W_Auction_LogSlot], a
    ld [W_Shop_Batch], a
    ld [W_Shop_QueueEnd], a
    ld a, $D4
    ld [W_Shop_QueueEnd + 1], a
    ld hl, H_LCDC_ShadowSCX
    ld b, 4
    xor a
.scrollState
    or [hl]
    inc hl
    dec b
    jr nz, .scrollState
    ld b, a
    ldh a, [REG_SCX]
    or b
    ld b, a
    ldh a, [REG_SCY]
    or b
    jr z, .done
    di
    ldh a, [REG_LCDC]
    bit 7, a
    jr z, .clearScroll
.scrollWaitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .scrollWaitVisible
.scrollWaitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .scrollWaitVBlank
.clearScroll
    xor a
    ldh [H_LCDC_ShadowSCX], a
    ldh [H_LCDC_ShadowSCX + 1], a
    ldh [H_LCDC_ShadowSCY], a
    ldh [H_LCDC_ShadowSCY + 1], a
    ldh [REG_SCX], a
    ldh [REG_SCY], a
    ei
.done
    pop af
    ldh [REG_VBK], a
    pop af
    ldh [REG_SVBK], a
    ret

WindowManager_ADVICE_ShopHideBuy::
    ld a, 4
    ldh [REG_SVBK], a
    ld hl, $D000
    ld b, 160
    ld a, $20
.blankTiles
    ld [hli], a
    dec b
    jr nz, .blankTiles
    ld b, 160
    ld a, 7
.blankAttributes
    ld [hli], a
    dec b
    jr nz, .blankAttributes
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld hl, $9826
    ld b, 4
.row
    xor a
    ldh [REG_VBK], a
    push hl
    ld c, 13
    ld a, $20
.tiles
    ld [hli], a
    dec c
    jr nz, .tiles
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld c, 13
    ld a, 7
.attributes
    ld [hli], a
    dec c
    jr nz, .attributes
    ld a, l
    add 19
    ld l, a
    jr nc, .nextRow
    inc h
.nextRow
    dec b
    jr nz, .row
    ld hl, $98C0
    ld de, $D000
    xor a
    ldh [REG_VBK], a
    ld a, 9
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld de, $D0A0
    ld a, 1
    ldh [REG_VBK], a
    ld a, 9
    call WindowManager_ADVICE_OpVWFPAGE.dma
.ready
    ei
    ret

WindowManager_ADVICE_ShopSnapshot::
    ld a, 1
    ldh [H_LCDC_OAMNeedsStaging], a
    ld b, 0
.bank
    ld a, b
    ldh [REG_VBK], a
    push bc
    ld hl, $9800
    ld de, $9C00
    ld b, 18
.row
    ld c, 20
.chunk
    di
.waitTransfer
    ldh a, [REG_STAT]
    and 2
    jr z, .waitTransfer
.waitHBlank
    ldh a, [REG_STAT]
    and 2
    jr nz, .waitHBlank
    REPT 2
        ld a, [hli]
        ld [de], a
        inc de
        dec c
    ENDR
    ldh a, [$FF4D]
    bit 7, a
    jr z, .copied
    REPT 2
        ld a, [hli]
        ld [de], a
        inc de
        dec c
    ENDR
.copied
    ei
    ld a, c
    and a
    jr nz, .chunk
    ld a, l
    add 12
    ld l, a
    jr nc, .sourceRow
    inc h
.sourceRow
    ld a, e
    add 12
    ld e, a
    jr nc, .targetRow
    inc d
.targetRow
    dec b
    jr nz, .row
    pop bc
    inc b
    ld a, b
    cp 2
    jr nz, .bank
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ldh a, [REG_LCDC]
    or 8
    ldh [REG_LCDC], a
    xor a
    ldh [H_LCDC_OAMNeedsStaging], a
    ei
    ret

WindowManager_ADVICE_AuctionLabels::
    ld bc, $FDF
    ld de, $3C10
    ld hl, $D000
    ld a, 8
    call PatchSupport_ReadTileStrip
    ld bc, $FDF
    ld de, $3610
    ld hl, $D080
    ld a, 6
    call PatchSupport_ReadTileStrip
    ld bc, $FDF
    ld de, $3810
    ld hl, $D0E0
    ld a, 5
    call PatchSupport_ReadTileStrip
    ld bc, $FDF
    ld de, $3A10
    ld hl, $D130
    ld a, 8
    call PatchSupport_ReadTileStrip
    ld a, 1
    ldh [REG_VBK], a
    ld hl, $9520
    ld de, $D000
    di
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
    ld a, 26
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ei
    ret

WindowManager_ADVICE_TradeDescription::
    sub 12
    push af
    and 3
    add a, a
    add a, a
    add $AC
    ld d, a
    ld e, $10
    push de
    ld bc, $FDF
    ld hl, $DC00
    ld a, 18
    call PatchSupport_ReadTileStrip
    pop de
    inc d
    inc d
    ld bc, $FDF
    ld hl, $DD20
    ld a, 18
    call PatchSupport_ReadTileStrip
    pop af
    bit 2, a
    ret nz
    ld a, $40
    ld d, a
    ld b, 2
.row
    ld e, 18
.tile
    ld a, d
    ldh [H_LCDC_SetTileVal], a
    push bc
    call LCDC_PokeTilemap
    pop bc
    ld hl, W_LCDC_PokeTileX
    inc [hl]
    inc d
    dec e
    jr nz, .tile
    ld a, [W_WindowManager_ContentsXMin]
    ld [W_LCDC_PokeTileX], a
    ld hl, W_LCDC_PokeTileY
    inc [hl]
    inc [hl]
    dec b
    jr nz, .row
    ret

WindowManager_ADVICE_TradeCommit::
    push af
    ld a, 4
    ldh [REG_SVBK], a
    xor a
    ldh [REG_VBK], a
    di
    ldh a, [REG_LCDC]
    bit 7, a
    jr z, .copy
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
.copy
    pop af
    cp 8
    jr z, .message
    cp 9
    jr z, .list
    push af
    ld de, $D070
    ld hl, $8870
    ld a, 24
    call WindowManager_ADVICE_OpVWFPAGE.dma
    pop af
    cp 10
    jr z, .ready
.message
    ld de, $DC00
    ld hl, $9400
    ld a, 35
    call WindowManager_ADVICE_OpVWFPAGE.dma
    jr .ready
.list
    ld de, $D070
    ld hl, $8870
    ld a, 109
    call WindowManager_ADVICE_OpVWFPAGE.dma
.ready
    ldh a, [REG_LCDC]
    and $F7
    ldh [REG_LCDC], a
    ei
    ret

WindowManager_ADVICE_LinkStatus::
    cp 20
    jp z, .initialize
    ld b, a
    ldh a, [REG_LCDC]
    bit 7, a
    ret z
    ld a, b
    sub 21
    and 1
    ld b, a
    ld a, [W_Link_Phase]
    cp b
    jr z, .retryReady
    ld a, b
    ld [W_Link_Phase], a
    ld d, $41
    and a
    jr z, .phaseReady
    ld d, $53
.phaseReady
    ld a, [W_Link_Battle]
    and a
    jr z, .animationTarget
    ld a, d
    add $66
    ld d, a
.animationTarget
    ld a, [W_WindowManager_ContentsTmapAddr]
    ld l, a
    and $E0
    ld e, a
    ld a, l
    add 14
    and $1F
    or e
    ld c, a
    ld a, l
    inc a
    and $1F
    or e
    ld l, a
    ld a, [W_WindowManager_ContentsTmapAddr + 1]
    ld h, a
    ld b, a
    xor a
    ldh [REG_VBK], a
    di
.waitDrawing
    ldh a, [REG_STAT]
    and 2
    jr z, .waitDrawing
.waitHBlank
    ldh a, [REG_STAT]
    and 2
    jr nz, .waitHBlank
    ld a, d
    ld [hl], a
    inc d
    ld a, l
    inc a
    and $1F
    or e
    ld l, a
    ld a, d
    ld [hl], a
    inc d
    ld a, l
    inc a
    and $1F
    or e
    ld l, a
    ld a, d
    ld [hl], a
    ld h, b
    ld l, c
    ld a, d
    add 11
    ld d, a
    ld [hl], a
    inc d
    ld a, l
    inc a
    and $1F
    or e
    ld l, a
    ld a, d
    ld [hl], a
    inc d
    ld a, l
    inc a
    and $1F
    or e
    ld l, a
    ld a, d
    ld [hl], a
.updated
    ei
.retryReady
    ld a, [$0140]
    and 1
    rrca
    rrca
    rrca
    ld b, a
    ldh a, [$FF04]
    and $0F
    add b
    inc a
    ld b, a
.retryDelay
    ld c, 32
.retryCycle
    dec c
    jr nz, .retryCycle
    dec b
    jr nz, .retryDelay
    ret
.initialize
    ld a, 2
    ldh [REG_SVBK], a
    ld b, 0
    ld a, [W_WindowManager_CompositionFont]
    cp $FE
    jr nz, .themeReady
    ld a, [W_WindowManager_CompositionFont + 1]
    cp $0F
    jr nz, .themeReady
    inc b
.themeReady
    ld a, 5
    ldh [REG_SVBK], a
    ld a, b
    ld [W_Link_Battle], a
    ld bc, $FDF
    ld de, $BC10
    ld hl, $DC00
    ld a, 18
    call PatchSupport_ReadTileStrip
    ld bc, $FDF
    ld de, $BE10
    ld hl, $DD20
    ld a, 18
    call PatchSupport_ReadTileStrip
    ld a, 5
    ldh [REG_SVBK], a
    ld a, [W_Link_Battle]
    ld b, a
    push af
    ld a, 4
    ldh [REG_SVBK], a
    ld a, b
    and a
    jr z, .colorReady
    ld hl, $DC00
    ld bc, 288
.recolor
    inc hl
    ld a, [hl]
    cpl
    dec hl
    ld [hli], a
    ld a, $FF
    ld [hli], a
    dec bc
    ld a, b
    or c
    jr nz, .recolor
.colorReady
    di
    ldh a, [REG_LCDC]
    bit 7, a
    jr z, .copy
.waitVisible
    ldh a, [REG_LY]
    cp 144
    jr nc, .waitVisible
.waitVBlank
    ldh a, [REG_LY]
    cp 144
    jr c, .waitVBlank
.copy
    ld a, 4
    ldh [REG_SVBK], a
    xor a
    ldh [REG_VBK], a
    pop af
    and a
    ld hl, $9400
    jr z, .fontTarget
    ld hl, $8A60
.fontTarget
    ld de, $DC00
    ld a, 35
    call WindowManager_ADVICE_OpVWFPAGE.dma
    ld a, 5
    ldh [REG_SVBK], a
    xor a
    ld [W_Link_Phase], a
.map
    ld a, [W_Link_Battle]
    and a
    ld d, $40
    jr z, .targetReady
    ld d, $A6
.targetReady
    xor a
    ldh [REG_VBK], a
    ld a, [W_WindowManager_ContentsTmapAddr]
    ld l, a
    and $E0
    ld c, a
    ld a, [W_WindowManager_ContentsTmapAddr + 1]
    ld h, a
    push hl
    ld b, 18
.tiles
    ld a, d
    ld [hl], a
    inc d
    inc l
    ld a, l
    and $1F
    or c
    ld l, a
    dec b
    jr nz, .tiles
    pop hl
    ld a, 1
    ldh [REG_VBK], a
    ld a, [W_LCDC_SetAttrVal]
    and $F7
    ld d, a
    ld b, 18
.attributes
    ld a, d
    ld [hl], a
    inc l
    ld a, l
    and $1F
    or c
    ld l, a
    dec b
    jr nz, .attributes
.ready
    ldh a, [REG_LCDC]
    and $F7
    ldh [REG_LCDC], a
    ei
    ret

WindowManager_ADVICE_LinkRestore::
    ld a, 2
    ldh [REG_SVBK], a
    ld a, [W_WindowManager_CompositionFont]
    cp $FE
    jr nz, .dialogue
    ld a, [W_WindowManager_CompositionFont + 1]
    cp $0F
    jp z, WindowManager_ADVICE_OpVWFDISABLE
.dialogue
    xor a
    ld [W_WindowManager_VWFRingStart + 1], a
    ld [W_WindowManager_VWFRingEnd + 1], a
    ld [W_WindowManager_VWFRingWriteHead + 1], a
    ld a, 6
    ld [W_WindowManager_VWFRingStart], a
    ld [W_WindowManager_VWFRingWriteHead], a
    ld a, $7D
    ld [W_WindowManager_VWFRingEnd], a
    ld a, M_WindowManager_CompositionStateInitialized
    jp WindowManager_ADVICE_OpVWFENABLE.ready

WindowManager_ADVICE_END::

SECTION "WindowManager Cached Bug Names", WRAMX[$D000], BANK[4]
W_WindowManager_CachedBugNames:: ds $1000

SECTION "WindowManager Cached Bug Levels", WRAMX[$D000], BANK[5]
W_WindowManager_CachedBugLevels:: ds $800
W_WindowManager_CacheWhite:: ds $80
W_WindowManager_CacheTarget: ds 2
W_WindowManager_CacheVRAMBase: ds 2
W_WindowManager_CacheBank: ds 1
W_WindowManager_CacheSize: ds 1
W_WindowManager_CacheSkip: ds 1
W_WindowManager_CacheLastName: ds $10
W_WindowManager_CacheLastLevel: ds 1
W_BugList_Page: ds 1
W_BugList_Count: ds 1
W_BugList_Row: ds 1
W_BugList_Species: ds 1

W_Item_Page: ds 1
W_Item_Count: ds 1
W_Item_Row: ds 1
W_Item_ID: ds 1
W_Item_Quantity: ds 1
W_Item_FooterPending: ds 1

W_Bug_StaticCount: ds 1
W_Bug_StaticTarget: ds 2
W_Bug_DescriptionPending: ds 1
W_Bug_ChoicePending: ds 1
W_Bug_EquipCount: ds 1
W_Bug_PortraitPending: ds 1
W_Shop_Target: ds 1
W_Shop_Width: ds 1
W_Shop_Bank: ds 1
W_Shop_Batch: ds 1
W_Shop_QueueEnd: ds 2
W_Auction_LogSlot: ds 1
W_Auction_NameX: ds 1
W_Auction_NameY: ds 1
W_Link_Phase: ds 1
W_Link_Battle: ds 1
