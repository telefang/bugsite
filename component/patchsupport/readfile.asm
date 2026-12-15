INCLUDE "bugsite.inc"

SECTION "Patch Utils Read File Buffer", WRAMX[$DFF0], BANK[$2]
W_PatchUtils_FileBuffer:: ds M_PatchUtils_FileBufferSize

SECTION "Patch Utils ReadFile", ROM0[$0073]
;Read parts of a BugFS file into RAM.
;Patch code lives in ROM4, so we cannot read other banks' data. So copy what we
;need into some available RAM and work on it there. Set BC as your file's ID and
;DE the offset to copy from. M_PatchUtils_FileBufferSize (currently $10) bytes
;will transfer into W_PatchUtils_FileBuffer.
;This function is bank safe but makes no attempt at validating file size.
;
;ARGUMENTS: (Not preserved)
;  BC = BugFS file ID
;  DE = Copy offset

PatchSupport_ReadBugFSFile::
    push af
    push hl
    
    ldh a, [H_System_CurrentROMBank]
    push af
    
    ;Read the file location.
    call BugFS_IndexDirectory
    ld a, [hli]
    push af
    
    ld a, [hli]
    ld h, [hl]
    ld l, a
    
    add hl, de
    ld a, $40
    add a, h
    ld h, a
    
    pop af
    rst 0
    
    ld a, BANK(W_PatchUtils_FileBuffer)
    ldh [REG_SVBK], a
    
    ;Copy data.
    ld c, M_PatchUtils_FileBufferSize
    ld de, W_PatchUtils_FileBuffer
    
.copyLoop
    bit 7, h
    jr nz, .overflowHandler
    
    ld a, [hli]
    ld [de], a
    inc de
    dec c
    jr nz, .copyLoop
    jr .finishedCopying
    
    ;We reached the end of one bank.
    ;Move onto the next one.
.overflowHandler
    res 7, h
    set 6, h
    ldh a, [H_System_CurrentROMBank]
    inc a
    rst 0
    jr .copyLoop
    
    ;Restore ROM bank and unclobber non-argument registers.
.finishedCopying
    pop af
    rst $0
    
    pop hl
    pop af
    
    ret
PatchSupport_ReadBugFSFile_END::

SECTION "Patch Utils Cached Bug Name", ROM0[$00B9]
PatchSupport_CacheBugName::
    ldh a, [REG_SVBK]
    push af
    ldh a, [H_System_CurrentROMBank]
    push af
    push hl
    call BugFS_IndexDirectory
    ld a, [hli]
    ld b, a
    ld a, [hli]
    ld h, [hl]
    ld l, a
    add hl, de
    ld a, $40
    add h
    ld h, a
    bit 7, h
    jr z, .sourceReady
    res 7, h
    set 6, h
    inc b
.sourceReady
    ld d, h
    ld e, l
    pop hl
    ld a, 4
    ldh [REG_SVBK], a
    ld a, b
    rst 0
    ld b, $80
.copy
    bit 7, d
    jr z, .read
    res 7, d
    set 6, d
    ldh a, [H_System_CurrentROMBank]
    inc a
    rst 0
.read
    ld a, [de]
    ld [hli], a
    inc de
    dec b
    jr nz, .copy
    pop af
    rst 0
    pop af
    ldh [REG_SVBK], a
    ret


SECTION "Patch Utils Read Whole File", ROM0[$3DA0]
PatchSupport_ReadWholeFile::
    ldh a, [H_System_CurrentROMBank]
    push af
    call $3696
    pop af
    rst 0
    ret

SECTION "Patch Utils Read Tile Strip", ROM0[$3DA9]
PatchSupport_ReadTileStrip::
    push af
    ldh a, [H_System_CurrentROMBank]
    push af
    push hl
    call BugFS_IndexDirectory
    ld a, [hli]
    push af
    ld a, [hli]
    ld h, [hl]
    ld l, a
    add hl, de
    ld a, 0
    adc 0
    rlca
    rlca
    ld d, a
    pop af
    add d
    ld d, a
    ld a, h
    rlca
    rlca
    and 3
    add d
    rst 0
    res 7, h
    res 6, h
    set 6, h
    pop de
    pop bc
    ld c, b
    pop af
    push bc
    ld b, a
    ld a, 4
    ldh [REG_SVBK], a
.group
    push bc
    ld b, 16
.byte
    bit 7, h
    jr z, .read
    res 7, h
    set 6, h
    ldh a, [H_System_CurrentROMBank]
    inc a
    rst 0
.read
    ld a, [hli]
    ld [de], a
    inc de
    dec b
    jr nz, .byte
    pop bc
    dec b
    jr nz, .group
    pop af
    rst 0
    ret
PatchSupport_ReadTileStrip_END::
ASSERT @ <= $3E00
