INCLUDE "bugsite.inc"

SECTION "Patch Support Custom BugVM Opcodes", ROM0[$00AB]
;Implementation of all custom BugVM opcodes.
;We map the opcode table to the patch advice table, replacing ENOP $1F thru
;ENOP $2B with patches $0-$C. Note that this requires PNOP/ENOP to be removed
;in your .bvm, or for bvmasm to remove it for you.
PatchSupport_OpCustom::
    srl b
    rr c
    
    ld a, c
    sub $1F
    
    sla a
    sla a
    
    jp PatchSupport_PointCutByID
    
PatchSupport_OpCustom_END::

SECTION "Patch Support Centered Text", ROM0[$3DF4]
PatchSupport_PrintText::
    ldh a, [H_System_CurrentROMBank]
    push af
    call WindowManager_PrintText
    pop af
    rst $0
    ret

ASSERT @ <= $3E00
